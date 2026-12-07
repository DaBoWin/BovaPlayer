import 'dart:convert';

import 'package:bova_player_flutter/features/media_library/models/media_source.dart';
import 'package:bova_player_flutter/features/media_library/services/media_library_source_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saveEmbySource works offline and does not attempt authentication',
      () async {
    var requests = 0;
    final service = MediaLibrarySourceService(
      httpClient: MockClient((_) async {
        requests++;
        throw StateError('Save must not make a network request');
      }),
    );

    final source = await service.saveEmbySource(
      name: 'Home',
      url: 'https://emby.example.test:443/',
      username: 'alice',
      password: 'secret',
    );

    expect(requests, 0);
    expect(source.url, 'https://emby.example.test');
    final loaded = await service.loadSources();
    expect(loaded.single.name, 'Home');
    expect(loaded.single.accessToken, isNull);
  });

  test('editing only the display name preserves an existing token', () async {
    final service = MediaLibrarySourceService(
      httpClient: MockClient((_) async => http.Response('', 500)),
    );
    final existing = MediaSource(
      id: 'source-1',
      name: 'Old name',
      type: SourceType.emby,
      url: 'https://emby.example.test:443',
      username: 'alice',
      password: 'secret',
      accessToken: 'existing-token',
      userId: 'user-1',
    );

    final updated = await service.saveEmbySource(
      existingSource: existing,
      name: 'New name',
      url: 'https://emby.example.test',
      username: 'alice',
      password: 'secret',
    );

    expect(updated.id, existing.id);
    expect(updated.url, 'https://emby.example.test');
    expect(updated.accessToken, 'existing-token');
    expect(updated.userId, 'user-1');
  });

  test('changing credentials invalidates the stale token without network',
      () async {
    final service = MediaLibrarySourceService(
      httpClient: MockClient((_) async => http.Response('', 500)),
    );
    final existing = MediaSource(
      id: 'source-1',
      name: 'Home',
      type: SourceType.emby,
      url: 'https://emby.example.test',
      username: 'alice',
      password: 'old-password',
      accessToken: 'stale-token',
      userId: 'user-1',
    );

    final updated = await service.saveEmbySource(
      existingSource: existing,
      name: existing.name,
      url: existing.url,
      username: existing.username,
      password: 'new-password',
    );
    expect(updated.accessToken, isNull);
    expect(updated.userId, isNull);
  });

  test('testEmbyConnection normalizes 443 and reports 502 as server error',
      () async {
    Uri? requested;
    final service = MediaLibrarySourceService(
      httpClient: MockClient((request) async {
        requested = request.url;
        return http.Response('', 502);
      }),
    );

    final error = await service.testEmbyConnection(
      url: 'https://emby.example.test:443/',
      username: 'alice',
      password: 'secret',
    );

    expect(requested.toString(),
        'https://emby.example.test/Users/AuthenticateByName');
    expect(error, 'server_error:502');
  });

  test('testEmbyConnection distinguishes wrong credentials', () async {
    final service = MediaLibrarySourceService(
      httpClient: MockClient((_) async => http.Response('', 401)),
    );

    final error = await service.testEmbyConnection(
      url: 'emby.example.test',
      username: 'alice',
      password: 'wrong',
    );
    expect(error, 'invalid_credentials');
    expect(service.lastLoginError, 'invalid_credentials');
  });

  test('successful test validates token and user id', () async {
    final service = MediaLibrarySourceService(
      httpClient: MockClient((request) async {
        expect(request.url.path, '/Users/AuthenticateByName');
        return http.Response(
          jsonEncode({
            'AccessToken': 'fresh-token',
            'User': {'Id': 'user-123'},
          }),
          200,
        );
      }),
    );

    expect(
      await service.testEmbyConnection(
        url: 'https://emby.example.test',
        username: 'alice',
        password: 'secret',
      ),
      isNull,
    );
  });

  test('malformed successful body is not accepted as authenticated', () async {
    final service = MediaLibrarySourceService(
      httpClient: MockClient((_) async => http.Response('{"User":{}}', 200)),
    );

    expect(
      await service.testEmbyConnection(
        url: 'https://emby.example.test',
        username: 'alice',
        password: 'secret',
      ),
      'bad_response',
    );
  });
}
