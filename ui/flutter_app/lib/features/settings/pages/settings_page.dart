import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../player/player_settings_page.dart';
import '../../auth/presentation/pages/pricing_page.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../../content_sources/models/content_source.dart';
import '../../content_sources/services/content_source_store.dart';
import '../../quark/pages/quark_settings_tab.dart';
import '../../quark/services/quark_auth_service.dart';
import '../widgets/content_source_manager_tab.dart';
import '../widgets/tmdb_credential_settings.dart';

/// Settings page — General preferences plus the five content-source tabs.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    this.embedded = false,
    this.initialTabIndex = 0,
  });

  final bool embedded;
  final int initialTabIndex;

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final themeMode = context.watch<ThemeProvider>().themeMode;
    final isCyberpunk = themeMode == AppThemeMode.cyberpunk;
    final isSweetieSettings = themeMode == AppThemeMode.sweetiePro;
    final isSpecialSettings = isCyberpunk || isSweetieSettings;
    final specialColor =
        isSweetieSettings ? AppTheme.sweetieHotPink : AppTheme.cyberNeon;
    final sourceStore = ContentSourceStore.instance;

    Widget buildGeneralTab(BuildContext tabContext) {
      final horizontalPadding = DesignSystem.isMobile(context)
          ? DesignSystem.space4
          : DesignSystem.space6;

      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          DesignSystem.space4,
          horizontalPadding,
          DesignSystem.space8,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: DesignSystem.isDesktop(context) ? 640 : 520,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // --- Appearance ---
                _SectionPanel(
                  isSpecial: isSpecialSettings,
                  specialColor: specialColor,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionHeader(
                        icon: Icons.palette_outlined,
                        title: l.settingsTheme,
                        subtitle: l.settingsThemeSubtitle,
                        isSpecial: isSpecialSettings,
                        specialColor: specialColor,
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      const _ThemeSelector(),
                    ],
                  ),
                ),
                const SizedBox(height: DesignSystem.space4),

                // --- Language ---
                _SectionPanel(
                  isSpecial: isSpecialSettings,
                  specialColor: specialColor,
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          DesignSystem.space4,
                          DesignSystem.space4,
                          DesignSystem.space4,
                          DesignSystem.space2,
                        ),
                        child: _SectionHeader(
                          icon: Icons.language_rounded,
                          title: l.settingsLanguage,
                          subtitle: l.settingsLanguageSubtitle,
                          isSpecial: isSpecialSettings,
                          specialColor: specialColor,
                        ),
                      ),
                      _SectionDivider(
                        isSpecial: isSpecialSettings,
                        specialColor: specialColor,
                      ),
                      _LanguageSelector(
                        isSpecial: isSpecialSettings,
                        specialColor: specialColor,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DesignSystem.space4),

                // --- Playback & audio entry ---
                _SectionPanel(
                  isSpecial: isSpecialSettings,
                  specialColor: specialColor,
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          DesignSystem.space4,
                          DesignSystem.space4,
                          DesignSystem.space4,
                          DesignSystem.space2,
                        ),
                        child: _SectionHeader(
                          icon: Icons.tune_rounded,
                          title: l.settingsPlaybackAudio,
                          isSpecial: isSpecialSettings,
                          specialColor: specialColor,
                        ),
                      ),
                      _SectionDivider(
                        isSpecial: isSpecialSettings,
                        specialColor: specialColor,
                      ),
                      _SettingsRow(
                        leadingIcon: Icons.graphic_eq_rounded,
                        leadingColor: isSpecialSettings
                            ? specialColor
                            : colorScheme.primary,
                        title: l.settingsPlaybackAudioTitle,
                        subtitle: l.settingsPlaybackAudioSubtitle,
                        isSpecial: isSpecialSettings,
                        specialColor: specialColor,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PlayerSettingsPage(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: DesignSystem.space4),

                // --- Content sources ---
                _SectionPanel(
                  isSpecial: isSpecialSettings,
                  specialColor: specialColor,
                  padding: EdgeInsets.zero,
                  child: ListenableBuilder(
                    listenable: sourceStore,
                    builder: (context, _) {
                      final entries = [
                        (ContentSourceType.json, 1),
                        (ContentSourceType.js, 2),
                        (ContentSourceType.vod, 3),
                        (ContentSourceType.m3u, 4),
                      ];
                      final quark = QuarkAuthService.instance;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              DesignSystem.space4,
                              DesignSystem.space4,
                              DesignSystem.space4,
                              DesignSystem.space2,
                            ),
                            child: _SectionHeader(
                              icon: Icons.hub_outlined,
                              title: l.settingsContentSources,
                              isSpecial: isSpecialSettings,
                              specialColor: specialColor,
                            ),
                          ),
                          for (final entry in entries) ...[
                            _SectionDivider(
                                isSpecial: isSpecialSettings,
                                specialColor: specialColor),
                            _SettingsRow(
                              leadingIcon: entry.$1.icon,
                              leadingColor: isSpecialSettings
                                  ? specialColor
                                  : colorScheme.primary,
                              title: l.settingsManageSource(
                                  _sourceLabel(l, entry.$1)),
                              subtitle: l.settingsSourcesAdded(
                                  sourceStore.sourcesOfType(entry.$1).length),
                              isSpecial: isSpecialSettings,
                              specialColor: specialColor,
                              onTap: () => DefaultTabController.of(tabContext)
                                  .animateTo(entry.$2),
                            ),
                          ],
                          _SectionDivider(
                              isSpecial: isSpecialSettings,
                              specialColor: specialColor),
                          ListenableBuilder(
                            listenable: quark,
                            builder: (context, _) {
                              final signedIn = quark.isLoggedIn;
                              final nickname =
                                  (quark.account?.nickname.trim().isNotEmpty ??
                                          false)
                                      ? quark.account!.nickname.trim()
                                      : l.settingsTabQuark;
                              return _SettingsRow(
                                leadingIcon: Icons.cloud_done_outlined,
                                leadingColor: isSpecialSettings
                                    ? specialColor
                                    : colorScheme.primary,
                                title: l.settingsTabQuark,
                                subtitle: signedIn
                                    ? l.settingsQuarkSignedIn(nickname)
                                    : l.settingsQuarkSignedOut,
                                isSpecial: isSpecialSettings,
                                specialColor: specialColor,
                                onTap: () => DefaultTabController.of(tabContext)
                                    .animateTo(5),
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: DesignSystem.space4),

                // --- TMDB credentials ---
                _SectionPanel(
                  isSpecial: isSpecialSettings,
                  specialColor: specialColor,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SectionHeader(
                        icon: Icons.movie_filter_outlined,
                        title: l.settingsTmdbTitle,
                        isSpecial: isSpecialSettings,
                        specialColor: specialColor,
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      TmdbCredentialSettings(
                        userId: context.watch<AuthProvider>().user?.id,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final safeInitialTab = initialTabIndex.clamp(0, 5);
    final tabBar = Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        labelColor: isSpecialSettings ? specialColor : colorScheme.primary,
        unselectedLabelColor: colorScheme.onSurfaceVariant,
        labelStyle: theme.textTheme.titleMedium,
        unselectedLabelStyle:
            theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: (isSpecialSettings ? specialColor : colorScheme.primary)
              .withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorPadding:
            const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        dividerColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        tabs: [
          Tab(text: l.settingsGeneral),
          Tab(text: l.settingsTabJson),
          Tab(text: l.settingsTabJs),
          Tab(text: l.settingsTabVod),
          Tab(text: l.settingsTabM3u),
          Tab(text: l.settingsTabQuark),
        ],
      ),
    );

    final content = DefaultTabController(
      length: 6,
      initialIndex: safeInitialTab,
      child: Builder(
        builder: (tabContext) => Column(
          children: [
            tabBar,
            Expanded(
              child: ListenableBuilder(
                listenable: sourceStore,
                builder: (context, _) => TabBarView(
                  children: [
                    buildGeneralTab(tabContext),
                    ContentSourceManagerTab(
                      type: ContentSourceType.json,
                      store: sourceStore,
                    ),
                    ContentSourceManagerTab(
                      type: ContentSourceType.js,
                      store: sourceStore,
                    ),
                    ContentSourceManagerTab(
                      type: ContentSourceType.vod,
                      store: sourceStore,
                    ),
                    ContentSourceManagerTab(
                      type: ContentSourceType.m3u,
                      store: sourceStore,
                    ),
                    const QuarkSettingsTab(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (embedded) {
      return ColoredBox(
        color: colorScheme.surface,
        child: content,
      );
    }

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: const BackButton(),
        title: Text(l.settingsTitle, style: theme.textTheme.titleLarge),
      ),
      body: content,
    );
  }
}

/// Localized label for a content-source type, matching the tab titles.
String _sourceLabel(S l, ContentSourceType type) {
  switch (type) {
    case ContentSourceType.json:
      return l.settingsTabJson;
    case ContentSourceType.js:
      return l.settingsTabJs;
    case ContentSourceType.vod:
      return l.settingsTabVod;
    case ContentSourceType.m3u:
      return l.settingsTabM3u;
  }
}

// ─── Section panel ───

class _SectionPanel extends StatelessWidget {
  const _SectionPanel({
    required this.child,
    required this.isSpecial,
    required this.specialColor,
    this.padding = const EdgeInsets.all(DesignSystem.space4),
  });

  final Widget child;
  final bool isSpecial;
  final Color specialColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color:
          theme.cardTheme.color ?? theme.colorScheme.surfaceContainerHighest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isSpecial
              ? specialColor.withValues(alpha: 0.2)
              : theme.colorScheme.onSurface.withValues(alpha: 0.08),
          width: 0.5,
        ),
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

// ─── Section header ───

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.isSpecial,
    required this.specialColor,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool isSpecial;
  final Color specialColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accentColor = isSpecial ? specialColor : theme.colorScheme.primary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: accentColor, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleLarge),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Settings row ───

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.leadingIcon,
    required this.leadingColor,
    required this.title,
    required this.subtitle,
    required this.isSpecial,
    required this.specialColor,
    required this.onTap,
  });

  final IconData leadingIcon;
  final Color leadingColor;
  final String title;
  final String subtitle;
  final bool isSpecial;
  final Color specialColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
            minHeight: DesignSystem.touchTargetComfortable),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space4,
            vertical: DesignSystem.space3,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(leadingIcon, color: leadingColor, size: 22),
              const SizedBox(width: DesignSystem.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: DesignSystem.textBase,
                        fontWeight: DesignSystem.weightMedium,
                        color: scheme.onSurface,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: DesignSystem.textXs,
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DesignSystem.space2),
              Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurface.withValues(alpha: 0.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionDivider extends StatelessWidget {
  const _SectionDivider({
    required this.isSpecial,
    required this.specialColor,
  });

  final bool isSpecial;
  final Color specialColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Divider(
      height: 0.5,
      thickness: 0.5,
      indent: DesignSystem.space4,
      endIndent: DesignSystem.space4,
      color: isSpecial
          ? specialColor.withValues(alpha: 0.12)
          : scheme.onSurface.withValues(alpha: 0.08),
    );
  }
}

// ─── Theme selector ───

class _ThemeSelector extends StatelessWidget {
  const _ThemeSelector();

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final themeProvider = context.watch<ThemeProvider>();
    final authProvider = context.watch<AuthProvider>();
    final hasProAccess = authProvider.user?.isPro ?? false;
    final current = themeProvider.themeMode;

    final options = [
      _ThemeOption(
        mode: AppThemeMode.light,
        label: l.settingsThemeLight,
        icon: Icons.light_mode_rounded,
        colors: const [DesignSystem.neutral50, DesignSystem.brandPrimary],
      ),
      _ThemeOption(
        mode: AppThemeMode.dark,
        label: l.settingsThemeDark,
        icon: Icons.dark_mode_rounded,
        colors: const [Color(0xFF101012), Color(0xFFFF4766)],
      ),
      _ThemeOption(
        mode: AppThemeMode.cyberpunk,
        label: l.settingsThemeCyberpunkPro,
        icon: Icons.auto_awesome,
        colors: const [Color(0xFF0A0A12), Color(0xFF00F0FF)],
        isSpecial: true,
        specialColor: AppTheme.cyberNeon,
      ),
      _ThemeOption(
        mode: AppThemeMode.sweetiePro,
        label: l.settingsThemeSweetiePro,
        icon: Icons.favorite_rounded,
        colors: [
          AppTheme.sweetieBg,
          AppTheme.sweetiePeachGlow,
          AppTheme.sweetieHotPink,
        ],
        isSpecial: true,
        specialColor: AppTheme.sweetieHotPink,
      ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      const gap = 10.0;
      final columns = constraints.maxWidth >= 550 ? 4 : 2;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: options.map((opt) {
          return SizedBox(
            width: width,
            child: _ThemeOptionCard(
              option: opt,
              isSelected: current == opt.mode,
              hasProAccess: hasProAccess,
              onTap: () async {
                if (opt.isSpecial && !hasProAccess) {
                  final shouldUpgrade = await _showProThemeDialog(context, opt);
                  if (shouldUpgrade == true && context.mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const PricingPage()),
                    );
                  }
                  return;
                }

                await themeProvider.setThemeMode(opt.mode);
              },
            ),
          );
        }).toList(),
      );
    });
  }
}

Future<bool?> _showProThemeDialog(BuildContext context, _ThemeOption option) {
  final theme = Theme.of(context);
  final l = S.of(context);

  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
      title: Row(
        children: [
          Icon(Icons.lock_rounded, color: option.specialColor, size: 20),
          const SizedBox(width: DesignSystem.space2),
          Expanded(
            child: Text(
              option.label,
              style: TextStyle(
                fontSize: DesignSystem.textLg,
                fontWeight: DesignSystem.weightSemibold,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      content: Text(
        l.settingsProThemeLockedMessage(option.label),
        style: TextStyle(
          fontSize: DesignSystem.textSm,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
          height: 1.45,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
          ),
          child: Text(l.settingsViewPlans),
        ),
      ],
    ),
  );
}

class _ThemeOption {
  final AppThemeMode mode;
  final String label;
  final IconData icon;
  final List<Color> colors;
  final bool isSpecial;
  final Color specialColor;

  const _ThemeOption({
    required this.mode,
    required this.label,
    required this.icon,
    required this.colors,
    this.isSpecial = false,
    this.specialColor = AppTheme.cyberNeon,
  });
}

class _ThemeOptionCard extends StatelessWidget {
  const _ThemeOptionCard({
    required this.option,
    required this.isSelected,
    required this.hasProAccess,
    required this.onTap,
  });

  final _ThemeOption option;
  final bool isSelected;
  final bool hasProAccess;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locked = option.isSpecial && !hasProAccess;
    final preview = option.colors.first;
    final accent = option.colors.last;
    final radius = BorderRadius.circular(12);
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: DesignSystem.motion(context),
                  height: 66,
                  decoration: BoxDecoration(
                    color: preview,
                    borderRadius: radius,
                    border: Border.all(
                      color: isSelected
                          ? scheme.primary
                          : scheme.onSurface.withValues(alpha: 0.16),
                      width: isSelected ? 2 : 0.5,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Center(child: Icon(option.icon, size: 26, color: accent)),
                      if (locked || isSelected)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Icon(
                              locked
                                  ? CupertinoIcons.lock_fill
                                  : CupertinoIcons.check_mark_circled_solid,
                              size: 15,
                              color: preview.computeLuminance() > 0.5
                                  ? DesignSystem.neutral700
                                  : Colors.white),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  option.label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: isSelected ? scheme.primary : scheme.onSurface,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguageSelector extends StatelessWidget {
  const _LanguageSelector({
    required this.isSpecial,
    required this.specialColor,
  });

  final bool isSpecial;
  final Color specialColor;

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final theme = Theme.of(context);
    final provider = context.watch<LocaleProvider>();
    final current = provider.locale?.languageCode ??
        Localizations.localeOf(context).languageCode;
    return Column(
      children: [
        for (final (code, label) in [
          ('en', l.settingsLanguageEn),
          ('zh', l.settingsLanguageZh)
        ]) ...[
          if (code != 'en')
            _SectionDivider(
              isSpecial: isSpecial,
              specialColor: specialColor,
            ),
          ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: DesignSystem.space4),
            minTileHeight: DesignSystem.touchTargetComfortable,
            title: Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: code == current
                    ? DesignSystem.weightSemibold
                    : DesignSystem.weightRegular,
              ),
            ),
            selected: code == current,
            trailing: code == current
                ? Icon(CupertinoIcons.check_mark,
                    size: 20, color: theme.colorScheme.primary)
                : null,
            onTap: () => provider.setLocale(Locale(code)),
          ),
        ],
      ],
    );
  }
}
