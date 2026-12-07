import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/core/widgets/shell_top_bar.dart';
import 'package:bova_player_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:bova_player_flutter/features/media_library/controllers/media_library_controller.dart';
import 'package:bova_player_flutter/features/media_library/models/media_source.dart';
import 'package:bova_player_flutter/features/media_library/pages/indexed_library_page.dart';
import 'package:bova_player_flutter/features/media_library/services/media_library_index.dart';
import 'package:bova_player_flutter/features/media_library/services/rust_library_bridge.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:bova_player_flutter/media_library_page.dart';
import 'package:bova_player_flutter/models/network_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _longFolder =
    'A very long original folder name that must remain unchanged on the server';
const _source = MediaSource(
  id: 'offline-ftp',
  name: 'Offline FTP source',
  type: SourceType.ftp,
  url: 'ftp://fixture.invalid:21',
  username: 'fixture',
);

// No Supabase initialization or real authentication is needed by the fixture.
class _OfflineAuth extends ChangeNotifier implements AuthProvider {
  @override
  bool get isAuthenticated => true;
  @override
  bool get isSyncEnabled => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineController extends MediaLibraryController {
  MediaSource? selected;
  String path = '/';
  int syncCalls = 0;
  final visitedPaths = <String>[];

  @override
  Future<void> initialize() async {}
  @override
  List<MediaSource> get sources => const [_source];
  @override
  MediaSource? get activeSource => selected;
  @override
  String get currentPath => path;
  @override
  bool get isLoading => false;
  @override
  String? get errorMessage => null;
  @override
  List<NetworkFile> get currentItems => [
        NetworkFile(
            name: 'sample.mkv', path: '$path/sample.mkv', isDirectory: false),
      ];
  @override
  Future<void> connectToSource(MediaSource source) async {
    selected = source;
    path = '/Parent/$_longFolder';
    notifyListeners();
  }

  @override
  Future<void> loadDirectory(String value) async {
    path = value;
    visitedPaths.add(value);
    notifyListeners();
  }

  @override
  void leaveFileBrowser() {
    selected = null;
    path = '/';
    notifyListeners();
  }

  @override
  Future<String> refreshAndSync(AuthProvider authProvider) async {
    syncCalls++;
    return 'sync_complete';
  }
}

IndexedEntry _entry(String title, String scrape) => IndexedEntry(
      id: title,
      sourceId: 'fixture',
      sourceKind: 'local',
      identity: 'file:///fixture',
      path: '/fixture/$title.mkv',
      relativePath: '$title.mkv',
      title: title,
      year: 2025,
      season: null,
      episode: null,
      kind: 'Movie',
      sizeBytes: 1024,
      modified: 1,
      scrape: scrape,
      metadata: null,
      playbackUrl: 'file:///fixture/$title.mkv',
      addedAt: 1,
    );

class _OfflineIndex extends MediaLibraryIndex {
  final entries = [_entry('Alpha', 'Matched'), _entry('Beta', 'Pending')];
  @override
  List<IndexedEntry> get all => [...entries];
  @override
  bool get isRustBacked => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> mount(WidgetTester tester, Widget page,
      {double width = 1200}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: page),
      ),
    ));
    await tester.pumpAndSettle();
    final initialError = tester.takeException();
    if (initialError != null) debugDumpRenderTree();
    expect(initialError, isNull);
  }

  Future<_OfflineController> mountLibrary(WidgetTester tester,
      {double width = 1200, VoidCallback? changed}) async {
    final controller = _OfflineController();
    final auth = _OfflineAuth();
    await mount(
        tester,
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: MediaLibraryPage(
              embedded: true,
              controller: controller,
              onSourcesChanged: changed),
        ),
        width: width);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      auth.dispose();
    });
    return controller;
  }

  void expectSingleToolbar(WidgetTester tester) {
    expect(find.byType(ShellTopBar), findsOneWidget);
    expect(tester.getSize(find.byType(ShellTopBar)).height, ShellTopBar.height);
    expect(tester.takeException(), isNull);
  }

  testWidgets('source overview keeps sync and all three add-source protocols',
      (tester) async {
    var changed = 0;
    final controller = await mountLibrary(tester, changed: () => changed++);
    expectSingleToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('media-sources-refresh')));
    await tester.pumpAndSettle();
    expect(controller.syncCalls, 1);
    expect(changed, 1);
    await tester.tap(find.byKey(const ValueKey('media-sources-add')));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final l = S.of(tester.element(find.byType(MediaLibraryPage)));
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.textContaining('Emby')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text(l.addSmbShare)),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text(l.addFtpServer)),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'real file browser displays its original directory once and navigates parents',
      (tester) async {
    final controller = await mountLibrary(tester);
    await controller.connectToSource(_source);
    await tester.pumpAndSettle();
    expectSingleToolbar(tester);
    expect(find.text(_longFolder), findsOneWidget);
    final title = tester.widget<Text>(find.text(_longFolder));
    expect(title.maxLines, 1);
    expect(title.overflow, TextOverflow.ellipsis);
    expect(find.text('sample.mkv'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workspace-toolbar-back')));
    await tester.pump();
    expect(controller.path, '/Parent');
    expectSingleToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('workspace-toolbar-back')));
    await tester.pump();
    expect(controller.path, '/');
    await tester.tap(find.byKey(const ValueKey('workspace-toolbar-back')));
    await tester.pump();
    expect(controller.selected, isNull);
    expectSingleToolbar(tester);
    expect(find.byKey(const ValueKey('media-sources-add')), findsOneWidget);
  });

  testWidgets('narrow file breadcrumbs retain exact ancestor paths',
      (tester) async {
    final controller = await mountLibrary(tester, width: 360);
    await controller.connectToSource(_source);
    await tester.pump();
    expectSingleToolbar(tester);
    await tester
        .tap(find.byKey(const ValueKey('workspace-breadcrumb-ancestors')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Parent'));
    await tester.pumpAndSettle();
    expect(controller.visitedPaths.last, '/Parent');
    expectSingleToolbar(tester);
  });

  testWidgets(
      'source-index transitions have exactly one toolbar even before settling',
      (tester) async {
    await mountLibrary(tester);
    final l = S.of(tester.element(find.byType(MediaLibraryPage)));
    await tester.tap(find.text(l.indexedLibraryEntryTitle));
    await tester.pump();
    expectSingleToolbar(tester);
    expect(
        find.byKey(const ValueKey('indexed-library-toolbar')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('workspace-toolbar-back')));
    await tester.pump();
    expectSingleToolbar(tester);
    expect(find.byKey(const ValueKey('media-sources-toolbar')), findsOneWidget);
  });

  testWidgets(
      'indexed search, filtering, playback and scanning stay on one row',
      (tester) async {
    final index = _OfflineIndex();
    var scans = 0;
    String? played;
    await mount(
        tester,
        IndexedLibraryPage(
          embedded: true,
          index: index,
          onScan: () async => scans++,
          onPlay: (entry) => played = entry.id,
          onExit: () {},
        ));
    expectSingleToolbar(tester);
    final l = S.of(tester.element(find.byType(IndexedLibraryPage)));
    expect(find.text(l.indexedLibraryCount(2)), findsNothing);
    expect(find.textContaining(l.indexedLibraryCount(2)), findsOneWidget);
    await tester.tap(find.text('Alpha'));
    expect(played, 'Alpha');
    await tester.enterText(
        find.byKey(const ValueKey('indexed-library-search')), 'Beta');
    await tester.pump();
    expect(find.text('Alpha'), findsNothing);
    expect(
        find.descendant(of: find.byType(GridView), matching: find.text('Beta')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('indexed-library-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((widget) =>
        widget is CheckedPopupMenuItem<String> && widget.value == 'Matched'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byType(GridView), matching: find.text('Beta')),
        findsNothing);
    await tester.tap(find.byKey(const ValueKey('indexed-library-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((widget) =>
        widget is CheckedPopupMenuItem<String> && widget.value == 'Pending'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byType(GridView), matching: find.text('Beta')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('indexed-library-scan')));
    await tester.pumpAndSettle();
    expect(scans, 1);
    expectSingleToolbar(tester);
  });

  testWidgets('narrow indexed search remains available and survives widening',
      (tester) async {
    await mount(
        tester,
        IndexedLibraryPage(
          embedded: true,
          index: _OfflineIndex(),
          onScan: () async {},
          onPlay: (_) {},
          onExit: () {},
        ),
        width: 360);
    expectSingleToolbar(tester);
    await tester
        .tap(find.byKey(const ValueKey('indexed-library-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('indexed-library-search')), 'Beta');
    final l = S.of(tester.element(find.byType(IndexedLibraryPage)));
    await tester.tap(find.text(l.confirm));
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byType(GridView), matching: find.text('Beta')),
        findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    tester.view.physicalSize = const Size(1200, 720);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
        find.byKey(const ValueKey('indexed-library-search')));
    expect(field.controller!.text, 'Beta');
    expectSingleToolbar(tester);
  });
}
