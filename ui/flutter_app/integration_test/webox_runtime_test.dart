import 'dart:convert';
import 'dart:io';

import 'package:bova_player_flutter/features/content_sources/services/es2020_downlevel.dart';
import 'package:bova_player_flutter/features/content_sources/services/webox_js_bridge.dart';
import 'package:bova_player_flutter/features/quark/services/wogg_builtin_plugin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _script = r'''
WeBox.define({
  filters() {
    return Promise.resolve(1).then(function(value) {
      return Promise.resolve(value + 1);
    }).then(function(value) {
      return [{ key: "value", value: value }];
    });
  },
  async list(ctx, req) {
    const value = await Promise.resolve(req.value);
    const response = await ctx.http.post(ctx.settings.site + "/echo", {
      json: { value: value },
      responseType: "json"
    });
    const body = typeof response.data === "string" ? JSON.parse(response.data) : response.data;
    return { items: [{ id: String(body.value), title: String(body.value) }], nextCursor: null };
  },
  async search(ctx) {
    await Promise.resolve();
    ctx.fail("FIXTURE_REJECTED", "fixture rejection");
  }
});
''';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  late String baseUrl;
  final searches = <Map<String, dynamic>>[];

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUrl = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      switch (request.uri.path) {
        case '/echo':
          request.response.write(await utf8.decoder.bind(request).join());
        case '/api/token':
          request.response
              .write(jsonEncode({'token': 'fixture-token', 'ttl': 3600}));
        case '/api/search':
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          searches.add({
            'method': request.method,
            'token': request.headers.value('X-Mipan-Token'),
            'contentType': request.headers.contentType?.mimeType,
            'body': body,
          });
          request.response.write(jsonEncode({
            'code': 0,
            'data': {
              'merged_by_type': {
                '123': [
                  {'url': '$baseUrl/share/123', 'note': '沙丘 4K'},
                ],
              },
            },
          }));
        default:
          request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
  });

  tearDownAll(() async => server.close(force: true));

  testWidgets('native JS runtime drains chained Promise continuations',
      (_) async {
    final result = await WeBoxJsBridge.invoke(
      sourceId: 'promise-chain',
      script: _script,
      action: 'filters',
    ).timeout(const Duration(seconds: 10));
    expect(result, [
      {'key': 'value', 'value': 2}
    ]);
  });

  testWidgets('native JS runtime returns asynchronous plugin failures',
      (_) async {
    await expectLater(
      WeBoxJsBridge.invoke(
        sourceId: 'promise-rejection',
        script: _script,
        action: 'search',
      ).timeout(const Duration(seconds: 10)),
      throwsA(isA<WeBoxJsException>()
          .having((error) => error.code, 'code', 'FIXTURE_REJECTED')),
    );
  });

  testWidgets('native JS runtime isolates concurrent HTTP continuations',
      (_) async {
    final results = await Future.wait([
      for (final value in ['first', 'second'])
        WeBoxJsBridge.invoke(
          sourceId: 'http-$value',
          script: _script,
          action: 'list',
          params: {'value': value},
          settings: {'site': baseUrl},
        ),
    ]).timeout(const Duration(seconds: 10));
    expect((results[0] as Map)['items'][0]['id'], 'first');
    expect((results[1] as Map)['items'][0]['id'], 'second');
  });

  testWidgets('native JS runtime isolates concurrent calls on the SAME sourceId',
      (_) async {
    final results = await Future.wait([
      for (final value in ['alpha', 'beta', 'gamma'])
        WeBoxJsBridge.invoke(
          sourceId: 'shared-source-id',
          script: _script,
          action: 'list',
          params: {'value': value},
          settings: {'site': baseUrl},
        ),
    ]).timeout(const Duration(seconds: 10));
    expect((results[0] as Map)['items'][0]['id'], 'alpha');
    expect((results[1] as Map)['items'][0]['id'], 'beta');
    expect((results[2] as Map)['items'][0]['id'], 'gamma');
  });

  testWidgets(
      'downleveled templates preserve values and optional short circuits',
      (_) async {
    final source = r'''
WeBox.define({ filters() {
  const root = null;
  const data = { value: "ok" };
  const pick = function(value) { return value; };
  const output = `literal ?. and ?? ${root?.code ?? `nested ${data?.value ?? "unknown"}`} ${pick({value: "}"})?.value}`;
  return [{ text: output, value: root?.child.name() ?? "empty" }];
} });
''';
    final result = await WeBoxJsBridge.invoke(
      sourceId: 'downleveled-template',
      script: Es2020Downlevel.transform(source),
      action: 'filters',
    ).timeout(const Duration(seconds: 10));
    expect(result, [
      {'text': 'literal ?. and ?? nested ok }', 'value': 'empty'},
    ]);
  });

  for (final downlevel in [false, true]) {
    testWidgets(
        'bundled Mipan search uses native JSON POST (downlevel=$downlevel)',
        (_) async {
      searches.clear();
      final result = await WeBoxJsBridge.invoke(
        sourceId: 'mipan-fixture-$downlevel',
        script: downlevel
            ? Es2020Downlevel.transform(mipanBuiltinWeBoxJs)
            : mipanBuiltinWeBoxJs,
        action: 'search',
        params: {'query': '沙丘'},
        settings: {'site': baseUrl},
      ).timeout(const Duration(seconds: 10));
      expect((result as Map)['items'], hasLength(2));
      expect(searches.single, {
        'method': 'POST',
        'token': 'fixture-token',
        'contentType': 'application/json',
        'body': {'kw': '沙丘'},
      });
    });
  }
}
