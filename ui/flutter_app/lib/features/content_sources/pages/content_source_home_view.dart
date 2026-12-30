import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../player/playback_router.dart';
import '../../../player_window/desktop_player_window.dart';
import '../../discover/widgets/discover_empty_state.dart';
import '../models/content_item.dart';
import '../models/content_source.dart';
import '../services/content_source_client.dart';
import '../widgets/content_poster_image.dart';
import 'content_source_detail_page.dart';

class ContentSourceHomeView extends StatefulWidget {
  const ContentSourceHomeView({
    super.key,
    required this.source,
    this.onOpenSourceSettings,
    this.client,
  });

  final ContentSource source;
  final VoidCallback? onOpenSourceSettings;
  final ContentSourceClient? client;

  @override
  State<ContentSourceHomeView> createState() => _ContentSourceHomeViewState();
}

class _ContentSourceHomeViewState extends State<ContentSourceHomeView> {
  late final ContentSourceClient _client;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  List<ContentCategory> _categories = const [];
  final List<ContentItem> _items = [];
  ContentCategory? _selectedCategory;
  int _page = 1;
  bool _hasMore = false;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;
  String _activeQuery = '';
  int _requestGen = 0;

  @override
  void initState() {
    super.initState();
    _client = widget.client ?? ContentSourceClient();
    _load(reset: true, syncState: false);
  }

  @override
  void didUpdateWidget(covariant ContentSourceHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.id != widget.source.id ||
        oldWidget.source.url != widget.source.url ||
        !mapEquals(oldWidget.source.settings, widget.source.settings)) {
      _selectedCategory = null;
      _activeQuery = '';
      _searchController.clear();
      _categories = const [];
      _load(reset: true, syncState: false);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset, bool syncState = true}) async {
    final gen = ++_requestGen;
    final targetPage = reset ? 1 : _page + 1;
    if (syncState) {
      setState(() {
        if (reset) {
          _isLoading = true;
          _errorMessage = null;
        } else {
          _isLoadingMore = true;
        }
      });
    } else if (reset) {
      _isLoading = true;
      _errorMessage = null;
    } else {
      _isLoadingMore = true;
    }

    try {
      final result = await _client.browse(
        widget.source,
        category: _selectedCategory,
        page: targetPage,
        keyword: _activeQuery,
      );
      if (!mounted || gen != _requestGen) return;
      setState(() {
        if (result.categories.isNotEmpty) {
          _categories = result.categories;
        }
        if (reset) {
          _items
            ..clear()
            ..addAll(result.items);
        } else {
          _items.addAll(result.items);
        }
        _page = targetPage;
        _hasMore = result.hasMore;
        _isLoading = false;
        _isLoadingMore = false;
      });
    } catch (e) {
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _isLoading = false;
        _isLoadingMore = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _onItemTap(ContentItem item) async {
    if (item.sourceType == ContentSourceType.m3u &&
        item.directPlayUrl != null &&
        item.directPlayUrl!.isNotEmpty) {
      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: item.directPlayUrl!,
        title: item.title,
        httpHeaders: item.headers.isEmpty ? null : item.headers,
        profile: const PlaybackProfile(requiresSubtitleRendering: true),
      );
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ContentSourceDetailPage(
          source: widget.source,
          item: item,
          client: _client,
        ),
      ),
    );
  }

  void _submitSearch([String? value]) {
    final next = (value ?? _searchController.text).trim();
    setState(() => _activeQuery = next);
    _load(reset: true);
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _activeQuery = '');
    _load(reset: true);
  }

  void _selectCategory(ContentCategory? category) {
    if (_selectedCategory?.id == category?.id && _activeQuery.isEmpty) return;
    setState(() {
      _selectedCategory = category;
      _activeQuery = '';
      _searchController.clear();
    });
    _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = DesignSystem.isMobile(context);
    final isLiveSource = widget.source.type == ContentSourceType.m3u;
    final hPad = isMobile ? 16.0 : 28.0;

    return RefreshIndicator(
      color: scheme.primary,
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SourceHeaderBar(
                    source: widget.source,
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    activeQuery: _activeQuery,
                    isLoading: _isLoading,
                    itemCount: _items.length,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _submitSearch,
                    onClear: _clearSearch,
                    onRefresh: () => _submitSearch(),
                    onOpenSettings: widget.onOpenSourceSettings,
                  ),
                  if (_categories.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _CategoryPillStrip(
                      categories: _categories,
                      selectedCategory: _selectedCategory,
                      onSelect: _selectCategory,
                    ),
                  ],
                  if (_activeQuery.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _ActiveSearchBanner(
                      query: _activeQuery,
                      count: _items.length,
                      isLoading: _isLoading,
                      onClear: _clearSearch,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_isLoading)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              sliver: _SkeletonPosterGrid(isLive: isLiveSource),
            )
          else if (_errorMessage != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: DiscoverEmptyState(
                tone: DiscoverEmptyTone.error,
                icon: CupertinoIcons.wifi_exclamationmark,
                title: '加载「${widget.source.name}」失败',
                subtitle: _errorMessage!,
                actionLabel: '重新加载',
                actionIcon: CupertinoIcons.refresh,
                onAction: () => _load(reset: true),
                secondaryLabel:
                    widget.onOpenSourceSettings != null ? '管理内容源' : null,
                secondaryIcon: CupertinoIcons.slider_horizontal_3,
                onSecondary: widget.onOpenSourceSettings,
              ),
            )
          else if (_items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: DiscoverEmptyState(
                icon: _activeQuery.isNotEmpty
                    ? CupertinoIcons.search
                    : CupertinoIcons.film,
                title: _activeQuery.isNotEmpty
                    ? '未找到「$_activeQuery」相关内容'
                    : '该分类下暂无内容',
                subtitle: _activeQuery.isNotEmpty
                    ? '可以尝试更短的关键词，或清空搜索查看全部片单。'
                    : '试试切换其他分类，或点击刷新重新拉取当前内容源。',
                actionLabel: _activeQuery.isNotEmpty ? '清空搜索' : '刷新内容源',
                actionIcon: _activeQuery.isNotEmpty
                    ? CupertinoIcons.clear
                    : CupertinoIcons.refresh,
                onAction:
                    _activeQuery.isNotEmpty ? _clearSearch : () => _load(reset: true),
              ),
            )
          else ...[
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              sliver: _AdaptiveContentGrid(
                items: _items,
                isLive: isLiveSource,
                onItemTap: _onItemTap,
              ),
            ),
            if (_hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Center(
                    child: OutlinedButton(
                      onPressed:
                          _isLoadingMore ? null : () => _load(reset: false),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(156, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 10,
                        ),
                      ),
                      child: _isLoadingMore
                          ? const CupertinoActivityIndicator(radius: 9)
                          : const Text('加载更多'),
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(height: isMobile ? 116 : 40),
            ),
          ],
        ],
      ),
    );
  }
}

class _SourceHeaderBar extends StatelessWidget {
  const _SourceHeaderBar({
    required this.source,
    required this.controller,
    required this.focusNode,
    required this.activeQuery,
    required this.isLoading,
    required this.itemCount,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onRefresh,
    this.onOpenSettings,
  });

  final ContentSource source;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String activeQuery;
  final bool isLoading;
  final int itemCount;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onRefresh;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasText = controller.text.isNotEmpty || activeQuery.isNotEmpty;

    return Row(
      children: [
        Expanded(
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              border: Border.all(
                color: scheme.onSurface.withValues(alpha: 0.08),
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 14),
                Icon(
                  CupertinoIcons.search,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    textInputAction: TextInputAction.search,
                    style: TextStyle(
                      fontSize: 14,
                      color: scheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      hintText: '在「${source.name}」中搜索影片或频道…',
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                      filled: false,
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: onChanged,
                    onSubmitted: onSubmitted,
                  ),
                ),
                if (hasText)
                  _ToolbarCircleButton(
                    icon: CupertinoIcons.clear_circled_solid,
                    tooltip: '清空搜索',
                    size: 18,
                    onPressed: onClear,
                  ),
                if (controller.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: FilledButton(
                      onPressed: () => onSubmitted(controller.text),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(56, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('搜索'),
                    ),
                  )
                else
                  const SizedBox(width: 6),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        _ToolbarIconPill(
          icon: CupertinoIcons.refresh,
          tooltip: '刷新当前源',
          busy: isLoading,
          onPressed: isLoading ? null : onRefresh,
        ),
        if (onOpenSettings != null) ...[
          const SizedBox(width: 8),
          _ToolbarIconPill(
            icon: CupertinoIcons.slider_horizontal_3,
            tooltip: '管理内容源',
            onPressed: onOpenSettings,
          ),
        ],
      ],
    );
  }
}

class _ToolbarCircleButton extends StatelessWidget {
  const _ToolbarCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 18,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onPressed,
        radius: 18,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: size, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _ToolbarIconPill extends StatefulWidget {
  const _ToolbarIconPill({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  State<_ToolbarIconPill> createState() => _ToolbarIconPillState();
}

class _ToolbarIconPillState extends State<_ToolbarIconPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = DesignSystem.motion(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onPressed,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            child: AnimatedContainer(
              duration: duration,
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: _hovered
                    ? scheme.onSurface.withValues(alpha: 0.08)
                    : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                border: Border.all(
                  color: scheme.onSurface.withValues(alpha: 0.08),
                ),
              ),
              alignment: Alignment.center,
              child: widget.busy
                  ? const CupertinoActivityIndicator(radius: 8)
                  : Icon(widget.icon, size: 18, color: scheme.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryPillStrip extends StatelessWidget {
  const _CategoryPillStrip({
    required this.categories,
    required this.selectedCategory,
    required this.onSelect,
  });

  final List<ContentCategory> categories;
  final ContentCategory? selectedCategory;
  final ValueChanged<ContentCategory?> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _CategoryPill(
            label: '全部推荐',
            selected: selectedCategory == null,
            onTap: () => onSelect(null),
          ),
          for (final cat in categories) ...[
            const SizedBox(width: 8),
            _CategoryPill(
              label: cat.name,
              selected: selectedCategory?.id == cat.id,
              onTap: () => onSelect(cat),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryPill extends StatefulWidget {
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CategoryPill> createState() => _CategoryPillState();
}

class _CategoryPillState extends State<_CategoryPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = DesignSystem.motion(context);
    final bgColor = widget.selected
        ? scheme.primary
        : _hovered
            ? scheme.onSurface.withValues(alpha: 0.08)
            : scheme.surfaceContainerHighest;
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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: _focused
                  ? scheme.primary
                  : widget.selected
                      ? Colors.transparent
                      : scheme.onSurface.withValues(alpha: 0.08),
              width: _focused ? 2 : 1,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 13,
              height: 1.2,
              fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: fgColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveSearchBanner extends StatelessWidget {
  const _ActiveSearchBanner({
    required this.query,
    required this.count,
    required this.isLoading,
    required this.onClear,
  });

  final String query;
  final int count;
  final bool isLoading;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            isLoading ? '正在搜索「$query」…' : '「$query」的搜索结果（$count）',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        TextButton(
          onPressed: onClear,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text('返回全部'),
        ),
      ],
    );
  }
}

class _AdaptiveContentGrid extends StatelessWidget {
  const _AdaptiveContentGrid({
    required this.items,
    required this.isLive,
    required this.onItemTap,
  });

  final List<ContentItem> items;
  final bool isLive;
  final ValueChanged<ContentItem> onItemTap;

  static const _posterAspectRatio = 0.704;

  static double _posterExtent(BuildContext context, double cardWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    return cardWidth / _posterAspectRatio +
        14 +
        scaler.scale(15) * 1.3 +
        scaler.scale(13) * 1.3;
  }

  static double _liveExtent(BuildContext context, double cardWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    return (cardWidth * 0.62).clamp(96.0, 148.0) +
        scaler.scale(14) * 1.3 +
        scaler.scale(12) * 1.3 +
        20;
  }

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final gap = width < 600 ? 12.0 : 18.0;
        final columns = isLive
            ? (width < 420
                ? 2
                : width < 760
                    ? 3
                    : (width / 210).round().clamp(3, 6))
            : (width < 260
                ? 1
                : width < 510
                    ? 2
                    : (width / 190).round().clamp(3, 8));
        final cardWidth = (width - (columns - 1) * gap) / columns;
        final extent = isLive
            ? _liveExtent(context, cardWidth)
            : _posterExtent(context, cardWidth);

        return SliverGrid.builder(
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: isLive ? 14 : 20,
            mainAxisExtent: extent,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            return _ContentGridCard(
              item: item,
              onTap: () => onItemTap(item),
            );
          },
        );
      },
    );
  }
}

class _SkeletonPosterGrid extends StatefulWidget {
  const _SkeletonPosterGrid({required this.isLive});

  final bool isLive;

  @override
  State<_SkeletonPosterGrid> createState() => _SkeletonPosterGridState();
}

class _SkeletonPosterGridState extends State<_SkeletonPosterGrid>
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
    final scheme = Theme.of(context).colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final gap = width < 600 ? 12.0 : 18.0;
        final columns = widget.isLive
            ? (width < 420 ? 2 : (width / 210).round().clamp(3, 6))
            : (width < 260
                ? 1
                : width < 510
                    ? 2
                    : (width / 190).round().clamp(3, 8));
        final cardWidth = (width - (columns - 1) * gap) / columns;
        final extent = widget.isLive
            ? _AdaptiveContentGrid._liveExtent(context, cardWidth)
            : _AdaptiveContentGrid._posterExtent(context, cardWidth);

        return SliverGrid.builder(
          itemCount: columns * 2,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: widget.isLive ? 14 : 20,
            mainAxisExtent: extent,
          ),
          itemBuilder: (context, index) {
            return AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) {
                final alpha = reducedMotion
                    ? 0.08
                    : 0.06 + (_pulse.value * 0.07);
                final fill = scheme.onSurface.withValues(alpha: alpha);
                if (widget.isLive) {
                  return Container(
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(14),
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: _AdaptiveContentGrid._posterAspectRatio,
                      child: Container(
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      height: 13,
                      width: cardWidth * 0.78,
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 11,
                      width: cardWidth * 0.45,
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _ContentGridCard extends StatefulWidget {
  const _ContentGridCard({
    required this.item,
    required this.onTap,
  });

  final ContentItem item;
  final VoidCallback onTap;

  @override
  State<_ContentGridCard> createState() => _ContentGridCardState();
}

class _ContentGridCardState extends State<_ContentGridCard> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = widget.item;
    final isLive = item.sourceType == ContentSourceType.m3u;
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    if (isLive) {
      final radius = BorderRadius.circular(14);
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (v) => setState(() => _hovered = v),
          onFocusChange: (v) => setState(() => _focused = v),
          onHighlightChanged: (v) => setState(() => _pressed = v),
          borderRadius: radius,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: AnimatedScale(
            duration: duration,
            curve: Curves.easeOutCubic,
            scale: _pressed ? 0.975 : 1,
            child: AnimatedContainer(
              duration: duration,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).cardTheme.color ??
                    scheme.surfaceContainerHighest,
                borderRadius: radius,
                border: Border.all(
                  color: _focused
                      ? scheme.primary
                      : highlighted
                          ? scheme.onSurface.withValues(alpha: 0.18)
                          : scheme.outlineVariant.withValues(alpha: 0.7),
                  width: _focused ? 2 : 1,
                ),
                boxShadow: highlighted
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.10),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: item.posterUrl != null &&
                              item.posterUrl!.startsWith('http')
                          ? Image.network(
                              item.posterUrl!,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(
                                CupertinoIcons.tv,
                                size: 30,
                                color: scheme.primary,
                              ),
                            )
                          : Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                CupertinoIcons.tv,
                                size: 24,
                                color: scheme.primary,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (item.remarks != null && item.remarks!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      item.remarks!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.25,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    final radius = BorderRadius.circular(12);
    final meta = [
      if (item.year != null && item.year!.isNotEmpty) item.year!,
      if (item.categoryName != null && item.categoryName!.isNotEmpty)
        item.categoryName!,
    ].join(' · ');

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        onHighlightChanged: (v) => setState(() => _pressed = v),
        borderRadius: radius,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedScale(
              duration: duration,
              curve: Curves.easeOutCubic,
              scale: _pressed ? 0.975 : 1,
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
                  aspectRatio: _AdaptiveContentGrid._posterAspectRatio,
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
                          scale: highlighted ? 1.045 : 1,
                          child: ContentPosterImage(
                            url: item.posterUrl,
                            decode: item.posterDecode,
                            headers: item.headers,
                          ),
                        ),
                        if (item.remarks != null || item.score != null)
                          const Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 54,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [
                                    Color(0xB8000000),
                                    Color(0x00000000),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (item.remarks != null && item.remarks!.isNotEmpty)
                          Positioned(
                            left: 8,
                            top: 8,
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 120),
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
                                item.remarks!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                        if (item.score != null && item.score!.isNotEmpty)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xC80D0D12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    CupertinoIcons.star_fill,
                                    size: 10,
                                    color: DesignSystem.accent400,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    item.score!,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      height: 1.15,
                                    ),
                                  ),
                                ],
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
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              meta.isNotEmpty ? meta : (item.remarks ?? ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
