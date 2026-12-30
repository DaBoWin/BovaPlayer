import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../models/network_file.dart';
import '../../discover/widgets/discover_empty_state.dart';
import '../media_library_ui.dart';
import '../models/media_source.dart';

class MediaLibraryBrowserView extends StatelessWidget {
  final MediaSource source;
  final List<NetworkFile> items;
  final String currentPath;
  final bool isLoading;
  final String? errorMessage;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onNavigateTo;
  final ValueChanged<NetworkFile> onItemTap;
  final bool showNavigationHeader;

  const MediaLibraryBrowserView({
    super.key,
    required this.source,
    required this.items,
    required this.currentPath,
    required this.isLoading,
    required this.errorMessage,
    required this.onRefresh,
    required this.onNavigateTo,
    required this.onItemTap,
    this.showNavigationHeader = true,
  });

  String? _parentPath(String path) {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    if (segments.length == 1) return '/';
    return '/${segments.sublist(0, segments.length - 1).join('/')}';
  }

  @override
  Widget build(BuildContext context) {
    final sortedItems = [...items]..sort((a, b) {
        if (a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final isMobile = DesignSystem.isMobile(context);
    final hPad = isMobile ? DesignSystem.space4 : 28.0;
    final parentPath = _parentPath(currentPath);

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, DesignSystem.space4, hPad, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showNavigationHeader) ...[
            _BrowserHero(
              source: source,
              itemCount: sortedItems.length,
              isLoading: isLoading,
              onRefresh: onRefresh,
              onNavigateUp:
                  parentPath != null ? () => onNavigateTo(parentPath) : null,
            ),
            const SizedBox(height: DesignSystem.space3),
            _BreadcrumbRow(
              currentPath: currentPath,
              onNavigateTo: onNavigateTo,
            ),
            const SizedBox(height: DesignSystem.space4),
          ],
          Expanded(
            child: AnimatedSwitcher(
              duration:
                  DesignSystem.motion(context, DesignSystem.durationNormal),
              switchInCurve: DesignSystem.easeOutQuart,
              switchOutCurve: DesignSystem.easeOutQuart,
              child: isLoading
                  ? const _BrowserLoadingState(key: ValueKey('browser-loading'))
                  : errorMessage != null
                      ? DiscoverEmptyState(
                          key: const ValueKey('browser-error'),
                          tone: DiscoverEmptyTone.error,
                          icon: CupertinoIcons.wifi_exclamationmark,
                          title: S.of(context).browserLoadFailed,
                          subtitle: errorMessage!,
                          actionLabel: S.of(context).browserReload,
                          actionIcon: CupertinoIcons.refresh,
                          onAction: () => onRefresh(),
                        )
                      : sortedItems.isEmpty
                          ? DiscoverEmptyState(
                              key: const ValueKey('browser-empty'),
                              tone: DiscoverEmptyTone.neutral,
                              icon: CupertinoIcons.folder_open,
                              title: S.of(context).browserDirEmpty,
                              subtitle: S.of(context).browserDirEmptyHint,
                              actionLabel: S.of(context).browserRefreshDir,
                              actionIcon: CupertinoIcons.refresh,
                              onAction: () => onRefresh(),
                            )
                          : RefreshIndicator(
                              key: ValueKey(currentPath),
                              color: Theme.of(context).colorScheme.primary,
                              onRefresh: onRefresh,
                              child: ListView.separated(
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                padding: EdgeInsets.only(
                                  bottom: isMobile ? 112 : 36,
                                ),
                                itemCount: sortedItems.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: DesignSystem.space2),
                                itemBuilder: (context, index) {
                                  final item = sortedItems[index];
                                  return _FileItemRow(
                                    item: item,
                                    onTap: () => onItemTap(item),
                                  );
                                },
                              ),
                            ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrowserHero extends StatelessWidget {
  final MediaSource source;
  final int itemCount;
  final bool isLoading;
  final Future<void> Function() onRefresh;
  final VoidCallback? onNavigateUp;

  const _BrowserHero({
    required this.source,
    required this.itemCount,
    required this.isLoading,
    required this.onRefresh,
    this.onNavigateUp,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.7),
          width: 0.5,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.folder_open,
              size: 17,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: DesignSystem.weightSemibold,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (!isLoading) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(
                  alpha: isDark ? 0.08 : 0.055,
                ),
                borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              ),
              child: Text(
                S.of(context).embyItemCount(itemCount),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: DesignSystem.weightMedium,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
          if (onNavigateUp != null) ...[
            const SizedBox(width: 6),
            _BrowserActionPill(
              icon: CupertinoIcons.arrow_up,
              tooltip: S.of(context).actionBack,
              onPressed: onNavigateUp,
            ),
          ],
          const SizedBox(width: 6),
          _BrowserActionPill(
            icon: CupertinoIcons.refresh,
            tooltip: S.of(context).browserRefreshDir,
            busy: isLoading,
            onPressed: isLoading ? null : () => onRefresh(),
          ),
        ],
      ),
    );
  }
}

class _BrowserActionPill extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;

  const _BrowserActionPill({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.busy = false,
  });

  @override
  State<_BrowserActionPill> createState() => _BrowserActionPillState();
}

class _BrowserActionPillState extends State<_BrowserActionPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);

    return Tooltip(
      message: widget.tooltip,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onPressed,
          onHover: (v) => setState(() => _hovered = v),
          onFocusChange: (v) => setState(() => _focused = v),
          borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: AnimatedContainer(
            duration: duration,
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _hovered
                  ? scheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.08)
                  : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.04),
              border: Border.all(
                color: _focused
                    ? scheme.primary
                    : scheme.outlineVariant.withValues(alpha: 0.4),
                width: _focused ? 2 : 0.5,
              ),
            ),
            alignment: Alignment.center,
            child: widget.busy
                ? CupertinoActivityIndicator(radius: 7, color: scheme.primary)
                : Icon(widget.icon, size: 15, color: scheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _BreadcrumbRow extends StatelessWidget {
  final String currentPath;
  final ValueChanged<String> onNavigateTo;

  const _BreadcrumbRow({
    required this.currentPath,
    required this.onNavigateTo,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final segments =
        currentPath.split('/').where((item) => item.isNotEmpty).toList();
    final children = <Widget>[
      _BreadcrumbChip(
        label: S.of(context).browserRootDir,
        icon: CupertinoIcons.house_fill,
        isActive: segments.isEmpty,
        onTap: currentPath == '/' ? null : () => onNavigateTo('/'),
      ),
    ];

    var accumulator = '';
    for (var index = 0; index < segments.length; index++) {
      accumulator += '/${segments[index]}';
      final targetPath = accumulator;
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Icon(
            CupertinoIcons.chevron_right,
            size: 12,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
          ),
        ),
      );
      children.add(
        _BreadcrumbChip(
          label: segments[index],
          isActive: index == segments.length - 1,
          onTap: index == segments.length - 1
              ? null
              : () => onNavigateTo(targetPath),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(children: children),
    );
  }
}

class _BreadcrumbChip extends StatefulWidget {
  final String label;
  final IconData? icon;
  final bool isActive;
  final VoidCallback? onTap;

  const _BreadcrumbChip({
    required this.label,
    required this.isActive,
    required this.onTap,
    this.icon,
  });

  @override
  State<_BreadcrumbChip> createState() => _BreadcrumbChipState();
}

class _BreadcrumbChipState extends State<_BreadcrumbChip> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);
    final interactive = widget.onTap != null;

    final bgColor = widget.isActive
        ? scheme.primary.withValues(alpha: isDark ? 0.20 : 0.12)
        : _hovered && interactive
            ? scheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.08)
            : theme.cardTheme.color ?? scheme.surfaceContainerHighest;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: interactive ? (v) => setState(() => _hovered = v) : null,
        onFocusChange: interactive ? (v) => setState(() => _focused = v) : null,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: _focused
                  ? scheme.primary
                  : widget.isActive
                      ? scheme.primary.withValues(alpha: isDark ? 0.45 : 0.35)
                      : scheme.outlineVariant.withValues(
                          alpha: isDark ? 0.55 : 0.7,
                        ),
              width: _focused ? 2 : (widget.isActive ? 1 : 0.5),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: 12,
                  color: widget.isActive
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: DesignSystem.textXs,
                  height: 1.25,
                  fontWeight: widget.isActive
                      ? DesignSystem.weightSemibold
                      : DesignSystem.weightMedium,
                  color: widget.isActive ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrowserLoadingState extends StatefulWidget {
  const _BrowserLoadingState({super.key});

  @override
  State<_BrowserLoadingState> createState() => _BrowserLoadingStateState();
}

class _BrowserLoadingStateState extends State<_BrowserLoadingState>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final cardColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: DesignSystem.space3),
          child: Row(
            children: [
              CupertinoActivityIndicator(radius: 8, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                S.of(context).browserLoadingDir,
                style: TextStyle(
                  fontSize: DesignSystem.textXs,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              final alpha = reducedMotion ? 0.08 : 0.055 + (_pulse.value * 0.06);
              final fill = scheme.onSurface.withValues(alpha: alpha);
              return ListView.separated(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 6,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: DesignSystem.space2),
                itemBuilder: (context, index) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DesignSystem.space4,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: scheme.outlineVariant
                            .withValues(alpha: isDark ? 0.5 : 0.65),
                        width: 0.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(width: DesignSystem.space3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FractionallySizedBox(
                                widthFactor: index.isEven ? 0.58 : 0.42,
                                child: Container(
                                  height: 13,
                                  decoration: BoxDecoration(
                                    color: fill,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 7),
                              FractionallySizedBox(
                                widthFactor: index.isEven ? 0.28 : 0.22,
                                child: Container(
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: fill,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FileItemRow extends StatefulWidget {
  final NetworkFile item;
  final VoidCallback onTap;

  const _FileItemRow({
    required this.item,
    required this.onTap,
  });

  @override
  State<_FileItemRow> createState() => _FileItemRowState();
}

class _FileItemRowState extends State<_FileItemRow> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  String? _fileExtension(NetworkFile item) {
    if (item.isDirectory) return null;
    final dot = item.name.lastIndexOf('.');
    if (dot <= 0 || dot >= item.name.length - 1) return null;
    final ext = item.name.substring(dot + 1).trim().toUpperCase();
    if (ext.isEmpty || ext.length > 5) return null;
    return ext;
  }

  (IconData, Color) _fileAppearance(
    NetworkFile item,
    ColorScheme scheme,
    Brightness brightness,
  ) {
    final isDark = brightness == Brightness.dark;
    if (item.isDirectory) {
      return (
        CupertinoIcons.folder_fill,
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
      );
    }
    if (item.isVideo) {
      return (CupertinoIcons.play_rectangle_fill, scheme.primary);
    }
    if (item.isAudio) {
      return (
        CupertinoIcons.music_note_2,
        isDark ? const Color(0xFF34D399) : DesignSystem.success,
      );
    }
    if (item.isSubtitle) {
      return (
        CupertinoIcons.captions_bubble_fill,
        isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED),
      );
    }
    return (CupertinoIcons.doc_fill, scheme.onSurfaceVariant);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final item = widget.item;
    final cardColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;
    final radius = BorderRadius.circular(14);
    final (icon, accent) = _fileAppearance(item, scheme, theme.brightness);
    final ext = _fileExtension(item);
    final showSize = !item.isDirectory && item.size > 0;
    final visual = mediaFileVisual(item, context: context);
    final subtitleText = item.isDirectory
        ? S.of(context).browserFolder
        : item.modified != null
            ? formatMediaLibraryTime(item.modified!)
            : visual.label;
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    Widget buildPills() {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ext != null)
            _MetaPill(
              label: ext,
              color: accent,
              tinted: true,
              isDark: isDark,
            ),
          if (ext != null && showSize) const SizedBox(width: 6),
          if (showSize)
            _MetaPill(
              label: item.sizeFormatted,
              color: scheme.onSurfaceVariant,
              tinted: false,
              isDark: isDark,
            ),
        ],
      );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 480;
      return AnimatedScale(
        duration: duration,
        curve: Curves.easeOutCubic,
        scale: _pressed ? 0.985 : 1.0,
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: highlighted && !isDark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: cardColor,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap,
              onHover: (value) => setState(() => _hovered = value),
              onFocusChange: (value) => setState(() => _focused = value),
              onHighlightChanged: (value) => setState(() => _pressed = value),
              borderRadius: radius,
              hoverColor: scheme.onSurface.withValues(
                alpha: isDark ? 0.05 : 0.03,
              ),
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignSystem.space4,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: _focused
                        ? scheme.primary
                        : highlighted
                            ? accent.withValues(alpha: isDark ? 0.42 : 0.34)
                            : scheme.outlineVariant
                                .withValues(alpha: isDark ? 0.55 : 0.7),
                    width: _focused ? 2 : (highlighted ? 1 : 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: duration,
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent.withValues(
                          alpha: highlighted
                              ? (isDark ? 0.24 : 0.16)
                              : (isDark ? 0.16 : 0.10),
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, color: accent, size: 19),
                    ),
                    const SizedBox(width: DesignSystem.space3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.3,
                              fontWeight: DesignSystem.weightSemibold,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (compact && (ext != null || showSize))
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  subtitleText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: DesignSystem.textXs,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                buildPills(),
                              ],
                            )
                          else
                            Text(
                              subtitleText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: DesignSystem.textXs,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!compact && (ext != null || showSize)) ...[
                      const SizedBox(width: DesignSystem.space3),
                      buildPills(),
                    ],
                    const SizedBox(width: DesignSystem.space3),
                    AnimatedContainer(
                      duration: duration,
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: !item.isDirectory && highlighted
                            ? scheme.primary.withValues(
                                alpha: isDark ? 0.22 : 0.12,
                              )
                            : Colors.transparent,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        item.isDirectory
                            ? CupertinoIcons.chevron_right
                            : CupertinoIcons.play_fill,
                        size: item.isDirectory ? 15 : 13,
                        color: highlighted
                            ? (item.isDirectory
                                ? scheme.onSurface
                                : scheme.primary)
                            : scheme.onSurfaceVariant.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _MetaPill extends StatelessWidget {
  final String label;
  final Color color;
  final bool tinted;
  final bool isDark;

  const _MetaPill({
    required this.label,
    required this.color,
    required this.tinted,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: tinted
            ? color.withValues(alpha: isDark ? 0.16 : 0.10)
            : scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.055),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: tinted
            ? Border.all(
                color: color.withValues(alpha: isDark ? 0.28 : 0.20),
                width: 0.5,
              )
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: tinted ? 10.5 : 11,
          height: 1.2,
          fontWeight:
              tinted ? DesignSystem.weightBold : DesignSystem.weightMedium,
          letterSpacing: tinted ? 0.4 : 0,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
