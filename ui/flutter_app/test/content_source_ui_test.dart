import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/features/auth/domain/entities/user.dart';
import 'package:bova_player_flutter/features/auth/presentation/widgets/account/account_theme.dart';
import 'package:bova_player_flutter/features/content_sources/models/content_item.dart';
import 'package:bova_player_flutter/features/content_sources/models/content_source.dart';
import 'package:bova_player_flutter/features/content_sources/pages/content_source_detail_page.dart';
import 'package:bova_player_flutter/features/content_sources/pages/content_source_home_view.dart';
import 'package:bova_player_flutter/features/content_sources/services/content_source_client.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:bova_player_flutter/player/player_config.dart';
import 'package:bova_player_flutter/player/player_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeContentSourceClient extends ContentSourceClient {
  _FakeContentSourceClient({required this.browseHandler});

  final Future<ContentBrowseResult> Function({
    ContentCategory? category,
    int page,
    String? keyword,
  }) browseHandler;

  @override
  Future<ContentBrowseResult> browse(
    ContentSource source, {
    ContentCategory? category,
    int page = 1,
    String? keyword,
  }) {
    return browseHandler(category: category, page: page, keyword: keyword);
  }
}

ContentSource _sampleSource() => const ContentSource(
      id: 'wogg-test',
      name: '玩偶4K',
      type: ContentSourceType.js,
      url: 'https://example.invalid/wogg.js',
      enabled: true,
    );

Widget _wrapApp(
  Widget home, {
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return ChangeNotifierProvider<ThemeProvider>(
    create: (_) => ThemeProvider(),
    child: MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'ContentSourceHomeView handles categories, search, dark mode and large text without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? lastCategory;
    String? lastKeyword;
    final fakeClient = _FakeContentSourceClient(
      browseHandler: ({category, page = 1, keyword}) async {
        final q = keyword ?? '';
        lastCategory = category?.id;
        lastKeyword = q;
        return ContentBrowseResult(
          categories: const [
            ContentCategory(id: 'movie', name: '电影'),
            ContentCategory(id: 'tv', name: '剧集'),
          ],
          items: [
            ContentItem(
              id: 'item-1',
              sourceId: 'wogg-test',
              sourceName: '玩偶4K',
              sourceType: ContentSourceType.js,
              title: q.isEmpty ? '银翼杀手2099' : '匹配：$q',
              year: '2026',
              categoryName: category?.name ?? '剧集',
              remarks: '4K HDR',
              score: '8.9',
            ),
            const ContentItem(
              id: 'item-2',
              sourceId: 'wogg-test',
              sourceName: '玩偶4K',
              sourceType: ContentSourceType.js,
              title: '独家黑幕 第二季',
              year: '2026',
              categoryName: '美剧',
              remarks: '更新至08集',
            ),
          ],
          page: page,
          hasMore: true,
        );
      },
    );

    await tester.pumpWidget(
      _wrapApp(
        Scaffold(
          body: ContentSourceHomeView(
            source: _sampleSource(),
            client: fakeClient,
            onOpenSourceSettings: () {},
          ),
        ),
        theme: AppTheme.darkTheme,
        textScale: 1.4,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('全部推荐'), findsOneWidget);
    expect(find.text('银翼杀手2099'), findsOneWidget);
    expect(find.text('加载更多'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('剧集'));
    await tester.pumpAndSettle();
    expect(lastCategory, 'tv');

    await tester.enterText(find.byType(TextField), '黑幕');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(lastKeyword, '黑幕');
    expect(find.text('匹配：黑幕'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'ContentSourceDetailPage switches lines, sorts episodes, filters >16 episodes and expands synopsis',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final longOverview = '在《银翼杀手2049》事件发生五十年后，洛杉矶已焕然一新。' * 5;
    final episodes = List.generate(
      20,
      (i) => ContentEpisode(
        title:
            'Blade.Runner.2099.S01E${(i + 1).toString().padLeft(2, '0')}.2160p.WEB-DL.mkv',
        url: 'https://pan.example/file-${i + 1}',
      ),
    );

    final item = ContentItem(
      id: 'br2099',
      sourceId: 'wogg-test',
      sourceName: '玩偶4K',
      sourceType: ContentSourceType.js,
      title: '银翼杀手2099',
      year: '2026',
      area: '美国',
      score: '9.1',
      remarks: '全20集',
      director: '导演甲',
      actor: '演员A / 演员B',
      overview: longOverview,
      playLines: [
        ContentPlayLine(id: 'uc', name: 'UC网盘 4K', episodes: episodes),
        const ContentPlayLine(
          id: 'quark',
          name: '夸克网盘',
          episodes: [
            ContentEpisode(title: '第01集', url: 'https://pan.quark.cn/s/abc'),
            ContentEpisode(title: '第02集', url: 'https://pan.quark.cn/s/def'),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      _wrapApp(
        ContentSourceDetailPage(
          source: _sampleSource(),
          item: item,
          client: _FakeContentSourceClient(
            browseHandler: ({category, page = 1, keyword}) async =>
                const ContentBrowseResult(
              categories: [],
              items: [],
              page: 1,
              hasMore: false,
            ),
          ),
        ),
        theme: AppTheme.darkTheme,
        textScale: 1.25,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('UC网盘 4K'), findsOneWidget);
    expect(find.text('展开全部'), findsOneWidget);
    expect(find.text('正序'), findsOneWidget);
    expect(find.text('4K'), findsWidgets);

    // Expand synopsis
    await tester.tap(find.text('展开全部'));
    await tester.pumpAndSettle();
    expect(find.text('收起简介'), findsOneWidget);

    // Toggle sort order
    await tester.tap(find.text('正序'));
    await tester.pumpAndSettle();
    expect(find.text('倒序'), findsOneWidget);

    // Filter episodes (> 16 shows filter bar)
    await tester.enterText(find.byType(TextField), 'S01E19');
    await tester.pumpAndSettle();
    expect(
      find.text('Blade.Runner.2099.S01E19.2160p.WEB-DL.mkv'),
      findsOneWidget,
    );
    expect(
      find.text('Blade.Runner.2099.S01E01.2160p.WEB-DL.mkv'),
      findsNothing,
    );

    // Switch play line to compact labels
    await tester.tap(find.text('夸克网盘'));
    await tester.pumpAndSettle();
    expect(find.text('第01集'), findsOneWidget);
    expect(find.text('第02集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'PlayerSettingsPage toggles EQ pill presets and custom 10-band controls cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapApp(
        const PlayerSettingsPage(),
        theme: AppTheme.darkTheme,
        textScale: 1.25,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('视频解码'), findsOneWidget);
    expect(find.text('音频增强'), findsOneWidget);
    expect(find.text('声道输出'), findsOneWidget);

    // Enable EQ
    await tester.tap(find.text('均衡器 (EQ)'));
    await tester.pumpAndSettle();
    expect(find.text('EQ 预设'), findsOneWidget);

    // Dismiss floating snackbar and scroll custom EQ pill into view
    ScaffoldMessenger.of(tester.element(find.byType(PlayerSettingsPage)))
        .clearSnackBars();
    await tester.pumpAndSettle();

    final customLabel = PlayerConfig.eqPresets
        .firstWhere((e) => e['id'] == 'custom')['name']!;
    await tester.ensureVisible(find.text(customLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(customLabel));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('自定义 10 段均衡器'));
    await tester.pumpAndSettle();
    expect(find.text('自定义 10 段均衡器'), findsOneWidget);
    expect(find.text('重置平坦'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AccountColors and AccountPalette adapt properly to dark theme',
      (tester) async {
    late AccountColors darkColors;
    late AccountPalette freePalette;
    late AccountPalette proPalette;
    late AccountPalette lifetimePalette;

    await tester.pumpWidget(
      _wrapApp(
        Builder(
          builder: (context) {
            darkColors = AccountColors.of(context);
            freePalette = AccountPalette.forType(AccountType.free, darkColors);
            proPalette = AccountPalette.forType(AccountType.pro, darkColors);
            lifetimePalette =
                AccountPalette.forType(AccountType.lifetime, darkColors);
            return const SizedBox.shrink();
          },
        ),
        theme: AppTheme.darkTheme,
      ),
    );

    expect(darkColors.canvas, AppTheme.darkTheme.colorScheme.surface);
    expect(
      darkColors.panel,
      AppTheme.darkTheme.colorScheme.surfaceContainerHighest,
    );
    // Dark mode account badge surfaces should stay translucent dark-friendly, not blinding opaque pastels
    expect(freePalette.surface.a, lessThan(0.5));
    expect(proPalette.surface.a, lessThan(0.5));
    expect(lifetimePalette.surface.a, lessThan(0.5));
  });
}
