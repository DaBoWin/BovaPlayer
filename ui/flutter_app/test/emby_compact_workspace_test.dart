import 'dart:convert';
import 'dart:io';

import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart' as application;
import 'package:bova_player_flutter/core/widgets/desktop_sidebar.dart';
import 'package:bova_player_flutter/core/widgets/shell_top_bar.dart';
import 'package:bova_player_flutter/emby_page.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fixtureFont = 'BovaOfflineFixture';
const _serverName = 'Offline Emby Fixture';
const _libraryId = 'fixture-library';
const _libraryTitle =
    'Classic Cinema Collection — restored UHD, festival editions and international director archives';
const _folderIds = ['folder-one', 'folder-two', 'folder-three', 'folder-four'];
const _folderTitles = [
  'Restored Collections',
  'International Director Archives',
  'Festival Editions and Long Running Retrospectives',
  'A Very Long Current Directory Name That Must Appear Once And Stay On The Same Toolbar Row',
];
const _movieTitle = 'The Lighthouse Archive';
const _goldenKey = ValueKey('emby-offline-desktop-fixture');

/// Emby-shaped response envelopes, served entirely in memory. No real server,
/// user session, playback backend or network authentication is involved.
class _EmbyFixture {
  final int authenticationStatus;
  final requests = <http.Request>[];
  late final MockClient client = MockClient(_respond);

  _EmbyFixture({this.authenticationStatus = 200});

  static Map<String, dynamic> folder(String id, String name) => {
        'Id': id,
        'Name': name,
        'Type': 'Folder',
        'IsFolder': true,
        'ChildCount': 2,
      };

  static Map<String, dynamic> movie(int index) => {
        'Id': 'fixture-movie-$index',
        'Name': index == 0 ? _movieTitle : 'Archive Film ${index + 1}',
        'Type': 'Movie',
        'IsFolder': false,
        'ProductionYear': 1980 + index,
        'Overview': 'An offline fixture entry for workspace layout regression.',
        'RunTimeTicks': 54000000000,
        'ImageTags': <String, dynamic>{},
        'MediaSources': <dynamic>[],
      };

  static List<Map<String, dynamic>> children(String parentId) {
    if (parentId == _libraryId) {
      return [
        folder(_folderIds.first, _folderTitles.first),
        for (var index = 0; index < 17; index++) movie(index),
      ];
    }
    final level = _folderIds.indexOf(parentId);
    if (level < 0) return [];
    return [
      if (level + 1 < _folderIds.length)
        folder(_folderIds[level + 1], _folderTitles[level + 1]),
      movie(0),
    ];
  }

  static http.Response json(Object data, {int status = 200}) => http.Response(
        jsonEncode(data),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  static http.Response items(List<Map<String, dynamic>> entries) => json({
        'Items': entries,
        'TotalRecordCount': entries.length,
        'StartIndex': 0,
      });

  Future<http.Response> _respond(http.Request request) async {
    requests.add(request);
    final path = request.url.path;
    if (path == '/Users/AuthenticateByName') {
      if (authenticationStatus != 200) {
        return json({'ErrorCode': 'OfflineFixtureFailure'},
            status: authenticationStatus);
      }
      return json({
        'AccessToken': 'offline-fixture-token',
        'User': {'Id': 'fixture-user', 'Name': 'Offline Viewer'},
      });
    }
    if (path == '/Users/fixture-user') {
      return json({'Id': 'fixture-user', 'Name': 'Offline Viewer'});
    }
    if (path.endsWith('/Views')) {
      return items([
        {
          'Id': _libraryId,
          'Name': _libraryTitle,
          'Type': 'CollectionFolder',
          'CollectionType': 'movies',
          'IsFolder': true,
        },
      ]);
    }
    if (path.endsWith('/Latest')) return json(<dynamic>[]);
    if (path.endsWith('/Resume')) return items([]);
    if (path == '/Users/fixture-user/Items') {
      // Dashboard previews are intentionally empty. The browser receives a
      // navigable collection fixture to exercise deep ancestor navigation.
      if (request.url.queryParameters.containsKey('Limit')) return items([]);
      return items(children(request.url.queryParameters['ParentId'] ?? ''));
    }
    if (path.endsWith('/PlaybackInfo')) {
      return json({'MediaSources': <dynamic>[], 'PlaySessionId': 'offline'});
    }
    throw StateError('Unexpected offline fixture request: ${request.url}');
  }

  List<http.Request> get browserRequests => requests
      .where((request) =>
          request.method == 'GET' &&
          request.url.path == '/Users/fixture-user/Items' &&
          request.url.queryParameters.containsKey('ParentId') &&
          !request.url.queryParameters.containsKey('Limit'))
      .toList();

  int get viewRequests =>
      requests.where((request) => request.url.path.endsWith('/Views')).length;

  EmbyPage page() => EmbyPage(
        embedded: true,
        initialServer: EmbyServer(
          id: 'offline-fixture-source',
          name: _serverName,
          url: 'https://emby.fixture.invalid',
          username: 'offline-fixture-viewer',
          password: 'offline-fixture-password',
        ),
        httpClient: client,
        connectionTimeout: const Duration(seconds: 2),
        requestTimeout: const Duration(seconds: 2),
      );
}

/// Use the SDK's offline Roboto rather than Ahem blocks so the PNG is readable.
/// FLUTTER_ROOT is supplied by the workspace env script; executable ancestry
/// also supports a conventional Flutter checkout without machine-specific paths.
Future<void> _loadFixtureFont() async {
  final roots = <Directory>[
    if (Platform.environment['FLUTTER_ROOT'] case final String root)
      Directory(root),
  ];
  var current = File(Platform.resolvedExecutable).parent;
  while (true) {
    roots.add(current);
    if (current.parent.path == current.path) break;
    current = current.parent;
  }
  for (final root in roots) {
    final regular = File(
        '${root.path}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
    if (!await regular.exists()) continue;
    final loader = FontLoader(_fixtureFont);
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final file = File(
          '${root.path}/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf');
      loader.addFont(
          Future.value(ByteData.sublistView(await file.readAsBytes())));
    }
    await loader.load();
    // Widget-test engines do not automatically load icon fonts for goldens.
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    return;
  }
  throw StateError('Offline SDK Roboto not found; source the workspace env.sh');
}

ThemeData _theme() {
  final theme = application.AppTheme.lightTheme;
  return theme.copyWith(
    textTheme: theme.textTheme.apply(fontFamily: _fixtureFont),
    primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: _fixtureFont),
  );
}

Widget _app(Widget body) => ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        theme: _theme(),
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: body),
      ),
    );

S _localizations(WidgetTester tester) =>
    S.of(tester.element(find.byType(EmbyPage)));

Future<void> _open(
  WidgetTester tester,
  _EmbyFixture fixture, {
  double width = 1000,
  double height = 760,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(fixture.client.close);
  await tester.pumpWidget(_app(fixture.page()));
  await tester.pumpAndSettle();
}

Future<void> _openBrowser(
  WidgetTester tester,
  _EmbyFixture fixture, {
  double width = 1000,
}) async {
  await _open(tester, fixture, width: width);
  final showAll = find.text(_localizations(tester).embyShowAll);
  expect(showAll, findsOneWidget);
  await tester.ensureVisible(showAll);
  await tester.tap(showAll);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('emby-browser-toolbar')), findsOneWidget);
}

void _expectSingleToolbar(WidgetTester tester) {
  expect(find.byType(EmbyPage), findsOneWidget);
  expect(find.byType(ShellTopBar), findsOneWidget);
  expect(ShellTopBar.height, 48);
  expect(tester.getSize(find.byType(ShellTopBar)).height, 48);
  expect(find.byType(AppBar), findsNothing);
  expect(tester.takeException(), isNull);
}

void _expectBrowserToolbar(WidgetTester tester, String currentTitle) {
  _expectSingleToolbar(tester);
  final toolbar = find.byType(ShellTopBar);
  final l = _localizations(tester);
  expect(find.byType(WorkspaceBreadcrumbs), findsOneWidget);
  expect(find.text(currentTitle), findsOneWidget);
  final title = find.descendant(of: toolbar, matching: find.text(currentTitle));
  expect(title, findsOneWidget);
  final text = tester.widget<Text>(title);
  expect(text.maxLines, 1);
  expect(text.overflow, TextOverflow.ellipsis);
  expect(find.text(l.embyBrowseSubtitle), findsNothing);
  // The old standalone breadcrumb strip was a horizontal scroll view.
  expect(
    find.descendant(
      of: find.byType(EmbyPage),
      matching: find.byType(SingleChildScrollView),
    ),
    findsNothing,
  );

  for (final key in [
    'workspace-toolbar-back',
    'emby-browser-refresh',
    'emby-browser-sort',
    'emby-browser-view',
    'emby-browser-home',
  ]) {
    final action = find.byKey(ValueKey(key));
    expect(action, findsOneWidget);
    expect(find.descendant(of: toolbar, matching: action), findsOneWidget);
    expect((tester.getCenter(action).dy - tester.getCenter(title).dy).abs(),
        lessThanOrEqualTo(1));
  }
  final metadata = tester.widget<ShellTopBar>(toolbar).subtitle;
  expect(metadata, isNotNull);
  final displayedCount = find.text(metadata!);
  if (displayedCount.evaluate().isNotEmpty) {
    expect(displayedCount, findsOneWidget,
        reason: 'No separate bottom/header item-count row');
    expect(
        find.descendant(of: toolbar, matching: displayedCount), findsOneWidget);
    expect(
        (tester.getCenter(displayedCount).dy - tester.getCenter(title).dy)
            .abs(),
        lessThanOrEqualTo(1));
  }
}

void _expectRequest(_EmbyFixture fixture, String parentId,
    {String sortBy = 'DateCreated', String sortOrder = 'Descending'}) {
  final request = fixture.browserRequests.last;
  expect(request.url.queryParameters['ParentId'], parentId);
  expect(request.url.queryParameters['SortBy'], sortBy);
  expect(request.url.queryParameters['SortOrder'], sortOrder);
  expect(request.url.queryParameters['Recursive'], 'true');
  expect(request.url.queryParameters['IncludeItemTypes'], 'Movie,Series');
  expect(request.headers['X-Emby-Authorization'],
      contains('offline-fixture-token'));
}

Future<void> _enterFolders(WidgetTester tester) async {
  for (final title in _folderTitles) {
    final folder = find.text(title);
    expect(folder, findsOneWidget);
    await tester.ensureVisible(folder);
    await tester.tap(folder);
    await tester.pumpAndSettle();
    _expectBrowserToolbar(tester, title);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFixtureFont);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Flutter's test binding blocks image HTTP with a 400 response. Emby's
    // existing errorBuilders render offline icon/background fallbacks instead
    // of contacting a real image server; clear cached failures between tests.
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  testWidgets('embedded浏览只有一个48高toolbar，长标题/数量/操作共用一行', (tester) async {
    final fixture = _EmbyFixture();
    await _openBrowser(tester, fixture);
    _expectBrowserToolbar(tester, _libraryTitle);
    final count = _localizations(tester).embyItemCount(18);
    expect(find.text(count), findsOneWidget);
    expect(
        find.byKey(const ValueKey('workspace-toolbar-meta')), findsOneWidget);
    _expectRequest(fixture, _libraryId);
  });

  testWidgets('刷新保持当前ParentId及全部排序，列表/网格切换不额外请求', (tester) async {
    final fixture = _EmbyFixture();
    await _openBrowser(tester, fixture);
    final l = _localizations(tester);
    var requestCount = fixture.browserRequests.length;
    await tester.tap(find.byKey(const ValueKey('emby-browser-refresh')));
    await tester.pumpAndSettle();
    expect(fixture.browserRequests.length, ++requestCount);
    _expectRequest(fixture, _libraryId);

    for (final sort in [
      (label: l.embyServerName, by: 'SortName', order: 'Ascending'),
      (label: l.embyYearSort, by: 'ProductionYear', order: 'Descending'),
      (label: l.embyRatingSort, by: 'CommunityRating', order: 'Descending'),
      (label: l.embyLatestAdded, by: 'DateCreated', order: 'Descending'),
    ]) {
      await tester.tap(find.byKey(const ValueKey('emby-browser-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(sort.label));
      await tester.pumpAndSettle();
      expect(fixture.browserRequests.length, ++requestCount);
      _expectRequest(fixture, _libraryId,
          sortBy: sort.by, sortOrder: sort.order);
      await tester.tap(find.byKey(const ValueKey('emby-browser-refresh')));
      await tester.pumpAndSettle();
      expect(fixture.browserRequests.length, ++requestCount);
      _expectRequest(fixture, _libraryId,
          sortBy: sort.by, sortOrder: sort.order);
      _expectBrowserToolbar(tester, _libraryTitle);
    }

    await tester.tap(find.byKey(const ValueKey('emby-browser-view')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('list_DateCreated_18')), findsOneWidget);
    expect(find.byTooltip(l.embyGridView), findsOneWidget);
    expect(fixture.browserRequests.length, requestCount);
    _expectBrowserToolbar(tester, _libraryTitle);
    await tester.tap(find.byKey(const ValueKey('emby-browser-view')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('grid_DateCreated_18')), findsOneWidget);
    expect(find.byTooltip(l.embyListView), findsOneWidget);
    expect(fixture.browserRequests.length, requestCount);
  });

  testWidgets('宽窗口行内祖先可点击并重新加载对应ParentId', (tester) async {
    final fixture = _EmbyFixture();
    await _openBrowser(tester, fixture, width: 1200);
    await tester.tap(find.text(_folderTitles.first));
    await tester.pumpAndSettle();
    _expectBrowserToolbar(tester, _folderTitles.first);
    _expectRequest(fixture, _folderIds.first);
    expect(find.byKey(const ValueKey('workspace-breadcrumb-ancestors')),
        findsNothing);

    final ancestor = find.descendant(
      of: find.byType(ShellTopBar),
      matching: find.text(_libraryTitle),
    );
    await tester.tap(ancestor);
    await tester.pumpAndSettle();
    _expectRequest(fixture, _libraryId);
    _expectBrowserToolbar(tester, _libraryTitle);
  });

  for (final width in [360.0, 600.0]) {
    testWidgets('宽${width.toInt()}深层目录祖先折入菜单，back/home仍同栏且无overflow',
        (tester) async {
      final fixture = _EmbyFixture();
      await _openBrowser(tester, fixture, width: width);
      _expectBrowserToolbar(tester, _libraryTitle);
      await _enterFolders(tester);
      _expectRequest(fixture, _folderIds.last);
      final ancestorMenu =
          find.byKey(const ValueKey('workspace-breadcrumb-ancestors'));
      expect(ancestorMenu, findsOneWidget);
      await tester.tap(ancestorMenu);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(_folderTitles.first));
      await tester.tap(find.text(_folderTitles.first));
      await tester.pumpAndSettle();
      _expectRequest(fixture, _folderIds.first);
      _expectBrowserToolbar(tester, _folderTitles.first);

      // Refresh must follow the ancestor selection, not the previous deep id.
      await tester.tap(find.byKey(const ValueKey('emby-browser-refresh')));
      await tester.pumpAndSettle();
      _expectRequest(fixture, _folderIds.first);
      await tester.tap(find.byKey(const ValueKey('workspace-toolbar-back')));
      await tester.pumpAndSettle();
      _expectRequest(fixture, _libraryId);
      _expectBrowserToolbar(tester, _libraryTitle);
      final beforeHome = fixture.viewRequests;
      await tester.tap(find.byKey(const ValueKey('emby-browser-home')));
      await tester.pumpAndSettle();
      expect(fixture.viewRequests, beforeHome + 1);
      expect(
          find.byKey(const ValueKey('emby-dashboard-toolbar')), findsOneWidget);
      _expectSingleToolbar(tester);
    });
  }

  testWidgets('Dashboard刷新仍只有一个48高toolbar', (tester) async {
    final fixture = _EmbyFixture();
    await _open(tester, fixture, width: 600);
    expect(
        find.byKey(const ValueKey('emby-dashboard-toolbar')), findsOneWidget);
    _expectSingleToolbar(tester);
    final l = _localizations(tester);
    expect(
        find.descendant(
            of: find.byType(ShellTopBar), matching: find.text(_serverName)),
        findsOneWidget);
    final beforeRefresh = fixture.viewRequests;
    await tester.tap(find.descendant(
      of: find.byType(ShellTopBar),
      matching: find.byTooltip(l.embyRefresh),
    ));
    await tester.pumpAndSettle();
    expect(fixture.viewRequests, beforeRefresh + 1);
    _expectSingleToolbar(tester);
  });

  testWidgets('Detail没有旧浮动导航，back/home返回后也只有一个toolbar', (tester) async {
    final fixture = _EmbyFixture();
    await _openBrowser(tester, fixture);
    await tester.tap(find.text(_movieTitle));
    await tester.pumpAndSettle();
    _expectSingleToolbar(tester);
    expect(
        find.descendant(
            of: find.byType(ShellTopBar), matching: find.text(_movieTitle)),
        findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);
    expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
    expect(
        fixture.requests.where((request) =>
            request.method == 'POST' &&
            request.url.path.endsWith('/PlaybackInfo')),
        hasLength(1));

    await tester.tap(find.byKey(const ValueKey('workspace-toolbar-back')));
    await tester.pumpAndSettle();
    _expectBrowserToolbar(tester, _libraryTitle);
    await tester.tap(find.text(_movieTitle));
    await tester.pumpAndSettle();
    final l = _localizations(tester);
    await tester.tap(find.descendant(
      of: find.byType(ShellTopBar),
      matching: find.byTooltip(l.embyHome),
    ));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('emby-dashboard-toolbar')), findsOneWidget);
    _expectSingleToolbar(tester);
  });

  testWidgets('连接失败保持一个toolbar及可见错误/重试，不使用真实服务', (tester) async {
    final fixture = _EmbyFixture(authenticationStatus: 503);
    await _open(tester, fixture, width: 360);
    _expectSingleToolbar(tester);
    expect(find.text('Cannot connect to $_serverName'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    expect(find.byKey(const ValueKey('emby-connection-retry')), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(ShellTopBar), matching: find.text(_serverName)),
        findsOneWidget);
    expect(find.textContaining('offline-fixture-password'), findsNothing);
    expect(fixture.viewRequests, 0);
  });

  testWidgets('1440x760 offline DesktopSidebar + Emby workspace fixture golden',
      (tester) async {
    final fixture = _EmbyFixture();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(fixture.client.close);
    var settingsTaps = 0;
    var logoutTaps = 0;
    await tester.pumpWidget(_app(RepaintBoundary(
      key: _goldenKey,
      child: ColoredBox(
        color: _theme().colorScheme.surface,
        // Mirror the flat desktop shell: only native traffic-light clearance,
        // with no floating outer panel, horizontal gutter or second top bar.
        child: SafeArea(
          minimum: EdgeInsets.only(top: Platform.isMacOS ? 24 : 0),
          child: Row(
            children: [
              DesktopSidebar(
                isExpanded: true,
                profileName: 'Offline Fixture',
                profileSubtitle: 'Local test data only',
                avatar: const CircleAvatar(
                  radius: 12,
                  child: Text('F', style: TextStyle(fontSize: 12)),
                ),
                destinations: [
                  DesktopSidebarDestination(
                    label: 'Home',
                    icon: Icons.home_outlined,
                    activeIcon: Icons.home_rounded,
                    isSelected: false,
                    onTap: () {},
                  ),
                  DesktopSidebarDestination(
                    label: 'Player',
                    icon: Icons.play_circle_outline,
                    activeIcon: Icons.play_circle,
                    isSelected: false,
                    onTap: () {},
                  ),
                  DesktopSidebarDestination(
                    label: 'Media Library',
                    icon: Icons.video_library_outlined,
                    activeIcon: Icons.video_library,
                    isSelected: true,
                    onTap: () {},
                  ),
                  DesktopSidebarDestination(
                    label: 'Account',
                    icon: Icons.person_outline,
                    activeIcon: Icons.person,
                    isSelected: false,
                    onTap: () {},
                  ),
                ],
                onToggle: () {},
                onAccountTap: () {},
                onSettingsTap: () => settingsTaps++,
                onLogoutTap: () => logoutTaps++,
              ),
              Expanded(child: fixture.page()),
            ],
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    // Native asset decoding must finish outside FakeAsync before the capture;
    // pumpAndSettle alone may leave the real brand image undecoded.
    await tester.runAsync(() => precacheImage(
          const AssetImage('assets/icon_new.png'),
          tester.element(find.byType(DesktopSidebar)),
        ));
    await tester.pumpAndSettle();
    final l = _localizations(tester);
    await tester.tap(find.text(l.embyShowAll));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.settingsTitle));
    await tester.tap(find.byTooltip(l.sidebarSignOut));
    await tester.pumpAndSettle();
    expect(settingsTaps, 1);
    expect(logoutTaps, 1);
    expect(tester.getSize(find.byKey(_goldenKey)), const Size(1440, 760));
    expect(tester.getSize(find.byType(DesktopSidebar)).width, 180);
    expect(tester.getTopLeft(find.byType(DesktopSidebar)).dx, 0);
    expect(tester.getTopLeft(find.byType(ShellTopBar)).dx, 180);
    expect(tester.getTopLeft(find.byType(ShellTopBar)).dy,
        Platform.isMacOS ? 24 : 0);
    _expectBrowserToolbar(tester, _libraryTitle);
    await expectLater(
      find.byKey(_goldenKey),
      matchesGoldenFile('goldens/emby_compact_workspace_fixture_1440x760.png'),
    );
  });
}
