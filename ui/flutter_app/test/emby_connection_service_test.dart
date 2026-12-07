import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bova_player_flutter/features/media_library/models/media_source.dart';
import 'package:bova_player_flutter/features/media_library/services/emby_connection_service.dart';
import 'package:bova_player_flutter/features/media_library/services/media_library_source_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _base = 'https://media.example.test';
const _username = 'fixture-user';
const _password = 'fixture-password';

http.Response _authenticated() => http.Response(
      jsonEncode({
        'AccessToken': 'fresh-token',
        'User': {'Id': 'user-1'},
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

Matcher _failure(String code, {int? status}) => isA<EmbyConnectionException>()
    .having((error) => error.code, 'code', code)
    .having((error) => error.statusCode, 'statusCode', status);

Future<EmbyConnectionSession> _connect(
  EmbyConnectionService service, {
  String url = _base,
  String? token,
  String? id,
}) =>
    service.connect(
      url: url,
      username: _username,
      password: _password,
      accessToken: token,
      userId: id,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('normalizeServerUrl', () {
    final valid = {
      '  media.example.test/  ': _base,
      'https://media.example.test:443///': _base,
      'http://media.example.test:80/': 'http://media.example.test',
      'https://media.example.test:8920/emby//':
          'https://media.example.test:8920/emby',
      'https://media.example.test/reverse/base/': '$_base/reverse/base',
      'https://media.example.test/reverse/a%20b/': '$_base/reverse/a%20b',
      'https://[2001:db8::1]:443/': 'https://[2001:db8::1]',
      'http://[::1]:8096/emby/': 'http://[::1]:8096/emby',
      '[2001:db8::2]:8920': 'https://[2001:db8::2]:8920',
    };
    for (final entry in valid.entries) {
      test('preserves the API root in ${entry.key}', () {
        expect(
            EmbyConnectionService.normalizeServerUrl(entry.key), entry.value);
        expect(MediaLibrarySourceService.normalizeServerUrl(entry.key),
            entry.value);
      });
    }

    for (final value in [
      '',
      '   ',
      'ftp://media.example.test',
      'https://',
      'https://user:password@media.example.test',
      'https://@media.example.test',
      '$_base?token=fixture-secret',
      '$_base?',
      '$_base#fragment',
      '$_base#',
      'https://bad host.test',
      'https://media.example.test:0',
      'https://media.example.test:65536',
      'https://[not-ipv6]',
      r'https://media.example.test\emby',
    ]) {
      test('rejects ambiguous or invalid address: $value', () {
        expect(EmbyConnectionService.normalizeServerUrl(value), isNull);
      });
    }
  });

  test('root authentication sends JSON and returns the root API URL', () async {
    final requests = <http.Request>[];
    final service = EmbyConnectionService(client: MockClient((request) async {
      requests.add(request);
      expect(request.method, 'POST');
      expect(request.url.toString(), '$_base/Users/AuthenticateByName');
      expect(jsonDecode(request.body), {
        'Username': _username,
        'Pw': _password,
      });
      expect(request.headers['content-type'], contains('application/json'));
      expect(request.headers['x-emby-authorization'], contains('BovaPlayer'));
      expect(request.followRedirects, isFalse);
      return _authenticated();
    }));
    addTearDown(service.dispose);

    final session = await _connect(service, url: '$_base:443/');
    expect(session.baseUrl, _base);
    expect(session.accessToken, 'fresh-token');
    expect(session.userId, 'user-1');
    expect(requests, hasLength(1));
  });

  for (final path in ['/emby', '/reverse/base', '/reverse/emby']) {
    test('explicit $path is used as the API root', () async {
      final paths = <String>[];
      final service = EmbyConnectionService(client: MockClient((request) async {
        paths.add(request.url.path);
        return _authenticated();
      }));
      addTearDown(service.dispose);
      final session = await _connect(service, url: '$_base$path/');
      expect(session.baseUrl, '$_base$path');
      expect(paths, ['$path/Users/AuthenticateByName']);
    });

    test('missing explicit $path does not append or remove path segments',
        () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((request) async {
        calls++;
        expect(request.url.path, '$path/Users/AuthenticateByName');
        return http.Response('', 404);
      }));
      addTearDown(service.dispose);
      await expectLater(_connect(service, url: '$_base$path'),
          throwsA(_failure('not_found', status: 404)));
      expect(calls, 1);
    });
  }

  test('IPv6 brackets and non-default ports survive authentication', () async {
    Uri? requested;
    final service = EmbyConnectionService(client: MockClient((request) async {
      requested = request.url;
      return _authenticated();
    }));
    addTearDown(service.dispose);
    final session = await _connect(service, url: 'http://[2001:db8::1]:8096/');
    expect(requested.toString(),
        'http://[2001:db8::1]:8096/Users/AuthenticateByName');
    expect(session.baseUrl, 'http://[2001:db8::1]:8096');
  });

  test('a token and known ID validate the encoded user path without a password',
      () async {
    const id = 'user/one?# space';
    final requests = <http.Request>[];
    final service = EmbyConnectionService(client: MockClient((request) async {
      requests.add(request);
      expect(request.method, 'GET');
      expect(request.url.toString(), '$_base/Users/${Uri.encodeComponent(id)}');
      expect(request.headers['x-emby-token'], 'stored-token');
      expect(request.url.hasQuery, isFalse);
      expect(request.body, isEmpty);
      return http.Response(jsonEncode({'Id': id}), 200);
    }));
    addTearDown(service.dispose);
    final session = await _connect(service, token: 'stored-token', id: id);
    expect(session.accessToken, 'stored-token');
    expect(session.userId, id);
    expect(requests, hasLength(1));
  });

  for (final partial in [
    (token: 'stored-token', id: null),
    (token: 'stored-token', id: '  '),
    (token: null, id: 'user-1'),
    (token: '  ', id: 'user-1'),
  ]) {
    test('an incomplete saved session uses password authentication: $partial',
        () async {
      final service = EmbyConnectionService(client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers.containsKey('x-emby-token'), isFalse);
        return _authenticated();
      }));
      addTearDown(service.dispose);
      await _connect(service, token: partial.token, id: partial.id);
    });
  }

  test(
      'a rejected token falls back to password authentication on the same root',
      () async {
    final methods = <String>[];
    final service = EmbyConnectionService(client: MockClient((request) async {
      methods.add(request.method);
      return request.method == 'GET'
          ? http.Response('', 401)
          : _authenticated();
    }));
    addTearDown(service.dispose);
    final session = await _connect(service, token: 'stale-token', id: 'user-1');
    expect(methods, ['GET', 'POST']);
    expect(session.accessToken, 'fresh-token');
    expect(session.baseUrl, _base);
  });

  for (final entry in {
    400: 'invalid_credentials',
    403: 'forbidden',
    502: 'server_error',
    429: 'http'
  }.entries) {
    test('token ${entry.key} is final and never attempts a password or /emby',
        () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((_) async {
        calls++;
        return http.Response('private response body', entry.key);
      }));
      addTearDown(service.dispose);
      await expectLater(_connect(service, token: 'stored-token', id: 'user-1'),
          throwsA(_failure(entry.value, status: entry.key)));
      expect(calls, 1);
    });
  }

  for (final missing in [404, 405]) {
    test('root $missing falls back to /emby on the same origin', () async {
      final urls = <String>[];
      final service = EmbyConnectionService(client: MockClient((request) async {
        urls.add(request.url.toString());
        return urls.length == 1 ? http.Response('', missing) : _authenticated();
      }));
      addTearDown(service.dispose);
      final session = await _connect(service);
      expect(urls, [
        '$_base/Users/AuthenticateByName',
        '$_base/emby/Users/AuthenticateByName',
      ]);
      expect(session.baseUrl, '$_base/emby');
    });
  }

  for (final html in [
    http.Response('<!DOCTYPE html><html>web client</html>', 200),
    http.Response('web client', 200, headers: {'content-type': 'text/html'}),
  ]) {
    test('a root 200 HTML page permits /emby API fallback', () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((_) async {
        calls++;
        return calls == 1 ? html : _authenticated();
      }));
      addTearDown(service.dispose);
      final session = await _connect(service);
      expect(session.baseUrl, '$_base/emby');
      expect(calls, 2);
    });
  }

  test('token validation can discover /emby without sending a password',
      () async {
    final paths = <String>[];
    final service = EmbyConnectionService(client: MockClient((request) async {
      expect(request.method, 'GET');
      paths.add(request.url.path);
      return paths.length == 1
          ? http.Response('', 404)
          : http.Response('{"Id":"user-1"}', 200);
    }));
    addTearDown(service.dispose);
    final session =
        await _connect(service, token: 'stored-token', id: 'user-1');
    expect(paths, ['/Users/user-1', '/emby/Users/user-1']);
    expect(session.baseUrl, '$_base/emby');
  });

  for (final entry in {
    400: 'invalid_credentials',
    401: 'invalid_credentials',
    403: 'forbidden',
    502: 'server_error',
    503: 'server_error',
    302: 'http',
  }.entries) {
    test('password ${entry.key} is reported without retrying another API path',
        () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((_) async {
        calls++;
        return http.Response('', entry.key);
      }));
      addTearDown(service.dispose);
      await expectLater(
          _connect(service), throwsA(_failure(entry.value, status: entry.key)));
      expect(calls, 1);
    });
  }

  for (final body in [
    'fixture-password stored-token /private/media/movie.mkv not-json',
    '[]',
    'null',
    '{"User":{"Id":"user-1"}}',
    '{"AccessToken":123,"User":{"Id":"user-1"}}',
    '{"AccessToken":"token","User":{"Id":123}}',
    '{"AccessToken":" ","User":{"Id":"user-1"}}',
    '{"AccessToken":"token","User":{"Id":" "}}',
  ]) {
    test('invalid successful JSON is sanitized and does not trigger fallback',
        () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((_) async {
        calls++;
        return http.Response(body, 200);
      }));
      addTearDown(service.dispose);
      try {
        await _connect(service);
        fail('Invalid authentication response must throw');
      } on EmbyConnectionException catch (error) {
        expect(error.code, 'bad_response');
        expect(error.statusCode, 200);
        expect(error.toString(),
            'EmbyConnectionException(bad_response, statusCode: 200)');
      }
      expect(calls, 1);
    });
  }

  for (final body in ['{}', '{"Id":123}', '{"Id":"another-user"}', '[]']) {
    test('a token response must identify the requested user: $body', () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((_) async {
        calls++;
        return http.Response(body, 200);
      }));
      addTearDown(service.dispose);
      await expectLater(_connect(service, token: 'stored-token', id: 'user-1'),
          throwsA(_failure('bad_response', status: 200)));
      expect(calls, 1);
    });
  }

  for (final failure in [
    (
      error: const SocketException('private host /media stored-token'),
      code: 'network'
    ),
    (
      error: const HandshakeException('fixture-password /private/media'),
      code: 'tls'
    ),
    (
      error: http.ClientException('stored-token /private/media'),
      code: 'network'
    ),
    (error: TimeoutException('fixture-password'), code: 'timeout'),
  ]) {
    test('transport ${failure.code} is sanitized and final', () async {
      var calls = 0;
      final service = EmbyConnectionService(client: MockClient((_) async {
        calls++;
        throw failure.error;
      }));
      addTearDown(service.dispose);
      await expectLater(_connect(service, token: 'stored-token', id: 'user-1'),
          throwsA(_failure(failure.code)));
      expect(calls, 1);
    });
  }

  testWidgets('one timeout budget covers token, password and /emby fallback',
      (tester) async {
    final tokenResponse = Completer<http.Response>();
    final passwordResponse = Completer<http.Response>();
    final fallbackResponse = Completer<http.Response>();
    final calls = <String>[];
    final client = _TrackingClient((request) {
      calls.add('${request.method} ${request.url.path}');
      return [
        tokenResponse,
        passwordResponse,
        fallbackResponse
      ][calls.length - 1]
          .future;
    });
    final service = EmbyConnectionService(
        client: client, timeout: const Duration(seconds: 1));
    EmbyConnectionSession? session;
    Object? failure;
    final result = _connect(service, token: 'stored-token', id: 'user-1')
        .then<void>((value) => session = value,
            onError: (Object error) => failure = error);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    tokenResponse.complete(http.Response('', 401));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    passwordResponse.complete(http.Response('', 404));
    await tester.pump();
    expect(calls, [
      'GET /Users/user-1',
      'POST /Users/AuthenticateByName',
      'POST /emby/Users/AuthenticateByName',
    ]);
    await tester.pump(const Duration(milliseconds: 200));
    await result;
    expect(failure, _failure('timeout'));
    expect(session, isNull);
    expect(client.closeCount, 0);
    fallbackResponse.complete(_authenticated());
    await tester.pump();
    expect(session, isNull);
    service.dispose();
    expect(client.closeCount, 0);
    client.close();
  });

  testWidgets('a late 404 after timeout cannot start a fallback request',
      (tester) async {
    final response = Completer<http.Response>();
    var calls = 0;
    final service = EmbyConnectionService(
      timeout: const Duration(seconds: 1),
      client: MockClient((_) {
        calls++;
        return response.future;
      }),
    );
    final result = expectLater(_connect(service), throwsA(_failure('timeout')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await result;
    response.complete(http.Response('', 404));
    await tester.pump();
    expect(calls, 1);
    service.dispose();
  });

  test('invalid URL and zero budget make no requests', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return _authenticated();
    });
    final service =
        EmbyConnectionService(client: client, timeout: Duration.zero);
    await expectLater(_connect(service, url: '$_base?token=secret'),
        throwsA(_failure('invalid_url')));
    await expectLater(_connect(service), throwsA(_failure('timeout')));
    expect(calls, 0);
    service.dispose();
  });

  test('concurrent connections have independent sessions and request state',
      () async {
    final held = <String, Completer<http.Response>>{};
    final client = _TrackingClient((request) {
      if (request.url.path == '/probe') {
        return Future.value(_authenticated());
      }
      final result = Completer<http.Response>();
      held[request.url.host] = result;
      return result.future;
    });
    final service = EmbyConnectionService(client: client);
    final first = _connect(service, url: 'https://first.example.test');
    final second = _connect(service, url: 'https://second.example.test/emby');
    await Future<void>.delayed(Duration.zero);
    held['second.example.test']!.complete(http.Response(
        '{"AccessToken":"second-token","User":{"Id":"second-user"}}', 200));
    expect((await second).baseUrl, 'https://second.example.test/emby');
    held['first.example.test']!.complete(_authenticated());
    final session = await first;
    expect(session.baseUrl, 'https://first.example.test');
    expect(session.accessToken, 'fresh-token');
    service.dispose();
    service.dispose();
    expect(client.closeCount, 0);
    expect((await client.get(Uri.parse('$_base/probe'))), isNotNull);
    client.close();
  });

  test('dispose closes owned clients once and never an injected shared client',
      () async {
    final owned = _TrackingClient((_) async => _authenticated());
    final ownedService =
        http.runWithClient(() => EmbyConnectionService(), () => owned);
    await _connect(ownedService);
    ownedService.dispose();
    ownedService.dispose();
    expect(owned.closeCount, 1);
    await expectLater(_connect(ownedService), throwsA(_failure('network')));

    final shared = _TrackingClient((_) async => _authenticated());
    final first = EmbyConnectionService(client: shared);
    final second = EmbyConnectionService(client: shared);
    first.dispose();
    expect((await _connect(second)).accessToken, 'fresh-token');
    second.dispose();
    expect(shared.closeCount, 0);
    expect((await shared.get(Uri.parse('$_base/dashboard'))).statusCode, 200);
    shared.close();
    expect(shared.closeCount, 1);
  });

  group('source service delegation', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('saving a custom path and IPv6 stays offline', () async {
      var calls = 0;
      final service =
          MediaLibrarySourceService(httpClient: MockClient((_) async {
        calls++;
        throw StateError('Saving must remain local');
      }));
      addTearDown(service.dispose);
      final saved = await service.saveEmbySource(
        name: 'Fixture',
        url: 'https://[2001:db8::1]:443/reverse/base/',
        username: _username,
        password: _password,
      );
      expect(saved.url, 'https://[2001:db8::1]/reverse/base');
      expect((await service.loadSources()).single.url, saved.url);
      expect(calls, 0);
    });

    test('refresh persists the discovered API root and session', () async {
      final client = MockClient((request) async =>
          request.url.path.startsWith('/emby/')
              ? _authenticated()
              : http.Response('', 404));
      final service = MediaLibrarySourceService(httpClient: client);
      addTearDown(service.dispose);
      final saved = await service.saveEmbySource(
        name: 'Fixture',
        url: _base,
        username: _username,
        password: _password,
      );
      final refreshed = await service.refreshEmbySession(saved);
      expect(refreshed.url, '$_base/emby');
      expect(refreshed.accessToken, 'fresh-token');
      final loaded = (await service.loadSources()).single;
      expect(loaded.url, refreshed.url);
      expect(loaded.userId, 'user-1');
    });

    test('refresh validates a saved token before sending credentials',
        () async {
      var calls = 0;
      final service =
          MediaLibrarySourceService(httpClient: MockClient((request) async {
        calls++;
        expect(request.method, 'GET');
        return http.Response('{"Id":"user-1"}', 200);
      }));
      addTearDown(service.dispose);
      final refreshed = await service.refreshEmbySession(const MediaSource(
        id: 'source-1',
        name: 'Fixture',
        type: SourceType.emby,
        url: _base,
        username: _username,
        password: _password,
        accessToken: 'stored-token',
        userId: 'user-1',
      ));
      expect(refreshed.accessToken, 'stored-token');
      expect(calls, 1);
    });
  });
}

class _TrackingClient extends MockClient {
  int closeCount = 0;

  _TrackingClient(super.handler);

  @override
  void close() {
    closeCount++;
    super.close();
  }
}
