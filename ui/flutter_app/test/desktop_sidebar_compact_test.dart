import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/core/widgets/bova_brand_mark.dart';
import 'package:bova_player_flutter/core/widgets/desktop_sidebar.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profileName = 'Robert';
const _profileSubtitle = '正在浏览媒体库';
const _destinationLabels = ['首页', '播放器', '媒体库', '账号'];
const _destinationIcons = [
  Icons.home_outlined,
  Icons.play_circle_outline,
  Icons.video_library_outlined,
  Icons.person_outline,
];
const _activeDestinationIcons = [
  Icons.home_rounded,
  Icons.play_circle,
  Icons.video_library,
  Icons.person,
];

DesktopSidebar _sidebar({
  bool isExpanded = true,
  bool isSettingsSelected = false,
  bool includeFooter = true,
  VoidCallback? onToggle,
  VoidCallback? onAccountTap,
  VoidCallback? onSettingsTap,
  VoidCallback? onLogoutTap,
  ValueChanged<String>? onDestinationTap,
}) =>
    DesktopSidebar(
      isExpanded: isExpanded,
      isSettingsSelected: isSettingsSelected,
      profileName: _profileName,
      profileSubtitle: _profileSubtitle,
      // Match the main shell's pre-existing large avatar input. The sidebar
      // must scale it to a small footer row instead of retaining its card.
      avatar: const CircleAvatar(radius: 26, child: Text('R')),
      destinations: [
        for (var index = 0; index < _destinationLabels.length; index++)
          DesktopSidebarDestination(
            label: _destinationLabels[index],
            icon: _destinationIcons[index],
            activeIcon: _activeDestinationIcons[index],
            isSelected: index == 0,
            onTap: () => onDestinationTap?.call(_destinationLabels[index]),
          ),
      ],
      onToggle: onToggle ?? () {},
      onAccountTap: includeFooter ? (onAccountTap ?? () {}) : null,
      onSettingsTap: includeFooter ? (onSettingsTap ?? () {}) : null,
      onLogoutTap: includeFooter ? (onLogoutTap ?? () {}) : null,
    );

Widget _app(
  Widget sidebar, {
  double height = 560,
  ThemeData? theme,
}) =>
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        locale: const Locale('zh'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(height: height, child: sidebar),
          ),
        ),
      ),
    );

S _localizations(WidgetTester tester) =>
    S.of(tester.element(find.byType(DesktopSidebar)));

String _accountTooltip(S l) =>
    '${l.navAccount} · $_profileName · $_profileSubtitle';

Finder _menuRows() => find.descendant(
      of: find.byType(DesktopSidebar),
      matching: find.byWidgetPredicate((widget) =>
          widget is InkWell && widget.borderRadius == BorderRadius.circular(8)),
    );

Material _rowMaterial(WidgetTester tester, String tooltip) =>
    tester.widget<Material>(find.descendant(
      of: find.byTooltip(tooltip),
      matching: find.byType(Material),
    ));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('展开为紧凑行式菜单，品牌和折叠按钮在同一顶部行', (tester) async {
    await tester.pumpWidget(_app(_sidebar()));
    await tester.pumpAndSettle();
    final l = _localizations(tester);

    expect(tester.getSize(find.byType(DesktopSidebar)).width, 180);
    expect(find.byType(BovaBrandMark), findsOneWidget);
    expect(find.text('BovaPlayer'), findsOneWidget);
    expect(
      tester.getCenter(find.byType(BovaBrandMark)).dy,
      tester.getCenter(find.byTooltip(l.sidebarCollapse)).dy,
    );
    expect(tester.getSize(find.byTooltip(l.sidebarCollapse)).height,
        lessThanOrEqualTo(36));

    // Destinations, account, settings and logout all use the same geometry.
    for (final message in [
      ..._destinationLabels,
      _accountTooltip(l),
      l.settingsTitle,
      l.sidebarSignOut,
    ]) {
      final row = find.descendant(
        of: find.byTooltip(message),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(row).height, 38);
      final material = _rowMaterial(tester, message);
      expect(material.elevation, 0);
      expect(material.borderRadius, BorderRadius.circular(8));
    }
    for (final label in [
      ..._destinationLabels,
      _profileName,
      l.settingsTitle,
      l.sidebarSignOut,
    ]) {
      final text = tester.widget<Text>(find.text(label));
      expect(text.style?.fontSize, 14);
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
    }
    expect(tester.getSize(find.byIcon(Icons.home_rounded)), const Size(19, 19));
    expect(tester.getSize(find.byIcon(Icons.settings_outlined)),
        const Size(19, 19));
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有大问候卡、状态红点、旧胶囊或投影', (tester) async {
    await tester.pumpWidget(_app(_sidebar()));
    await tester.pumpAndSettle();
    final l = _localizations(tester);
    final sidebar = find.byType(DesktopSidebar);

    expect(find.text(l.profileGreeting(_profileName)), findsNothing);
    expect(find.text(_profileSubtitle), findsNothing);
    expect(find.descendant(of: sidebar, matching: find.byType(Card)),
        findsNothing);
    expect(find.descendant(of: sidebar, matching: find.byType(Positioned)),
        findsNothing);
    expect(
      find.descendant(
        of: sidebar,
        matching: find.byWidgetPredicate(
            (widget) => widget is SizedBox && widget.height == 54),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: sidebar,
        matching: find.byWidgetPredicate((widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            ((widget.decoration as BoxDecoration).boxShadow?.isNotEmpty ??
                false)),
      ),
      findsNothing,
    );
    final avatarClip = find.descendant(
      of: find.byTooltip(_accountTooltip(l)),
      matching: find.byType(ClipOval),
    );
    expect(tester.getSize(avatarClip), const Size(24, 24));
    expect(tester.takeException(), isNull);
  });

  for (final expanded in [true, false]) {
    testWidgets('${expanded ? '展开' : '折叠'}保留全部目的地和账号/设置/退出/折叠回调',
        (tester) async {
      var accountTaps = 0;
      var settingsTaps = 0;
      var logoutTaps = 0;
      var toggleTaps = 0;
      final destinationTaps = <String>[];
      await tester.pumpWidget(_app(_sidebar(
        isExpanded: expanded,
        onDestinationTap: destinationTaps.add,
        onAccountTap: () => accountTaps++,
        onSettingsTap: () => settingsTaps++,
        onLogoutTap: () => logoutTaps++,
        onToggle: () => toggleTaps++,
      )));
      await tester.pumpAndSettle();
      final l = _localizations(tester);

      for (final label in _destinationLabels) {
        await tester.tap(find.byTooltip(label));
      }
      await tester.tap(find.byTooltip(_accountTooltip(l)));
      await tester.tap(find.byTooltip(l.settingsTitle));
      await tester.tap(find.byTooltip(l.sidebarSignOut));
      await tester
          .tap(find.byTooltip(expanded ? l.sidebarCollapse : l.sidebarExpand));
      await tester.pumpAndSettle();

      expect(destinationTaps, _destinationLabels);
      expect(accountTaps, 1);
      expect(settingsTaps, 1);
      expect(logoutTaps, 1);
      expect(toggleTaps, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('折叠宽度64，所有图标入口有本地化Tooltip', (tester) async {
    await tester.pumpWidget(_app(_sidebar(isExpanded: false)));
    await tester.pumpAndSettle();
    final l = _localizations(tester);

    expect(tester.getSize(find.byType(DesktopSidebar)).width, 64);
    expect(find.byType(BovaBrandMark), findsOneWidget);
    expect(find.text('BovaPlayer'), findsNothing);
    for (final message in [
      ..._destinationLabels,
      _accountTooltip(l),
      l.settingsTitle,
      l.sidebarSignOut,
      l.sidebarExpand,
    ]) {
      expect(find.byTooltip(message), findsOneWidget);
      expect(find.text(message), findsNothing);
    }
    expect(find.text(_profileName), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换展开和折叠时包含动画中间帧也不会溢出', (tester) async {
    var expanded = true;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (context, setState) => _sidebar(
        isExpanded: expanded,
        onToggle: () => setState(() => expanded = !expanded),
      ),
    )));
    await tester.pumpAndSettle();
    final l = _localizations(tester);

    for (var iteration = 0; iteration < 4; iteration++) {
      await tester
          .tap(find.byTooltip(expanded ? l.sidebarCollapse : l.sidebarExpand));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(DesktopSidebar)).width,
          expanded ? 180 : 64);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('isSettingsSelected默认false，设置选中时不重复高亮目的地', (tester) async {
    final originalApi = DesktopSidebar(
      isExpanded: true,
      profileName: _profileName,
      profileSubtitle: _profileSubtitle,
      avatar: const CircleAvatar(child: Text('R')),
      destinations: const [],
      onToggle: () {},
    );
    expect(originalApi.isSettingsSelected, isFalse);

    await tester.pumpWidget(_app(_sidebar(isSettingsSelected: true)));
    await tester.pumpAndSettle();
    final l = _localizations(tester);
    final scheme =
        Theme.of(tester.element(find.byType(DesktopSidebar))).colorScheme;
    expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(_rowMaterial(tester, l.settingsTitle).color,
        scheme.primary.withValues(alpha: 0.12));
    expect(_rowMaterial(tester, '首页').color, Colors.transparent);
    final selectedRows = tester
        .widgetList<Semantics>(find.descendant(
          of: find.byType(DesktopSidebar),
          matching: find.byType(Semantics),
        ))
        .where((widget) => widget.properties.selected == true);
    expect(selectedRows, hasLength(1));
    expect(selectedRows.single.properties.label, l.settingsTitle);
    expect(tester.takeException(), isNull);
  });

  for (final expanded in [true, false]) {
    testWidgets('${expanded ? '展开' : '折叠'}短窗口所有入口均可滚动访问，不丢失回调', (tester) async {
      final taps = <String>[];
      await tester.pumpWidget(_app(
        _sidebar(
          isExpanded: expanded,
          onDestinationTap: taps.add,
          onAccountTap: () => taps.add('account'),
          onSettingsTap: () => taps.add('settings'),
          onLogoutTap: () => taps.add('logout'),
          onToggle: () => taps.add('toggle'),
        ),
        height: 120,
      ));
      await tester.pumpAndSettle();
      final l = _localizations(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(DesktopSidebar),
          matching: find.byType(Scrollable),
        ),
        findsOneWidget,
      );

      for (final message in [
        ..._destinationLabels,
        _accountTooltip(l),
        l.settingsTitle,
        l.sidebarSignOut,
        expanded ? l.sidebarCollapse : l.sidebarExpand,
      ]) {
        await tester.ensureVisible(find.byTooltip(message));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(message));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(taps, [
        ..._destinationLabels,
        'account',
        'settings',
        'logout',
        'toggle',
      ]);
    });
  }

  for (final mode in AppThemeMode.values) {
    testWidgets('$mode使用colorScheme背景、选中色和文本色', (tester) async {
      SharedPreferences.setMockInitialValues({'app_theme_mode': mode.name});
      final theme = AppTheme.themeFor(mode);
      await tester.pumpWidget(_app(_sidebar(), theme: theme));
      await tester.pumpAndSettle();
      final scheme = theme.colorScheme;
      // The first container is the rail; IconButton has its own internal
      // AnimatedContainer and must not be included in this background check.
      final container = tester.widget<AnimatedContainer>(find
          .descendant(
            of: find.byType(DesktopSidebar),
            matching: find.byType(AnimatedContainer),
          )
          .first);
      expect((container.decoration as BoxDecoration).color, scheme.surface);
      if (theme.brightness == Brightness.dark) {
        expect(
            (container.decoration as BoxDecoration).color, isNot(Colors.white));
      }
      expect(_rowMaterial(tester, '首页').color,
          scheme.primary.withValues(alpha: 0.12));
      expect(tester.widget<Text>(find.text('首页')).style?.color, scheme.primary);
      expect(tester.widget<Text>(find.text('播放器')).style?.color,
          scheme.onSurfaceVariant);
      expect(tester.widget<Text>(find.text('BovaPlayer')).style?.color,
          scheme.onSurface);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('可选回调为空不显示无效入口，但保留所有目的地', (tester) async {
    await tester.pumpWidget(_app(_sidebar(includeFooter: false)));
    await tester.pumpAndSettle();
    final l = _localizations(tester);
    expect(find.byTooltip(l.settingsTitle), findsNothing);
    expect(find.byTooltip(l.sidebarSignOut), findsNothing);
    expect(find.text(_profileName), findsNothing);
    for (final label in _destinationLabels) {
      expect(find.byTooltip(label), findsOneWidget);
    }
    // Only the destinations remain; no dead footer placeholders.
    expect(_menuRows(), findsNWidgets(_destinationLabels.length));
    expect(tester.takeException(), isNull);
  });
}
