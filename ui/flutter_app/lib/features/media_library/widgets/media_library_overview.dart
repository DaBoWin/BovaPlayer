import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/bova_icons.dart';
import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../discover/widgets/discover_empty_state.dart';
import '../media_library_ui.dart';
import '../models/media_source.dart';

class MediaLibraryOverview extends StatelessWidget {
  final List<MediaSource> sources;
  final bool isLoading;
  final String? errorMessage;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddSource;
  final ValueChanged<MediaSource> onOpenSource;
  final VoidCallback? onOpenIndex;
  final ValueChanged<MediaSource> onOpenSourceOptions;

  const MediaLibraryOverview({
    super.key,
    required this.sources,
    required this.isLoading,
    required this.errorMessage,
    required this.onRefresh,
    required this.onAddSource,
    required this.onOpenSource,
    required this.onOpenSourceOptions,
    this.onOpenIndex,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = DesignSystem.isMobile(context);
    final hPad = isMobile ? DesignSystem.space4 : 28.0;
    final bottomPad = isMobile ? 112.0 : 40.0;

    return RefreshIndicator(
      color: scheme.primary,
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          if (onOpenIndex != null ||
              (errorMessage != null && sources.isNotEmpty))
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, DesignSystem.space4, hPad, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onOpenIndex != null) ...[
                      _IndexedLibraryEntry(onOpen: onOpenIndex!),
                      const SizedBox(height: DesignSystem.space4),
                    ],
                    if (errorMessage != null && sources.isNotEmpty) ...[
                      _InlineErrorBanner(message: errorMessage!),
                      const SizedBox(height: DesignSystem.space4),
                    ],
                  ],
                ),
              ),
            ),
          if (isLoading && sources.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: _InitialLoadingState(),
            )
          else if (sources.isEmpty && errorMessage != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: DiscoverEmptyState(
                tone: DiscoverEmptyTone.error,
                icon: CupertinoIcons.wifi_exclamationmark,
                title: S.of(context).mediaSourceConnectionFailed,
                subtitle: errorMessage!,
                actionLabel: S.of(context).retry,
                actionIcon: CupertinoIcons.refresh,
                onAction: () => onRefresh(),
                secondaryLabel: S.of(context).mediaSourceAdd,
                secondaryIcon: CupertinoIcons.add,
                onSecondary: onAddSource,
              ),
            )
          else if (sources.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: DiscoverEmptyState(
                tone: DiscoverEmptyTone.welcome,
                icon: CupertinoIcons.square_grid_2x2_fill,
                title: S.of(context).mediaSourceEmpty,
                subtitle: S.of(context).mediaSourceEmptyHint,
                actionLabel: S.of(context).mediaSourceAdd,
                actionIcon: CupertinoIcons.add,
                onAction: onAddSource,
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                onOpenIndex == null && errorMessage == null
                    ? DesignSystem.space4
                    : DesignSystem.space1,
                hPad,
                bottomPad,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ListHeader(count: sources.length),
                    const SizedBox(height: DesignSystem.space3),
                    _SourceGrid(
                      sources: sources,
                      onOpenSource: onOpenSource,
                      onOpenSourceOptions: onOpenSourceOptions,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Color _protocolAccent(SourceType type, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (type) {
    SourceType.emby =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
    SourceType.smb =>
      isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
    SourceType.ftp =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
  };
}

class _ListHeader extends StatelessWidget {
  final int count;

  const _ListHeader({required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DesignSystem.space1),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                S.of(context).mediaSourceList,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: DesignSystem.weightSemibold,
                  color: scheme.onSurface,
                  letterSpacing: -0.15,
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: theme.cardTheme.color ?? scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              border: Border.all(
                color: scheme.outlineVariant.withValues(
                  alpha: isDark ? 0.55 : 0.7,
                ),
                width: 0.5,
              ),
            ),
            child: Text(
              S.of(context).mediaSourceCount(count),
              style: TextStyle(
                fontSize: DesignSystem.textXs,
                fontWeight: DesignSystem.weightSemibold,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceGrid extends StatelessWidget {
  final List<MediaSource> sources;
  final ValueChanged<MediaSource> onOpenSource;
  final ValueChanged<MediaSource> onOpenSourceOptions;

  const _SourceGrid({
    required this.sources,
    required this.onOpenSource,
    required this.onOpenSourceOptions,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      // Size the cards to this workspace, not the platform or outer window.
      final crossAxisCount = constraints.maxWidth >= 1040
          ? 3
          : constraints.maxWidth >= 620
              ? 2
              : 1;
      final rows = <Widget>[];

      for (int i = 0; i < sources.length; i += crossAxisCount) {
        final rowChildren = <Widget>[];
        for (int j = 0; j < crossAxisCount; j++) {
          final index = i + j;
          if (index < sources.length) {
            rowChildren.add(
              Expanded(
                child: _SourceGridItem(
                  source: sources[index],
                  onTap: () => onOpenSource(sources[index]),
                  onMoreTap: () => onOpenSourceOptions(sources[index]),
                ),
              ),
            );
          } else {
            rowChildren.add(const Expanded(child: SizedBox()));
          }
          if (j < crossAxisCount - 1) {
            rowChildren.add(const SizedBox(width: DesignSystem.space3));
          }
        }
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: DesignSystem.space3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: rowChildren,
            ),
          ),
        );
      }

      return Column(children: rows);
    });
  }
}

class _SourceGridItem extends StatefulWidget {
  final MediaSource source;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;

  const _SourceGridItem({
    required this.source,
    required this.onTap,
    required this.onMoreTap,
  });

  @override
  State<_SourceGridItem> createState() => _SourceGridItemState();
}

class _SourceGridItemState extends State<_SourceGridItem> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final visual = mediaSourceVisual(widget.source.type, context: context);
    final accent = _protocolAccent(widget.source.type, theme.brightness);
    final cardColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;
    final radius = BorderRadius.circular(DesignSystem.radius2xl);
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    return AnimatedScale(
      duration: duration,
      curve: Curves.easeOutCubic,
      scale: _pressed ? 0.985 : 1.0,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            if (isDark) ...[
              if (highlighted)
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
            ] else
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: highlighted ? 0.09 : 0.035,
                ),
                blurRadius: highlighted ? 16 : 6,
                offset: Offset(0, highlighted ? 6 : 2),
              ),
          ],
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
              alpha: isDark ? 0.04 : 0.025,
            ),
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.fromLTRB(
                DesignSystem.space4,
                DesignSystem.space4,
                DesignSystem.space2,
                DesignSystem.space4,
              ),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: _focused
                      ? scheme.primary
                      : highlighted
                          ? accent.withValues(alpha: isDark ? 0.45 : 0.35)
                          : scheme.outlineVariant.withValues(
                              alpha: isDark ? 0.55 : 0.7,
                            ),
                  width: _focused ? 2 : (highlighted ? 1 : 0.5),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.28 : 0.20),
                        width: 0.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      visual.icon,
                      color: accent,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.source.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.25,
                                  fontWeight: DesignSystem.weightSemibold,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _ProtocolBadge(
                              label: visual.label,
                              color: accent,
                              isDark: isDark,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          sourceEndpointLabel(widget.source),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          sourceDetailLabel(widget.source, context: context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: DesignSystem.textXs,
                            height: 1.3,
                            color:
                                scheme.onSurfaceVariant.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space1),
                  IconButton(
                    onPressed: widget.onMoreTap,
                    tooltip: S.of(context).mediaSourceEdit,
                    style: IconButton.styleFrom(
                      foregroundColor: scheme.onSurfaceVariant,
                      minimumSize: const Size(36, 36),
                      padding: const EdgeInsets.all(6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(BovaIcons.moreOutline, size: 19),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProtocolBadge extends StatelessWidget {
  final String label;
  final Color color;
  final bool isDark;

  const _ProtocolBadge({
    required this.label,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.30 : 0.22),
          width: 0.5,
        ),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: DesignSystem.weightBold,
          letterSpacing: 0.45,
          color: color,
        ),
      ),
    );
  }
}

class _InlineErrorBanner extends StatelessWidget {
  final String message;

  const _InlineErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: DesignSystem.space4,
          vertical: DesignSystem.space3,
        ),
        decoration: BoxDecoration(
          color: scheme.error.withValues(alpha: isDark ? 0.14 : 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: scheme.error.withValues(alpha: isDark ? 0.35 : 0.22),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Icon(
              CupertinoIcons.exclamationmark_circle_fill,
              color: scheme.error,
              size: 19,
            ),
            const SizedBox(width: DesignSystem.space3),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  height: 1.4,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InitialLoadingState extends StatelessWidget {
  const _InitialLoadingState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DesignSystem.space8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoActivityIndicator(radius: 13, color: scheme.primary),
            const SizedBox(height: DesignSystem.space4),
            Text(
              S.of(context).mediaSourceLoading,
              style: TextStyle(
                fontSize: DesignSystem.textSm,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 进入「已索引媒体库」的入口。
///
/// 索引由 Rust 维护，这里只是导航，不自行扫描或计算 id。
class _IndexedLibraryEntry extends StatefulWidget {
  final VoidCallback onOpen;

  const _IndexedLibraryEntry({required this.onOpen});

  @override
  State<_IndexedLibraryEntry> createState() => _IndexedLibraryEntryState();
}

class _IndexedLibraryEntryState extends State<_IndexedLibraryEntry> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;
    final radius = BorderRadius.circular(DesignSystem.radius2xl);
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    return AnimatedScale(
      duration: duration,
      curve: Curves.easeOutCubic,
      scale: _pressed ? 0.985 : 1.0,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            if (isDark) ...[
              if (highlighted)
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.30),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
            ] else
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: highlighted ? 0.08 : 0.03,
                ),
                blurRadius: highlighted ? 16 : 6,
                offset: Offset(0, highlighted ? 6 : 2),
              ),
          ],
        ),
        child: Material(
          color: cardColor,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onOpen,
            onHover: (value) => setState(() => _hovered = value),
            onFocusChange: (value) => setState(() => _focused = value),
            onHighlightChanged: (value) => setState(() => _pressed = value),
            borderRadius: radius,
            hoverColor: scheme.primary.withValues(alpha: isDark ? 0.08 : 0.04),
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(
                horizontal: DesignSystem.space4,
                vertical: 14,
              ),
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    scheme.primary.withValues(alpha: isDark ? 0.12 : 0.065),
                    scheme.primary.withValues(alpha: 0.0),
                  ],
                ),
                border: Border.all(
                  color: _focused
                      ? scheme.primary
                      : highlighted
                          ? scheme.primary.withValues(
                              alpha: isDark ? 0.45 : 0.35,
                            )
                          : scheme.primary.withValues(
                              alpha: isDark ? 0.22 : 0.16,
                            ),
                  width: _focused ? 2 : 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.20 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      BovaIcons.library.filled,
                      size: 21,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          S.of(context).indexedLibraryEntryTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: DesignSystem.weightSemibold,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          S.of(context).indexedLibraryEntrySubtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  AnimatedContainer(
                    duration: duration,
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: highlighted
                          ? scheme.primary.withValues(
                              alpha: isDark ? 0.22 : 0.14,
                            )
                          : scheme.onSurface.withValues(
                              alpha: isDark ? 0.08 : 0.05,
                            ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      CupertinoIcons.chevron_right,
                      size: 15,
                      color: highlighted
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
