import 'dart:convert';
import 'dart:io';

import 'package:bova_player_flutter/core/providers/locale_provider.dart';
import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/features/auth/domain/entities/user.dart'
    as auth_entities;
import 'package:bova_player_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:bova_player_flutter/features/auth/domain/services/auth_service.dart';
import 'package:bova_player_flutter/features/auth/presentation/providers/auth_provider.dart'
    as auth_provider;
import 'package:bova_player_flutter/features/content_sources/models/content_source.dart';
import 'package:bova_player_flutter/features/content_sources/services/content_source_client.dart';
import 'package:bova_player_flutter/features/content_sources/services/content_source_store.dart';
import 'package:bova_player_flutter/features/settings/pages/settings_page.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAuthRepo implements AuthRepository {
  @override
  Stream<auth_entities.User?> get authStateChanges =>
      const Stream<auth_entities.User?>.empty();

  @override
  Future<auth_entities.User?> getCurrentUser() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'TMDB_READ_ACCESS_TOKEN=\nTMDB_API_KEY=\n');
    final store = ContentSourceStore.instance;
    for (final type in ContentSourceType.values) {
      await store.clearType(type);
    }
  });

  test('ContentSourceStore imports WeBox manifest and classifies json/vod/xml/m3u/js',
      () async {
    final mockClient = MockClient((request) async {
      if (request.url.toString() == 'https://example.com/webox/index.json') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'name': 'WeBox',
            'version': 1,
            'sources': [
              {
                'name': 'libvio',
                'type': 'json',
                'url': 'https://example.com/libvio.json',
              },
              {
                'name': '电影天堂',
                'type': 'vod',
                'url': 'https://example.com/api.php/provide/vod',
              },
              {
                'name': '量子资源',
                'type': 'xml',
                'url': 'https://example.com/api.php/provide/vod/at/xml',
              },
              {
                'name': 'IPTV',
                'type': 'm3u',
                'url': 'https://example.com/live.m3u',
              },
              {
                'name': 'JS测试',
                'type': 'js',
                'url': 'https://example.com/plugin.js',
              },
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('not found', 404);
    });

    final store = ContentSourceStore.instance;
    final res = await store.importFromInput(
      'https://example.com/webox/index.json',
      client: mockClient,
    );
    expect(res.manifestName, 'WeBox');
    expect(res.addedCount, 5);
    expect(store.sourcesOfType(ContentSourceType.json).length, 1);
    expect(store.sourcesOfType(ContentSourceType.vod).length, 2);
    expect(
      store.sourcesOfType(ContentSourceType.vod).last.isXmlVod,
      isTrue,
    );
    expect(store.sourcesOfType(ContentSourceType.m3u).length, 1);
    expect(store.sourcesOfType(ContentSourceType.js).length, 1);

    // Deduplication on second import
    final res2 = await store.importFromInput(
      'https://example.com/webox/index.json',
      client: mockClient,
    );
    expect(res2.addedCount, 0);
    expect(res2.skippedCount, 5);
  });

  test('ContentSourceClient parses VOD JSON, VOD XML, M3U, and WeBox JSON rule + Base64 regex',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.startsWith('https://vod.example/api.php/provide/vod')) {
        if (request.url.queryParameters['ac'] == 'list') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'class': [
                {'type_id': 1, 'type_name': '电影'},
              ],
            })),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'pagecount': 2,
            'list': [
              {
                'vod_id': 10,
                'vod_name': '测试动作片',
                'vod_pic': 'https://img.example/10.jpg',
                'vod_remarks': 'HD',
                'vod_year': '2026',
                'vod_play_from': r'line1$$$line2',
                'vod_play_url':
                    r'正片$https://cdn.example/10.m3u8$$$HD$https://cdn.example/10b.m3u8',
              },
            ],
          })),
          200,
        );
      }

      if (url.startsWith('https://xml.example/api.php/provide/vod/at/xml')) {
        if (request.url.queryParameters['ac'] == 'list') {
          return http.Response.bytes(
            utf8.encode(
              '<?xml version="1.0" encoding="utf-8"?><rss><class><ty id="2">剧集</ty></class></rss>',
            ),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode('''<?xml version="1.0" encoding="utf-8"?>
<rss><list page="1" pagecount="1"><video>
<id>99</id><name><![CDATA[XML测试剧]]></name><pic>https://img.example/99.jpg</pic>
<note><![CDATA[更新至02]]></note><year>2026</year>
<dl><dd flag="lzm3u8"><![CDATA[第01集\$https://cdn.example/ep1.m3u8#第02集\$https://cdn.example/ep2.m3u8]]></dd></dl>
</video></list></rss>'''),
          200,
        );
      }

      if (url == 'https://iptv.example/live.m3u') {
        return http.Response.bytes(
          utf8.encode('''#EXTM3U
#EXTINF:-1 tvg-logo="https://img.example/cctv1.png" group-title="央视",CCTV-1
https://live.example/cctv1.m3u8
#EXTINF:-1 group-title="卫视",湖南卫视
https://live.example/hn.m3u8
'''),
          200,
        );
      }

      if (url == 'https://rule.example/site.json') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'title': '测试网页源',
            'referer': 'https://site.example/',
            'user_agent': 'TestUA/1.0',
            'category': [
              {
                'title': '电影',
                'url0': 'https://site.example/type/1.html',
                'url1': 'https://site.example/type/1-{pg}.html',
              },
            ],
            'vod_node': "//ul[contains(@class, 'stui-vodlist')]//li",
            'vod_info': "//span[contains(@class, 'pic-text')]",
            'vod_score': "//span[contains(@class, 'pic-tag')]",
            'vod_title': '//h4/a',
            'vod_image_id': '//a/@data-original',
            'vod_image_url': '{id}',
            'vod_link_id': '//h4/a/@href',
            'vod_link_url': 'https://site.example{id}',
            'play_regex': 'InVybCI6IihbXiJdKyk=', // Base64: "url":"([^"]+)"
            'play_url': '{id}',
            'playlist_group_node': "//ul[contains(@class, 'stui-content__playlist')]",
            'playlist_title': '//li/a',
            'playlist_link_id': '//li/a/@href',
            'playlist_link_url': 'https://site.example{id}',
            'playlist_info': "//span[@class='detail-content']",
          })),
          200,
        );
      }

      if (url == 'https://site.example/type/1.html') {
        return http.Response.bytes(
          utf8.encode('''<html><body>
<ul class="stui-vodlist">
  <li>
    <a class="stui-vodlist__thumb" data-original="https://img.example/web1.jpg" href="/detail/1.html">
      <span class="pic-text">HD</span>
      <span class="pic-tag">8.5</span>
    </a>
    <h4><a href="/detail/1.html">网页源电影</a></h4>
  </li>
</ul>
</body></html>'''),
          200,
        );
      }

      if (url == 'https://site.example/detail/1.html') {
        return http.Response.bytes(
          utf8.encode('''<html><body>
<span class="detail-content">网页源简介文本</span>
<ul class="stui-content__playlist">
  <li><a href="/play/1-1.html">正片HD</a></li>
</ul>
</body></html>'''),
          200,
        );
      }

      if (url == 'https://site.example/play/1-1.html') {
        return http.Response.bytes(
          utf8.encode('<script>var player={"url":"https://stream.example/master.m3u8"};</script>'),
          200,
        );
      }

      return http.Response('not found', 404);
    });

    final client = ContentSourceClient(client: mockClient);

    // 1. VOD JSON
    const vodSrc = ContentSource(
      id: 'vod_1',
      name: 'VOD',
      type: ContentSourceType.vod,
      url: 'https://vod.example/api.php/provide/vod',
    );
    final vodRes = await client.browse(vodSrc);
    expect(vodRes.categories.first.name, '电影');
    expect(vodRes.items.first.title, '测试动作片');
    expect(vodRes.items.first.playLines.length, 2);
    expect(vodRes.items.first.playLines.first.episodes.first.url,
        'https://cdn.example/10.m3u8');

    // 2. VOD XML
    const xmlSrc = ContentSource(
      id: 'xml_1',
      name: 'XML',
      type: ContentSourceType.vod,
      subType: 'xml',
      url: 'https://xml.example/api.php/provide/vod/at/xml',
    );
    final xmlRes = await client.browse(xmlSrc);
    expect(xmlRes.categories.first.name, '剧集');
    expect(xmlRes.items.first.title, 'XML测试剧');
    expect(xmlRes.items.first.playLines.first.episodes.length, 2);

    // 3. M3U
    const m3uSrc = ContentSource(
      id: 'm3u_1',
      name: 'IPTV',
      type: ContentSourceType.m3u,
      url: 'https://iptv.example/live.m3u',
    );
    final m3uRes = await client.browse(m3uSrc);
    expect(m3uRes.categories.map((c) => c.name), containsAll(['央视', '卫视']));
    expect(m3uRes.items.first.directPlayUrl, 'https://live.example/cctv1.m3u8');

    // 4. JSON Web Rule + Detail + Play extraction
    const jsonSrc = ContentSource(
      id: 'json_1',
      name: '测试网页源',
      type: ContentSourceType.json,
      url: 'https://rule.example/site.json',
    );
    final jsonRes = await client.browse(jsonSrc);
    expect(jsonRes.items.single.title, '网页源电影');
    expect(jsonRes.items.single.posterUrl, 'https://img.example/web1.jpg');
    final detail = await client.fetchDetail(jsonSrc, jsonRes.items.single);
    expect(detail.overview, '网页源简介文本');
    expect(detail.playLines.single.episodes.single.title, '正片HD');
    final stream = await client.resolvePlayableUrl(
      jsonSrc,
      detail,
      detail.playLines.single.episodes.single,
    );
    expect(stream.url, 'https://stream.example/master.m3u8');
    expect(stream.headers['Referer'], 'https://site.example/');
  });

  testWidgets('SettingsPage renders 5 tabs for general and multi-source configuration',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          ChangeNotifierProvider(
            create: (_) => auth_provider.AuthProvider(
              AuthService(_StubAuthRepo()),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          locale: Locale('zh'),
          home: SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('通用设置'), findsOneWidget);
    expect(find.text('JSON 网页源'), findsOneWidget);
    expect(find.text('JS 内容源'), findsOneWidget);
    expect(find.text('VOD 内容源'), findsOneWidget);
    expect(find.text('M3U 直播源'), findsOneWidget);

    await tester.tap(find.text('VOD 内容源'));
    await tester.pumpAndSettle();
    expect(find.text('添加VOD源'), findsOneWidget);
    expect(find.text('导入订阅 / WeBox JSON'), findsOneWidget);
  });

  test('ContentSourceStore and Client support local .json rule, .m3u, and .js files',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('bova_local_src_');
    try {
      final jsonRuleFile = File('${tempDir.path}/local_rule.json');
      await jsonRuleFile.writeAsString(jsonEncode({
        'title': '本地规则源',
        'category': [
          {
            'title': '电影',
            'url0': 'https://site.example/local/1.html',
            'url1': 'https://site.example/local/1-{pg}.html',
          },
        ],
        'vod_node': '//li',
        'vod_title': '//h4/a',
        'vod_link_id': '//h4/a/@href',
        'vod_link_url': 'https://site.example{id}',
      }));

      final m3uFile = File('${tempDir.path}/local_tv.m3u');
      await m3uFile.writeAsString('''#EXTM3U
#EXTINF:-1 group-title="本地台",本地测试频道
https://live.example/local.m3u8
''');

      final jsFile = File('${tempDir.path}/my_plugin.js');
      await jsFile.writeAsString('// @name 本地JS插件\nfunction home() {}\n');

      final store = ContentSourceStore.instance;
      final resJson = await store.importFromInput(jsonRuleFile.path);
      final resM3u = await store.importFromInput(m3uFile.path);
      final resJs = await store.importFromInput(jsFile.path);

      expect(resJson.addedCount, 1);
      expect(resM3u.addedCount, 1);
      expect(resJs.addedCount, 1);
      expect(store.sourcesOfType(ContentSourceType.json).single.name, '本地规则源');
      expect(store.sourcesOfType(ContentSourceType.js).single.name, '本地JS插件');

      final mockClient = MockClient((request) async {
        if (request.url.toString() == 'https://site.example/local/1.html') {
          return http.Response.bytes(
            utf8.encode(
              '<ul><li><h4><a href="/d/1.html">本地规则电影</a></h4></li></ul>',
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });
      final client = ContentSourceClient(client: mockClient);

      final jsonBrowse = await client.browse(
        store.sourcesOfType(ContentSourceType.json).single,
      );
      expect(jsonBrowse.items.single.title, '本地规则电影');

      final m3uBrowse = await client.browse(
        store.sourcesOfType(ContentSourceType.m3u).single,
      );
      expect(m3uBrowse.items.single.title, '本地测试频道');
      expect(
        m3uBrowse.items.single.directPlayUrl,
        'https://live.example/local.m3u8',
      );
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
      'Configuring JS source settings and editing JS source save cleanly without TextEditingController errors',
      (tester) async {
    final store = ContentSourceStore.instance;
    await store.addOrUpdateSource(
      const ContentSource(
        id: 'js_test_wogg',
        name: '玩偶4K',
        type: ContentSourceType.js,
        url: 'WeBox.define({ id: "com.wogg4k.webox", name: "玩偶4K" });',
        settings: {'customFlag': 'keep-me'},
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          ChangeNotifierProvider(
            create: (_) => auth_provider.AuthProvider(
              AuthService(_StubAuthRepo()),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          locale: Locale('zh'),
          home: SettingsPage(initialTabIndex: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Open JS settings dialog (配置参数), save normalized site + preferDrive + cookie
    await tester.tap(find.byTooltip('配置参数 (站点 / Cookie)'));
    await tester.pumpAndSettle();
    expect(find.text('配置「玩偶4K」参数'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'wogg.example.com/');
    await tester.enterText(fields.at(1), 'UC');
    await tester.enterText(fields.at(2), 'cf_clearance=abc');
    await tester.tap(find.text('保存参数'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    var saved = store.sourcesOfType(ContentSourceType.js).single;
    expect(saved.settings['site'], 'https://wogg.example.com');
    expect(saved.settings['preferDrive'], 'uc');
    expect(saved.settings['cookie'], 'cf_clearance=abc');
    expect(saved.settings['customFlag'], 'keep-me');

    // 2. Open Edit dialog (编辑), rename source and verify settings are preserved
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('编辑JS 内容源'), findsOneWidget);

    final editFields = find.byType(TextField);
    await tester.enterText(editFields.at(0), '玩偶4K备用');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    saved = store.sourcesOfType(ContentSourceType.js).single;
    expect(saved.name, '玩偶4K备用');
    expect(saved.settings['site'], 'https://wogg.example.com');
    expect(saved.settings['cookie'], 'cf_clearance=abc');
    expect(saved.settings['customFlag'], 'keep-me');

    // 3. Open manifest import dialog and cancel without TextEditingController error
    await tester.tap(find.text('导入订阅 / WeBox JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'https://example.com/a.json');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('ContentSourceStore supports .js?v= query URLs and raw WeBox.define paste',
      () async {
    final mockClient = MockClient((request) async {
      if (request.url.toString() == 'https://example.com/plugin.js?v=2') {
        return http.Response.bytes(
          utf8.encode('// @name 查询参数JS源\nWeBox.define({ name: "查询参数JS源" });'),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final store = ContentSourceStore.instance;
    final resUrl = await store.importFromInput(
      'https://example.com/plugin.js?v=2',
      client: mockClient,
    );
    expect(resUrl.addedCount, 1);
    expect(store.sourcesOfType(ContentSourceType.js).last.name, '查询参数JS源');

    final resRaw = await store.importFromInput(
      'WeBox.define({ name: "粘贴JS源", async list() { return { items: [] }; } });',
    );
    expect(resRaw.addedCount, 1);
    expect(store.sourcesOfType(ContentSourceType.js).last.name, '粘贴JS源');
  });

  test('ContentSourceClient invalidates JSON rule cache when source.url changes',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url == 'https://rule.example/v1.json') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'title': 'V1',
            'category': [
              {'title': '电影', 'url0': 'https://site.example/v1.html'},
            ],
            'vod_node': '//li',
            'vod_title': '//a',
            'vod_link_id': '//a/@href',
            'vod_link_url': 'https://site.example{id}',
          })),
          200,
        );
      }
      if (url == 'https://rule.example/v2.json') {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'title': 'V2',
            'category': [
              {'title': '电影', 'url0': 'https://site.example/v2.html'},
            ],
            'vod_node': '//li',
            'vod_title': '//a',
            'vod_link_id': '//a/@href',
            'vod_link_url': 'https://site.example{id}',
          })),
          200,
        );
      }
      if (url == 'https://site.example/v1.html') {
        return http.Response.bytes(
          utf8.encode('<ul><li><a href="/1">旧版影片</a></li></ul>'),
          200,
        );
      }
      if (url == 'https://site.example/v2.html') {
        return http.Response.bytes(
          utf8.encode('<ul><li><a href="/2">新版影片</a></li></ul>'),
          200,
        );
      }
      if (url == 'https://site.example/not_js.html') {
        return http.Response.bytes(
          utf8.encode('<!DOCTYPE html><html><body>Hello</body></html>'),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final client = ContentSourceClient(client: mockClient);
    final res1 = await client.browse(
      const ContentSource(
        id: 'json_edit_test',
        name: '测试',
        type: ContentSourceType.json,
        url: 'https://rule.example/v1.json',
      ),
    );
    expect(res1.items.single.title, '旧版影片');

    final res2 = await client.browse(
      const ContentSource(
        id: 'json_edit_test',
        name: '测试',
        type: ContentSourceType.json,
        url: 'https://rule.example/v2.json',
      ),
    );
    expect(res2.items.single.title, '新版影片');

    await expectLater(
      client.browse(
        const ContentSource(
          id: 'js_html_err',
          name: '误填域名',
          type: ContentSourceType.js,
          url: 'https://site.example/not_js.html',
        ),
      ),
      throwsA(
        isA<ContentSourceException>().having(
          (e) => e.message,
          'message',
          contains('HTML 网页'),
        ),
      ),
    );
  });
}
