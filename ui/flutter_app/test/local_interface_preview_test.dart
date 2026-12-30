import 'dart:io';
import 'dart:ui' as ui;

import 'package:bova_player_flutter/core/providers/locale_provider.dart';
import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/core/theme/bova_icons.dart';
import 'package:bova_player_flutter/core/widgets/bova_bottom_nav.dart';
import 'package:bova_player_flutter/core/widgets/main_navigation.dart';
import 'package:bova_player_flutter/features/auth/domain/entities/user.dart';
import 'package:bova_player_flutter/features/auth/presentation/pages/login_page_redesign.dart';
import 'package:bova_player_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:bova_player_flutter/features/discover/pages/discover_bookmarks_page.dart';
import 'package:bova_player_flutter/features/discover/pages/discover_search_page.dart';
import 'package:bova_player_flutter/features/settings/pages/settings_page.dart';
import 'package:bova_player_flutter/features/settings/widgets/tmdb_credential_settings.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:bova_player_flutter/player/player_start_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Fake with ChangeNotifier implements AuthProvider {
  @override
  String? get errorMessage => null;
  @override
  User? get user => null;
  @override
  Future<void> refreshUser() async {}
  @override
  bool get isAuthenticated => false;
}

Widget _app(Widget screen,
        {bool dark = false, Locale locale = const Locale('zh')}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: screen,
      ),
    );

Future<void> _command(WidgetTester tester, LogicalKeyboardKey key) async {
  final modifier = Platform.isMacOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'ENVIRONMENT=test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('window_manager'), (call) async => false);
  });

  testWidgets(
      'desktop search, feeds and settings preserve the active workspace',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1120, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(const MainNavigation()));
    await tester.pumpAndSettle();
    final l = S.of(tester.element(find.byType(MainNavigation)));
    final back = find.byKey(const ValueKey('workspace-toolbar-back'));
    expect(find.byTooltip(l.switchHomeSource), findsOneWidget);
    expect(find.byType(SettingsPage, skipOffstage: false), findsNothing);
    await _command(tester, LogicalKeyboardKey.keyF);
    expect(find.byType(DiscoverSearchPage), findsOneWidget);
    await _command(tester, LogicalKeyboardKey.keyF);
    expect(
        find.byType(DiscoverSearchPage, skipOffstage: false), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.navMovies));
    await tester.pumpAndSettle();
    final movies = find.text(l.discoverTmdbCredentials(l.navMovies));
    expect(movies, findsOneWidget);
    await tester.tap(find.byTooltip(l.actionBookmarks));
    await tester.pumpAndSettle();
    expect(find.byType(DiscoverBookmarksPage), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(movies, findsOneWidget);
    await _command(tester, LogicalKeyboardKey.digit2);
    expect(find.byType(PlayerStartView), findsOneWidget);
    await tester.tap(find.byTooltip(l.actionSearchMedia));
    await tester.pumpAndSettle();
    expect(find.byType(DiscoverSearchPage), findsOneWidget);
    await _command(tester, LogicalKeyboardKey.comma);
    expect(find.byType(SettingsPage), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(DiscoverSearchPage), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(PlayerStartView), findsOneWidget);
    await _command(tester, LogicalKeyboardKey.digit1);
    expect(movies, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('discover-configure-tmdb')));
    await tester.pumpAndSettle();
    expect(find.byType(TmdbCredentialSettings), findsOneWidget);
    expect(find.byType(TextField).first.hitTestable(), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(movies, findsOneWidget);
  });

  // Screenshots are opt-in. Normal CI uses neither host fonts nor file output.
  final output = Platform.environment['BOVA_PREVIEW_DIR'];
  if (output == null || output.isEmpty || !Platform.isMacOS) return;
  testWidgets('render offline interface previews', (tester) async {
    await tester.runAsync(_loadPreviewFonts);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shadows = debugDisableShadows;
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = shadows);

    Future<void> capture(String name, Size size, Widget screen,
        {bool dark = false, Locale locale = const Locale('zh')}) async {
      final key = GlobalKey();
      tester.view.physicalSize = size;
      await tester.pumpWidget(_app(RepaintBoundary(key: key, child: screen),
          dark: dark, locale: locale));
      await tester.pumpAndSettle();
      await tester.runAsync(() => precacheImage(
          const AssetImage('assets/icon_new.png'), key.currentContext!));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$output/$name.png')
              .writeAsBytes(data!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      expect(tester.takeException(), isNull);
    }

    const phone = Size(390, 844);
    await capture('login', phone, const LoginPageRedesign(), dark: true);
    await capture(
        'player',
        phone,
        Scaffold(
          extendBody: true,
          bottomNavigationBar:
              BovaBottomNav(currentIndex: 1, onTap: (_) {}, items: const [
            BovaBottomNavItem(
                icon: BovaIcons.homeOutline,
                activeIcon: BovaIcons.homeFilled,
                label: '发现'),
            BovaBottomNavItem(
                icon: BovaIcons.playerOutline,
                activeIcon: BovaIcons.playerFilled,
                label: '播放'),
            BovaBottomNavItem(
                icon: BovaIcons.libraryOutline,
                activeIcon: BovaIcons.libraryFilled,
                label: '媒体库'),
            BovaBottomNavItem(
                icon: BovaIcons.personOutline,
                activeIcon: BovaIcons.personFilled,
                label: '账号'),
          ]),
          body: PlayerStartView(
              mobile: true,
              isPicking: false,
              errorMessage: null,
              recentFiles: const ['Films/Mountain.mov', 'Films/Train.mp4'],
              onPickFile: () {},
              onOpen: (_) {}),
        ));
    await capture('settings', phone, const SettingsPage());
    await capture('settings-en', phone, const SettingsPage(),
        dark: true, locale: const Locale('en'));
    await capture('home', const Size(1120, 760), const MainNavigation());
  });
}

Future<void> _loadPreviewFonts() async {
  for (final entry in {
    'CupertinoSystemText': 'SFNS.ttf',
    'CupertinoSystemDisplay': 'SFNS.ttf',
    'PingFang SC': 'STHeiti Light.ttc',
    'Hiragino Sans GB': 'Hiragino Sans GB.ttc',
  }.entries) {
    final file = File('/System/Library/Fonts/${entry.value}');
    if (!await file.exists()) continue;
    final loader = FontLoader(entry.key)
      ..addFont(file.readAsBytes().then(ByteData.sublistView));
    await loader.load();
  }
  for (final entry in {
    'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    'packages/cupertino_icons/CupertinoIcons':
        'packages/cupertino_icons/assets/CupertinoIcons.ttf',
  }.entries) {
    final loader = FontLoader(entry.key)..addFont(rootBundle.load(entry.value));
    await loader.load();
  }
}
