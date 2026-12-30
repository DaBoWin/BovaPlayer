import 'package:bova_player_flutter/core/providers/locale_provider.dart';
import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/features/auth/domain/entities/user.dart';
import 'package:bova_player_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:bova_player_flutter/features/auth/domain/services/auth_service.dart';
import 'package:bova_player_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:bova_player_flutter/features/content_sources/models/content_source.dart';
import 'package:bova_player_flutter/features/content_sources/services/content_source_store.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_credentials.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_service.dart';
import 'package:bova_player_flutter/features/settings/pages/settings_page.dart';
import 'package:bova_player_flutter/features/settings/widgets/tmdb_credential_settings.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubAuthRepo implements AuthRepository {
  _StubAuthRepo([this.user]);

  final User? user;

  @override
  Stream<User?> get authStateChanges => const Stream<User?>.empty();

  @override
  Future<User?> getCurrentUser() async => user;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

User _user({AccountType accountType = AccountType.free}) => User(
      id: 'settings-user',
      email: 'settings@example.invalid',
      accountType: accountType,
      limits: const AccountLimits(
        maxServers: 10,
        maxDevices: 2,
        storageQuotaMb: 100,
      ),
      usage: const AccountUsage.empty(),
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

class _FakeTmdbService extends TmdbService {
  _FakeTmdbService(this.result);

  final String? result;
  String? receivedToken;
  String? receivedApiKey;

  @override
  Future<String?> testCredentials({
    required String readAccessToken,
    required String apiKey,
  }) async {
    receivedToken = readAccessToken;
    receivedApiKey = apiKey;
    return result;
  }
}

class _SettingsHarness {
  _SettingsHarness({AuthProvider? auth, this.locale = const Locale('en')})
      : authProvider =
            auth ?? AuthProvider(AuthService(_StubAuthRepo(_user())));

  final AuthProvider authProvider;
  final Locale locale;
  final themeProvider = ThemeProvider();
  final localeProvider = LocaleProvider();
}

class _LocaleHost extends StatefulWidget {
  const _LocaleHost({
    required this.provider,
    required this.fallback,
    required this.builder,
  });

  final LocaleProvider provider;
  final Locale fallback;
  final Widget Function(BuildContext context, Locale locale) builder;

  @override
  State<_LocaleHost> createState() => _LocaleHostState();
}

class _LocaleHostState extends State<_LocaleHost> {
  @override
  void initState() {
    super.initState();
    widget.provider.addListener(_onLocaleChanged);
  }

  @override
  void dispose() {
    widget.provider.removeListener(_onLocaleChanged);
    super.dispose();
  }

  void _onLocaleChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      context,
      widget.provider.locale ?? widget.fallback,
    );
  }
}

Widget _wrap(
  Widget child,
  _SettingsHarness harness, {
  bool dark = false,
  double scale = 1.0,
  Size size = const Size(390, 844),
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: harness.authProvider),
      ChangeNotifierProvider<ThemeProvider>.value(value: harness.themeProvider),
      ChangeNotifierProvider<LocaleProvider>.value(
          value: harness.localeProvider),
    ],
    child: _LocaleHost(
      provider: harness.localeProvider,
      fallback: harness.locale,
      builder: (context, locale) => MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              size: size,
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          );
        },
        home: child,
      ),
    ),
  );
}

Future<void> _pumpSettings(
  WidgetTester tester,
  _SettingsHarness harness, {
  bool dark = false,
  double scale = 1.0,
  Size size = const Size(390, 844),
  int initialTabIndex = 0,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(_wrap(
    SettingsPage(initialTabIndex: initialTabIndex),
    harness,
    dark: dark,
    scale: scale,
    size: size,
  ));
  await tester.pumpAndSettle();
}

Future<void> _scrollToText(WidgetTester tester, String text) async {
  final scrollable = find.byType(SingleChildScrollView).first;
  if (!tester.any(find.text(text))) {
    final offstage = find.text(text, skipOffstage: false);
    if (tester.any(offstage)) {
      // The target may be built but outside the viewport cache.
      await tester.ensureVisible(offstage);
      await tester.pumpAndSettle();
      if (tester.any(find.text(text))) return;
    }
  }
  for (var i = 0; i < 12; i++) {
    await tester.drag(scrollable, const Offset(0, -120));
    await tester.pumpAndSettle();
    if (tester.any(find.text(text))) return;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'TMDB_READ_ACCESS_TOKEN=\nTMDB_API_KEY=\n');
    TmdbCredentials.resetForTest();
    // LocaleProvider keeps its preloaded locale in static state; reset it so
    // every test starts from a known language.
    await LocaleProvider().clearLocale();
    final store = ContentSourceStore.instance;
    for (final type in ContentSourceType.values) {
      await store.clearType(type);
    }
  });

  testWidgets('English settings page localizes every tab and general section',
      (tester) async {
    final harness = _SettingsHarness();
    await _pumpSettings(tester, harness);

    final l = S.of(tester.element(find.byType(SettingsPage)));
    expect(l.settingsTitle, 'Settings');

    // Six tabs in the established order, all in English.
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.tabs.length, 6);
    expect(
      tabBar.tabs.map((tab) => (tab as Tab).text).toList(),
      [
        'General',
        'JSON Web Sources',
        'JS Sources',
        'VOD Sources',
        'M3U Live Sources',
        'Quark Drive',
      ],
    );

    // General page content is localized, with no Chinese leftovers.
    for (final text in [
      'Theme',
      'Light',
      'Dark',
      'Cyberpunk Pro',
      'Sweetie Pro',
      'Language',
      'English',
      'Chinese (Simplified)',
      'Playback & audio',
      'Hardware decoding, loudness and equalizer',
      'Content Sources',
      'Manage JSON Web Sources',
      'Manage JS Sources',
      'Manage VOD Sources',
      'Manage M3U Live Sources',
      'None added',
      'Quark Drive',
      'Not signed in. Sign in to play Quark Drive resources.',
      'TMDB Credentials',
    ]) {
      expect(find.text(text), findsWidgets, reason: 'missing "$text"');
    }

    final chinese = RegExp(r'[\u4e00-\u9fff]');
    final visibleTexts = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .where((text) => text.trim().isNotEmpty);
    expect(visibleTexts.where(chinese.hasMatch), isEmpty);
  });

  testWidgets('source rows show localized counts and switch tabs',
      (tester) async {
    await ContentSourceStore.instance.addOrUpdateSource(const ContentSource(
      id: 'json-local',
      name: 'Local JSON',
      type: ContentSourceType.json,
      url: 'https://rule.invalid/site.json',
    ));
    final harness = _SettingsHarness(locale: const Locale('zh'));
    await _pumpSettings(tester, harness);

    expect(find.text('内容源管理'), findsOneWidget);
    expect(find.text('管理JSON 网页源'), findsOneWidget);
    expect(find.text('已添加 1 个'), findsOneWidget);

    final vodRow = find.text('管理VOD 内容源');
    await tester.ensureVisible(vodRow);
    await tester.pumpAndSettle();
    await tester.tap(vodRow);
    await tester.pumpAndSettle();
    expect(find.text('添加VOD源'), findsOneWidget);
  });

  testWidgets('initial tab index opens the matching source tab directly',
      (tester) async {
    final harness = _SettingsHarness();
    await _pumpSettings(tester, harness, initialTabIndex: 2);

    expect(find.text('添加JS源'), findsOneWidget);
    expect(find.text('Theme'), findsNothing);
  });

  testWidgets('language row switches the whole settings page immediately',
      (tester) async {
    final harness = _SettingsHarness(locale: const Locale('en'));
    await _pumpSettings(tester, harness);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);

    final zhRow = find.text('Chinese (Simplified)');
    await tester.ensureVisible(zhRow);
    await tester.pumpAndSettle();
    await tester.tap(zhRow);
    await tester.pumpAndSettle();

    expect(find.text('设置'), findsOneWidget);
    expect(find.text('General'), findsNothing);
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(
      tabBar.tabs.map((tab) => (tab as Tab).text).toList(),
      [
        '通用设置',
        'JSON 网页源',
        'JS 内容源',
        'VOD 内容源',
        'M3U 直播源',
        '夸克网盘',
      ],
    );
    expect(find.text('内容源管理'), findsOneWidget);
  });

  testWidgets('professional theme stays locked for free users', (tester) async {
    final harness = _SettingsHarness();
    await _pumpSettings(tester, harness);

    await _scrollToText(tester, 'Cyberpunk Pro');
    await tester.tap(find.text('Cyberpunk Pro'));
    await tester.pumpAndSettle();

    final l = S.of(tester.element(find.byType(SettingsPage)));
    expect(find.text(l.settingsProThemeLockedMessage('Cyberpunk Pro')),
        findsOneWidget);
    expect(find.text(l.settingsViewPlans), findsOneWidget);
    expect(harness.themeProvider.themeMode, AppThemeMode.light);

    await tester.tap(find.text(l.cancel));
    await tester.pumpAndSettle();
    expect(harness.themeProvider.themeMode, AppThemeMode.light);
  });

  testWidgets('professional theme applies for Pro users', (tester) async {
    final harness = _SettingsHarness(
      auth: AuthProvider(
        AuthService(_StubAuthRepo(_user(accountType: AccountType.pro))),
      ),
    );
    await _pumpSettings(tester, harness);

    await _scrollToText(tester, 'Sweetie Pro');
    await tester.tap(find.text('Sweetie Pro'));
    await tester.pumpAndSettle();

    expect(harness.themeProvider.themeMode, AppThemeMode.sweetiePro);
    expect(
        find.text(
            S.of(tester.element(find.byType(SettingsPage))).settingsViewPlans),
        findsNothing);
  });

  testWidgets('narrow screen, large text and dark mode do not overflow',
      (tester) async {
    final harness = _SettingsHarness();
    await _pumpSettings(
      tester,
      harness,
      dark: true,
      scale: 1.6,
      size: const Size(320, 640),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(TabBar), findsOneWidget);
    expect(
      find.descendant(of: find.byType(TabBar), matching: find.text('General')),
      findsOneWidget,
    );

    // Scroll through the whole general page with large text; overscroll
    // exceptions are reported through takeException.
    final scrollable = find.byType(SingleChildScrollView).first;
    for (var i = 0; i < 6; i++) {
      await tester.drag(scrollable, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Narrow phone: the tab bar scrolls instead of overflowing.
    final tabBarFinder = find.byType(TabBar);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(
      find.descendant(of: tabBarFinder, matching: find.text('Quark Drive')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'embedded settings inside a narrow modal keeps source rows usable',
      (tester) async {
    final harness = _SettingsHarness();
    await tester.binding.setSurfaceSize(const Size(360, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_wrap(
      const Scaffold(
        body: SizedBox(
          width: 360,
          height: 560,
          child: SettingsPage(embedded: true),
        ),
      ),
      harness,
      size: const Size(360, 560),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TabBar), findsOneWidget);
    expect(
      find.descendant(of: find.byType(TabBar), matching: find.text('General')),
      findsOneWidget,
    );
    expect(find.text('TMDB Credentials'), findsOneWidget);
  });

  testWidgets(
      'credential editor is localized, readable and submits by keyboard',
      (tester) async {
    final harness = _SettingsHarness();
    var saved = 0;
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_wrap(
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(22),
          child: SingleChildScrollView(
            child: TmdbCredentialSettings(
              userId: 'settings-user',
              onSaved: () => saved++,
            ),
          ),
        ),
      ),
      harness,
      dark: true,
      scale: 1.3,
      size: const Size(360, 640),
    ));
    await tester.pumpAndSettle();

    final l = S.of(tester.element(find.byType(TmdbCredentialSettings)));
    expect(find.text(l.settingsTmdbReadToken), findsOneWidget);
    expect(find.text(l.settingsTmdbApiKey), findsOneWidget);
    expect(find.byTooltip(l.settingsTmdbShowToken), findsOneWidget);
    expect(find.text(l.settingsTmdbSaveButton), findsOneWidget);

    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.first).obscureText, isTrue);
    expect(tester.getSize(fields.first).height, greaterThan(0));
    expect(tester.getBottomLeft(fields.first).dy,
        lessThan(tester.getTopLeft(fields.last).dy));

    // Next moves focus from the token to the API key without shifting fields.
    await tester.tap(fields.first);
    await tester.pumpAndSettle();
    final apiKeyTopBefore = tester.getTopLeft(fields.last);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(fields.last).focusNode!.hasFocus,
      isTrue,
    );
    expect(tester.getTopLeft(fields.last), apiKeyTopBefore);

    // Done submits the entered credential and shows success feedback.
    await tester.enterText(fields.first, 'fixture-token-123456');
    await tester.tap(fields.last);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(saved, 1);
    expect(TmdbCredentials.isUserProvided, isTrue);
    expect(find.text(l.settingsTmdbSaved), findsOneWidget);
    expect(TmdbCredentials.describe(TmdbCredentials.readAccessToken),
        isNot('fixture-token-123456'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'credential editor reports failed tests in English and stays unsaved',
      (tester) async {
    final harness = _SettingsHarness();
    final service = _FakeTmdbService('invalid_credentials');

    await tester.pumpWidget(_wrap(
      Scaffold(
        body: TmdbCredentialSettings(
          userId: 'settings-user',
          service: service,
        ),
      ),
      harness,
    ));
    await tester.pumpAndSettle();

    final l = S.of(tester.element(find.byType(TmdbCredentialSettings)));
    expect(find.text(l.settingsTmdbNoCredentials), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'candidate-token');
    await tester.tap(find.text(l.settingsTmdbTestButton));
    await tester.pumpAndSettle();

    expect(service.receivedToken, 'candidate-token');
    expect(find.text(l.settingsTmdbTestInvalid), findsOneWidget);
    expect(TmdbCredentials.isUserProvided, isFalse);
    expect(find.byTooltip('Hide credential'), findsNothing);
    expect(find.byTooltip(l.settingsTmdbShowToken), findsOneWidget);

    await tester.tap(find.byTooltip(l.settingsTmdbShowToken));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).first).obscureText,
        isFalse);
    expect(find.byTooltip(l.settingsTmdbHideToken), findsOneWidget);
  });
}
