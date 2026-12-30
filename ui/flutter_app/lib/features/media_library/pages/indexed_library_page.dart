import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/shell_top_bar.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../discover/widgets/discover_empty_state.dart';
import '../../media_library/services/media_library_index.dart';
import '../../media_library/services/rust_library_bridge.dart';

/// 媒体库浏览页：完全由 `MediaLibraryIndex` 驱动。
///
/// 展示已扫描并缓存在索引中的媒体，支持：
/// - 按刮削状态筛选
/// - 显示海报（已刮削条目）
/// - 点击直接播放（自动走双引擎路由）
class IndexedLibraryPage extends StatefulWidget {
  final MediaLibraryIndex index;
  final Future<void> Function() onScan;
  final ValueChanged<IndexedEntry> onPlay;
  final VoidCallback? onExit;
  final bool embedded;

  const IndexedLibraryPage({
    super.key,
    required this.index,
    required this.onScan,
    required this.onPlay,
    this.onExit,
    this.embedded = false,
  });

  @override
  State<IndexedLibraryPage> createState() => _IndexedLibraryPageState();
}

class _IndexedLibraryPageState extends State<IndexedLibraryPage> {
  String _query = '';
  String? _filter;
  bool _scanning = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<IndexedEntry> get _visible {
    var items = widget.index.all;

    if (_filter != null) {
      items = items.where((i) => i.scrape == _filter).toList();
    }

    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      items = items.where((i) {
        if (i.title.toLowerCase().contains(q)) return true;
        if (i.path.toLowerCase().contains(q)) return true;
        return false;
      }).toList();
    }

    return items;
  }

  Future<void> _doScan() async {
    setState(() => _scanning = true);
    try {
      await widget.onScan();
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _filter = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _visible;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        if (widget.embedded)
          _buildEmbeddedToolbar(items.length)
        else ...[
          if (widget.onExit != null) _buildIndexHeader(),
          _buildToolbar(items.length),
        ],
        AnimatedSwitcher(
          duration: DesignSystem.motion(context),
          child: _scanning
              ? SizedBox(
                  key: const ValueKey('indexed-scan-progress'),
                  height: 2.5,
                  child: LinearProgressIndicator(
                    minHeight: 2.5,
                    color: scheme.primary,
                    backgroundColor: scheme.primary.withValues(alpha: 0.14),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('indexed-scan-idle')),
        ),
        Expanded(
          child: items.isEmpty ? _buildEmpty() : _buildGrid(items),
        ),
      ],
    );
  }

  Widget _buildEmbeddedToolbar(int count) {
    final l = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final popupBg = theme.cardTheme.color ?? scheme.surfaceContainerHighest;

    return LayoutBuilder(builder: (context, constraints) {
      return ShellTopBar(
        key: const ValueKey('indexed-library-toolbar'),
        title: l.indexedLibraryTitle,
        titleWidget: WorkspaceBreadcrumbs(entries: [
          WorkspaceBreadcrumb(label: l.navMediaLibrary, onTap: widget.onExit),
          WorkspaceBreadcrumb(label: l.indexedLibraryTitle),
        ]),
        sectionIcon: Icons.video_library_outlined,
        onBack: widget.onExit,
        subtitle:
            '${l.indexedLibraryCount(count)} · ${widget.index.isRustBacked ? l.indexedLibraryRust : l.indexedLibraryRustUnavailable}',
        actions: [
          if (constraints.maxWidth >= 760)
            SizedBox(width: 216, height: 32, child: _buildCompactSearch())
          else
            WorkspaceIconButton(
              key: const ValueKey('indexed-library-search-button'),
              icon: CupertinoIcons.search,
              tooltip: l.indexedLibrarySearchHint,
              onPressed: _showSearchDialog,
            ),
          const SizedBox(width: 4),
          SizedBox(
            width: 32,
            height: 32,
            child: PopupMenuButton<String>(
              key: const ValueKey('indexed-library-filter'),
              tooltip: _filter == 'Matched'
                  ? l.indexedLibraryMatched
                  : _filter == 'Pending'
                      ? l.indexedLibraryPending
                      : l.indexedLibraryAll,
              padding: EdgeInsets.zero,
              color: popupBg,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: scheme.outlineVariant
                      .withValues(alpha: isDark ? 0.55 : 0.7),
                  width: 0.5,
                ),
              ),
              icon: Icon(
                Icons.filter_list_rounded,
                size: 18,
                color:
                    _filter == null ? scheme.onSurfaceVariant : scheme.primary,
              ),
              initialValue: _filter ?? 'all',
              onSelected: (value) =>
                  setState(() => _filter = value == 'all' ? null : value),
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: 'all',
                  checked: _filter == null,
                  child: Text(l.indexedLibraryAll),
                ),
                CheckedPopupMenuItem(
                  value: 'Matched',
                  checked: _filter == 'Matched',
                  child: Text(l.indexedLibraryMatched),
                ),
                CheckedPopupMenuItem(
                  value: 'Pending',
                  checked: _filter == 'Pending',
                  child: Text(l.indexedLibraryPending),
                ),
              ],
            ),
          ),
          if (_scanning)
            Tooltip(
              message: l.indexedLibraryScanning,
              child: SizedBox(
                width: 32,
                height: 32,
                child: Center(
                  child: CupertinoActivityIndicator(
                    radius: 8,
                    color: scheme.primary,
                  ),
                ),
              ),
            )
          else
            WorkspaceIconButton(
              key: const ValueKey('indexed-library-scan'),
              icon: CupertinoIcons.arrow_2_circlepath,
              tooltip: l.indexedLibraryScan,
              onPressed: _doScan,
            ),
        ],
      );
    });
  }

  Widget _buildCompactSearch() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(DesignSystem.radiusFull);

    return TextField(
      key: const ValueKey('indexed-library-search'),
      controller: _searchController,
      style: TextStyle(fontSize: 13, color: scheme.onSurface),
      onChanged: (value) => setState(() => _query = value.trim()),
      decoration: InputDecoration(
        hintText: S.of(context).indexedLibrarySearchHint,
        hintStyle: TextStyle(
          fontSize: 12.5,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
        prefixIcon: Icon(
          CupertinoIcons.search,
          size: 14,
          color: scheme.onSurfaceVariant,
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 32),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                icon: Icon(
                  CupertinoIcons.clear_circled_solid,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        isDense: true,
        filled: true,
        fillColor: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.45),
            width: 0.5,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.45),
            width: 0.5,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
    );
  }

  void _showSearchDialog() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: theme.cardTheme.color ?? scheme.surfaceContainerHighest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.7),
            width: 0.5,
          ),
        ),
        title: Text(
          S.of(context).actionSearch,
          style: theme.textTheme.titleLarge,
        ),
        content: SizedBox(width: 340, child: _buildCompactSearch()),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(S.of(context).confirm),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(int count) {
    final l = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isMobile = DesignSystem.isMobile(context);
    final hPad = isMobile ? DesignSystem.space4 : 28.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  decoration: BoxDecoration(
                    color: theme.cardTheme.color ??
                        scheme.surfaceContainerHighest,
                    borderRadius:
                        BorderRadius.circular(DesignSystem.radiusFull),
                    border: Border.all(
                      color: scheme.outlineVariant
                          .withValues(alpha: isDark ? 0.55 : 0.7),
                      width: 0.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(
                        CupertinoIcons.search,
                        size: 17,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: TextStyle(
                            fontSize: 14,
                            color: scheme.onSurface,
                          ),
                          decoration: InputDecoration(
                            hintText: l.indexedLibrarySearchHint,
                            hintStyle: TextStyle(
                              fontSize: 14,
                              color: scheme.onSurfaceVariant
                                  .withValues(alpha: 0.8),
                            ),
                            filled: false,
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 10),
                          ),
                          onChanged: (v) => setState(() => _query = v.trim()),
                        ),
                      ),
                      if (_query.isNotEmpty)
                        IconButton(
                          icon: Icon(
                            CupertinoIcons.clear_circled_solid,
                            size: 17,
                            color: scheme.onSurfaceVariant,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      else
                        const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _scanning ? null : _doScan,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(DesignSystem.radiusFull),
                  ),
                ),
                icon: _scanning
                    ? CupertinoActivityIndicator(
                        radius: 8,
                        color: scheme.onPrimary,
                      )
                    : const Icon(CupertinoIcons.arrow_2_circlepath, size: 17),
                label: Text(
                  _scanning ? l.indexedLibraryScanning : l.indexedLibraryScan,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(
                    alpha: isDark ? 0.08 : 0.055,
                  ),
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                ),
                child: Text(
                  l.indexedLibraryCount(count),
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    fontWeight: DesignSystem.weightSemibold,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: false,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: l.indexedLibraryAll,
                        selected: _filter == null,
                        onTap: () => setState(() => _filter = null),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: l.indexedLibraryMatched,
                        selected: _filter == 'Matched',
                        onTap: () => setState(() => _filter = 'Matched'),
                      ),
                      const SizedBox(width: 8),
                      _FilterPill(
                        label: l.indexedLibraryPending,
                        selected: _filter == 'Pending',
                        onTap: () => setState(() => _filter = 'Pending'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    final l = S.of(context);
    final hasActiveFilter = _query.isNotEmpty || _filter != null;
    final hasAnyItems = widget.index.all.isNotEmpty;

    if (hasActiveFilter && hasAnyItems) {
      return DiscoverEmptyState(
        tone: DiscoverEmptyTone.neutral,
        icon: CupertinoIcons.search,
        title: l.indexedLibraryEmpty,
        subtitle: l.indexedLibrarySearchHint,
        actionLabel: l.indexedLibraryAll,
        actionIcon: CupertinoIcons.clear,
        onAction: _clearFilters,
      );
    }

    return DiscoverEmptyState(
      tone: DiscoverEmptyTone.neutral,
      icon: CupertinoIcons.film,
      title: l.indexedLibraryEmpty,
      subtitle: l.indexedLibraryEmptyHint,
      actionLabel: _scanning ? l.indexedLibraryScanning : l.indexedLibraryScan,
      actionIcon: CupertinoIcons.arrow_2_circlepath,
      onAction: _scanning ? null : _doScan,
    );
  }

  Widget _buildIndexHeader() {
    final l = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final rustBacked = widget.index.isRustBacked;
    final statusColor = rustBacked
        ? (isDark ? const Color(0xFF34D399) : DesignSystem.success)
        : scheme.error;
    final hPad = DesignSystem.isMobile(context) ? DesignSystem.space3 : 20.0;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(hPad, 12, hPad + 4, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: l.indexedLibraryBackToSources,
            icon: const Icon(CupertinoIcons.chevron_back, size: 20),
            onPressed: widget.onExit,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              l.indexedLibraryTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: DesignSystem.weightSemibold,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              border: Border.all(
                color: statusColor.withValues(alpha: isDark ? 0.30 : 0.22),
                width: 0.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  rustBacked
                      ? l.indexedLibraryRust
                      : l.indexedLibraryRustUnavailable,
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    fontWeight: DesignSystem.weightSemibold,
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<IndexedEntry> items) {
    final isMobile = DesignSystem.isMobile(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final hPad = width < 600 ? 16.0 : 28.0;
        final gap = width < 600 ? 12.0 : 18.0;
        final innerWidth = (width - hPad * 2).clamp(120.0, double.infinity);
        final columns = innerWidth < 260
            ? 1
            : innerWidth < 510
                ? 2
                : (innerWidth / 190).round().clamp(3, 8);
        final cardWidth = (innerWidth - (columns - 1) * gap) / columns;

        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            hPad,
            16,
            hPad,
            isMobile ? 112 : 40,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: 20,
            mainAxisExtent: _IndexedPosterCard.extent(context, cardWidth),
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => _IndexedPosterCard(
            item: items[i],
            onTap: () => widget.onPlay(items[i]),
          ),
        );
      },
    );
  }
}

class _FilterPill extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_FilterPill> createState() => _FilterPillState();
}

class _FilterPillState extends State<_FilterPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);
    final bgColor = widget.selected
        ? scheme.primary
        : _hovered
            ? scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.07)
            : theme.cardTheme.color ?? scheme.surfaceContainerHighest;
    final fgColor = widget.selected ? scheme.onPrimary : scheme.onSurface;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: _focused
                  ? scheme.primary
                  : widget.selected
                      ? Colors.transparent
                      : scheme.outlineVariant
                          .withValues(alpha: isDark ? 0.55 : 0.7),
              width: _focused ? 2 : 0.5,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.2,
              fontWeight: widget.selected
                  ? DesignSystem.weightSemibold
                  : DesignSystem.weightMedium,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _IndexedPosterCard extends StatefulWidget {
  final IndexedEntry item;
  final VoidCallback onTap;

  const _IndexedPosterCard({required this.item, required this.onTap});

  static const double aspectRatio = 0.704;

  static double extent(BuildContext context, double cardWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    return cardWidth / aspectRatio +
        14 +
        scaler.scale(15) * 1.3 +
        scaler.scale(13) * 1.3;
  }

  @override
  State<_IndexedPosterCard> createState() => _IndexedPosterCardState();
}

class _IndexedPosterCardState extends State<_IndexedPosterCard> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = widget.item;
    final poster = item.metadata?['posterUrl']?.toString();
    final title = item.metadata?['displayTitle']?.toString().isNotEmpty == true
        ? item.metadata!['displayTitle'].toString()
        : item.displayTitle;
    final episodeTag = item.episode != null
        ? 'S${(item.season ?? 1).toString().padLeft(2, '0')}E${item.episode.toString().padLeft(2, '0')}'
        : null;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final kindLabel = switch (item.kind) {
      'Movie' => isZh ? '电影' : 'Movie',
      'Episode' => isZh ? '剧集' : 'Episode',
      'Series' => isZh ? '剧集' : 'Series',
      _ => item.kind,
    };
    final meta = [
      if (item.year != null) '${item.year}',
      if (episodeTag != null) episodeTag else if (kindLabel.isNotEmpty) kindLabel,
    ].join(' · ');

    final radius = BorderRadius.circular(12);
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (value) => setState(() => _hovered = value),
        onFocusChange: (value) => setState(() => _focused = value),
        onHighlightChanged: (value) => setState(() => _pressed = value),
        borderRadius: radius,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedScale(
              duration: duration,
              curve: Curves.easeOutCubic,
              scale: _pressed ? 0.975 : 1.0,
              child: AnimatedContainer(
                duration: duration,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black
                          .withValues(alpha: highlighted ? 0.20 : 0.09),
                      blurRadius: highlighted ? 16 : 6,
                      offset: Offset(0, highlighted ? 6 : 2),
                    ),
                  ],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: _focused
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.10),
                    width: _focused ? 2.5 : 0.5,
                  ),
                ),
                child: AspectRatio(
                  aspectRatio: _IndexedPosterCard.aspectRatio,
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedScale(
                          duration: DesignSystem.motion(
                            context,
                            DesignSystem.durationNormal,
                          ),
                          curve: Curves.easeOutCubic,
                          scale: highlighted ? 1.045 : 1.0,
                          child: poster != null && poster.isNotEmpty
                              ? Image.network(
                                  poster,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, __, ___) =>
                                      const _IndexedPosterFallback(),
                                )
                              : const _IndexedPosterFallback(),
                        ),
                        if (episodeTag != null)
                          Positioned(
                            left: 8,
                            top: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xBD0D0D12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  width: 0.5,
                                ),
                              ),
                              child: Text(
                                episodeTag,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        if (item.scrape == 'Pending')
                          Positioned(
                            top: 8,
                            right: 8,
                            child: Tooltip(
                              message:
                                  S.of(context).indexedLibraryPendingMetadata,
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: const Color(0xBD0D0D12),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                    width: 0.5,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: DesignSystem.accent400,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                height: 1.3,
                fontWeight: DesignSystem.weightSemibold,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IndexedPosterFallback extends StatelessWidget {
  const _IndexedPosterFallback();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: 0.09),
            scheme.onSurface.withValues(alpha: 0.06),
          ],
        ),
      ),
      child: Icon(
        CupertinoIcons.film,
        color: scheme.onSurfaceVariant,
        size: 34,
      ),
    );
  }
}
