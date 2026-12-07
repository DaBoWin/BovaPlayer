import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/shell_top_bar.dart';
import '../../../l10n/generated/app_localizations.dart';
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

  @override
  Widget build(BuildContext context) {
    final items = _visible;

    return Column(
      children: [
        if (widget.embedded)
          _buildEmbeddedToolbar(items.length)
        else ...[
          if (widget.onExit != null) _buildIndexHeader(),
          _buildToolbar(items.length),
        ],
        if (_scanning) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: items.isEmpty ? _buildEmpty() : _buildGrid(items),
        ),
      ],
    );
  }

  Widget _buildEmbeddedToolbar(int count) {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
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
            SizedBox(width: 200, height: 32, child: _buildCompactSearch())
          else
            WorkspaceIconButton(
              key: const ValueKey('indexed-library-search-button'),
              icon: Icons.search_rounded,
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
              icon: Icon(Icons.filter_list_rounded,
                  size: 18,
                  color: _filter == null
                      ? scheme.onSurfaceVariant
                      : scheme.primary),
              initialValue: _filter ?? 'all',
              onSelected: (value) =>
                  setState(() => _filter = value == 'all' ? null : value),
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                    value: 'all',
                    checked: _filter == null,
                    child: Text(l.indexedLibraryAll)),
                CheckedPopupMenuItem(
                    value: 'Matched',
                    checked: _filter == 'Matched',
                    child: Text(l.indexedLibraryMatched)),
                CheckedPopupMenuItem(
                    value: 'Pending',
                    checked: _filter == 'Pending',
                    child: Text(l.indexedLibraryPending)),
              ],
            ),
          ),
          if (_scanning)
            Tooltip(
              message: l.indexedLibraryScanning,
              child: const SizedBox(
                  width: 32,
                  height: 32,
                  child: Center(
                      child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2)))),
            )
          else
            WorkspaceIconButton(
              key: const ValueKey('indexed-library-scan'),
              icon: Icons.refresh_rounded,
              tooltip: l.indexedLibraryScan,
              onPressed: _doScan,
            ),
        ],
      );
    });
  }

  Widget _buildCompactSearch() {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      key: const ValueKey('indexed-library-search'),
      controller: _searchController,
      style: const TextStyle(fontSize: 14),
      onChanged: (value) => setState(() => _query = value.trim()),
      decoration: InputDecoration(
        hintText: S.of(context).indexedLibrarySearchHint,
        hintStyle: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        prefixIcon: const Icon(Icons.search_rounded, size: 16),
        prefixIconConstraints: const BoxConstraints(minWidth: 30),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        isDense: true,
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: scheme.primary)),
      ),
    );
  }

  void _showSearchDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(S.of(context).actionSearch),
        content: SizedBox(width: 320, child: _buildCompactSearch()),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(S.of(context).confirm)),
        ],
      ),
    );
  }

  Widget _buildToolbar(int count) {
    final l = S.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: l.indexedLibrarySearchHint,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  style: const TextStyle(fontSize: 14),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _scanning ? null : _doScan,
                icon: _scanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 18),
                label: Text(
                  _scanning ? l.indexedLibraryScanning : l.indexedLibraryScan,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                l.indexedLibraryCount(count),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              _filterChip(l.indexedLibraryAll, null),
              const SizedBox(width: 6),
              _filterChip(l.indexedLibraryMatched, 'Matched'),
              const SizedBox(width: 6),
              _filterChip(l.indexedLibraryPending, 'Pending'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String? state) {
    final selected = _filter == state;
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => setState(() => _filter = state),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.video_library_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          const SizedBox(height: 16),
          Text(
            S.of(context).indexedLibraryEmpty,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            S.of(context).indexedLibraryEmptyHint,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIndexHeader() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: S.of(context).indexedLibraryBackToSources,
            icon: const Icon(Icons.arrow_back, size: 20),
            onPressed: widget.onExit,
          ),
          const SizedBox(width: 4),
          Text(
            S.of(context).indexedLibraryTitle,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          Text(
            widget.index.isRustBacked
                ? S.of(context).indexedLibraryRust
                : S.of(context).indexedLibraryRustUnavailable,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              color: widget.index.isRustBacked ? scheme.primary : scheme.error,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<IndexedEntry> items) {
    final isDesktop = DesignSystem.isDesktop(context);
    final crossAxisCount = isDesktop ? 6 : 3;

    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 16, 16, isDesktop ? 16 : 112),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: 0.62,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: items.length,
      itemBuilder: (context, i) => _MediaCard(
        item: items[i],
        onTap: () => widget.onPlay(items[i]),
      ),
    );
  }
}

class _MediaCard extends StatefulWidget {
  final IndexedEntry item;
  final VoidCallback onTap;

  const _MediaCard({required this.item, required this.onTap});

  @override
  State<_MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<_MediaCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final poster = item.metadata?['posterUrl']?.toString();
    final title = item.metadata?['displayTitle']?.toString().isNotEmpty == true
        ? item.metadata!['displayTitle'].toString()
        : item.displayTitle;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: DesignSystem.durationFast,
          curve: DesignSystem.easeOutQuart,
          transform: Matrix4.identity()
            ..translateByDouble(0.0, _hovered ? -4.0 : 0.0, 0.0, 1.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      poster != null
                          ? Image.network(
                              poster,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  _placeholder(context),
                            )
                          : _placeholder(context),
                      if (item.scrape == 'Pending')
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Tooltip(
                            message:
                                S.of(context).indexedLibraryPendingMetadata,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Colors.amber,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              if (item.episode != null)
                Text(
                  'S${item.season ?? 1}E${item.episode}',
                  style: TextStyle(
                    fontSize: 10,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.movie_outlined,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    );
  }
}
