import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_card.dart';
import '../../../player/playback_router.dart';
import '../../../player_window/desktop_player_window.dart';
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
  });

  final ContentSource source;
  final VoidCallback? onOpenSourceSettings;

  @override
  State<ContentSourceHomeView> createState() => _ContentSourceHomeViewState();
}

class _ContentSourceHomeViewState extends State<ContentSourceHomeView> {
  final _client = ContentSourceClient();
  final _searchController = TextEditingController();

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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = DesignSystem.isMobile(context);

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                isMobile ? 16 : 24,
                8,
                isMobile ? 16 : 24,
                12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: '在「${widget.source.name}」中搜索影片或频道...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_searchController.text.isNotEmpty ||
                                    _activeQuery.isNotEmpty)
                                  IconButton(
                                    tooltip: '清空搜索',
                                    icon: const Icon(Icons.close_rounded,
                                        size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _activeQuery = '');
                                      _load(reset: true);
                                    },
                                  ),
                                IconButton(
                                  tooltip: '搜索',
                                  icon: const Icon(Icons.arrow_forward_rounded,
                                      size: 18),
                                  onPressed: () {
                                    setState(() => _activeQuery =
                                        _searchController.text.trim());
                                    _load(reset: true);
                                  },
                                ),
                              ],
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                DesignSystem.radiusFull,
                              ),
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (value) {
                            setState(() => _activeQuery = value.trim());
                            _load(reset: true);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: '刷新当前源',
                        onPressed: () {
                          setState(() =>
                              _activeQuery = _searchController.text.trim());
                          _load(reset: true);
                        },
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  if (_categories.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('全部 / 默认'),
                            selected: _selectedCategory == null,
                            onSelected: (_) {
                              setState(() {
                                _selectedCategory = null;
                                _activeQuery = '';
                                _searchController.clear();
                              });
                              _load(reset: true);
                            },
                          ),
                          ..._categories.map(
                            (cat) => Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: ChoiceChip(
                                label: Text(cat.name),
                                selected: _selectedCategory?.id == cat.id,
                                onSelected: (_) {
                                  setState(() {
                                    _selectedCategory = cat;
                                    _activeQuery = '';
                                    _searchController.clear();
                                  });
                                  _load(reset: true);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_isLoading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_errorMessage != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: BovaCard(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 38,
                          color: scheme.error,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '加载「${widget.source.name}」失败',
                          style: TextStyle(
                            fontSize: DesignSystem.textLg,
                            fontWeight: DesignSystem.weightSemibold,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: DesignSystem.textSm,
                            color: scheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          children: [
                            FilledButton(
                              onPressed: () => _load(reset: true),
                              child: const Text('重试'),
                            ),
                            if (widget.onOpenSourceSettings != null)
                              OutlinedButton(
                                onPressed: widget.onOpenSourceSettings,
                                child: const Text('管理内容源'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else if (_items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  '该分类或搜索条件下暂无内容',
                  style: TextStyle(
                    color: scheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
            )
          else ...[
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 24),
              sliver: SliverGrid(
                gridDelegate: _ResponsiveContentGridDelegate(
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 16,
                  childAspectRatio: widget.source.type == ContentSourceType.m3u
                      ? 1.15
                      : 0.63,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final item = _items[index];
                    return _ContentGridCard(
                      item: item,
                      onTap: () => _onItemTap(item),
                    );
                  },
                  childCount: _items.length,
                ),
              ),
            ),
            if (_hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: _isLoadingMore ? null : () => _load(reset: false),
                      child: _isLoadingMore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('加载更多'),
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(height: isMobile ? 116 : 36),
            ),
          ],
        ],
      ),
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final item = widget.item;
    final isLive = item.sourceType == ContentSourceType.m3u;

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
            ..translateByDouble(0.0, _hovered ? -5.0 : 0.0, 0.0, 1.0),
          child: isLive
              ? BovaCard(
                  padding: const EdgeInsets.all(DesignSystem.space3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (item.posterUrl != null &&
                          item.posterUrl!.startsWith('http'))
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Image.network(
                              item.posterUrl!,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.live_tv_rounded,
                                size: 32,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        )
                      else
                        Expanded(
                          child: Icon(
                            Icons.live_tv_rounded,
                            size: 32,
                            color: scheme.primary,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: DesignSystem.textSm,
                          fontWeight: DesignSystem.weightSemibold,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (item.remarks != null)
                        Text(
                          item.remarks!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusLg),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ContentPosterImage(
                              url: item.posterUrl,
                              decode: item.posterDecode,
                              headers: item.headers,
                            ),
                            if (item.remarks != null)
                              Positioned(
                                left: 6,
                                top: 6,
                                child: Container(
                                  constraints:
                                      const BoxConstraints(maxWidth: 110),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.68),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    item.remarks!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            if (item.score != null)
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '★ ${item.score}',
                                    style: const TextStyle(
                                      color: Colors.amberAccent,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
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
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: DesignSystem.textSm,
                        fontWeight: DesignSystem.weightMedium,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (item.year != null || item.categoryName != null)
                      Text(
                        [
                          if (item.year != null) item.year!,
                          if (item.categoryName != null) item.categoryName!,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ResponsiveContentGridDelegate extends SliverGridDelegate {
  const _ResponsiveContentGridDelegate({
    required this.crossAxisSpacing,
    required this.mainAxisSpacing,
    required this.childAspectRatio,
  });

  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final double childAspectRatio;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final crossAxisCount = width >= 1200
        ? 6
        : width >= 920
            ? 5
            : width >= 640
                ? 4
                : width >= 430
                    ? 3
                    : 2;
    final usableCrossAxisExtent =
        (width - crossAxisSpacing * (crossAxisCount - 1)).clamp(0.0, width);
    final childCrossAxisExtent = usableCrossAxisExtent / crossAxisCount;
    final childMainAxisExtent = childCrossAxisExtent / childAspectRatio;
    return SliverGridRegularTileLayout(
      crossAxisCount: crossAxisCount,
      mainAxisStride: childMainAxisExtent + mainAxisSpacing,
      crossAxisStride: childCrossAxisExtent + crossAxisSpacing,
      childMainAxisExtent: childMainAxisExtent,
      childCrossAxisExtent: childCrossAxisExtent,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(covariant _ResponsiveContentGridDelegate oldDelegate) {
    return oldDelegate.crossAxisSpacing != crossAxisSpacing ||
        oldDelegate.mainAxisSpacing != mainAxisSpacing ||
        oldDelegate.childAspectRatio != childAspectRatio;
  }
}
