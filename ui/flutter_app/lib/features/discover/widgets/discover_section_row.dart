import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/discover_section.dart';
import '../models/tmdb_media_item.dart';
import 'discover_poster_card.dart';

String _resolveKey(BuildContext context, String key) {
  final l10n = S.of(context);
  switch (key) {
    case 'discoverTrendingNow':
      return l10n.discoverTrendingNow;
    case 'discoverTrendingNowSub':
      return l10n.discoverTrendingNowSub;
    case 'discoverPopularMovies':
      return l10n.discoverPopularMovies;
    case 'discoverPopularMoviesSub':
      return l10n.discoverPopularMoviesSub;
    case 'discoverPopularTV':
      return l10n.discoverPopularTV;
    case 'discoverPopularTVSub':
      return l10n.discoverPopularTVSub;
    case 'discoverTrendingMovies':
      return l10n.discoverTrendingMovies;
    case 'discoverTrendingMoviesSub':
      return l10n.discoverTrendingMoviesSub;
    case 'discoverNowPlaying':
      return l10n.discoverNowPlaying;
    case 'discoverNowPlayingSub':
      return l10n.discoverNowPlayingSub;
    case 'discoverMovies':
      return l10n.discoverMovies;
    case 'discoverMoviesSub':
      return l10n.discoverMoviesSub;
    case 'discoverTrendingShows':
      return l10n.discoverTrendingShows;
    case 'discoverTrendingShowsSub':
      return l10n.discoverTrendingShowsSub;
    case 'discoverPopularTVShows':
      return l10n.discoverPopularTVShows;
    case 'discoverPopularTVShowsSub':
      return l10n.discoverPopularTVShowsSub;
    case 'discoverTV':
      return l10n.discoverTV;
    case 'discoverTVSub':
      return l10n.discoverTVSub;
    default:
      return key;
  }
}

class DiscoverSectionRow extends StatefulWidget {
  const DiscoverSectionRow({
    super.key,
    required this.section,
    required this.imageBuilder,
    this.onItemTap,
    this.quickPlayBuilder,
    this.overlayActionBuilder,
  });

  final DiscoverSection section;
  final String Function(String? path, {String size}) imageBuilder;
  final void Function(TmdbMediaItem item)? onItemTap;
  final List<Widget> Function(TmdbMediaItem item)? quickPlayBuilder;
  final Widget? Function(TmdbMediaItem item)? overlayActionBuilder;

  @override
  State<DiscoverSectionRow> createState() => _DiscoverSectionRowState();
}

class _DiscoverSectionRowState extends State<DiscoverSectionRow> {
  final ScrollController _scrollController = ScrollController();
  bool _canScrollLeft = false;
  bool _canScrollRight = true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollState());
  }

  @override
  void didUpdateWidget(covariant DiscoverSectionRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section.items.length != widget.section.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollState());
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleScroll() => _syncScrollState();

  void _syncScrollState() {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    final canScroll = position.maxScrollExtent > 0;
    final canLeft = canScroll && position.pixels > 4;
    final canRight =
        canScroll && position.pixels < position.maxScrollExtent - 4;

    if (canLeft != _canScrollLeft || canRight != _canScrollRight) {
      setState(() {
        _canScrollLeft = canLeft;
        _canScrollRight = canRight;
      });
    }
  }

  Future<void> _scrollBy(double offset) async {
    if (!_scrollController.hasClients) return;
    final target = (_scrollController.offset + offset).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(target);
      return;
    }
    await _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 700;
        final cardWidth = isMobile
            ? (constraints.maxWidth * 0.42).clamp(132.0, 170.0)
            : (constraints.maxWidth / 6).clamp(156.0, 204.0);
        final gap = isMobile ? 12.0 : 18.0;
        final rowHeight = DiscoverPosterCard.extent(context, cardWidth,
            hasQuickPlay: widget.quickPlayBuilder != null);
        final scrollStep = (cardWidth + gap) * 3;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: DiscoverSectionHeading(
                    title: _resolveKey(context, widget.section.titleKey),
                    subtitle: _resolveKey(context, widget.section.subtitleKey),
                  ),
                ),
                if (!isMobile)
                  _ScrollArrowGroup(
                    canScrollLeft: _canScrollLeft,
                    canScrollRight: _canScrollRight,
                    onScrollLeft: () => _scrollBy(-scrollStep),
                    onScrollRight: () => _scrollBy(scrollStep),
                  ),
              ],
            ),
            const SizedBox(height: DesignSystem.space4),
            SizedBox(
              height: rowHeight,
              child: ListView.separated(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: widget.section.items.length,
                separatorBuilder: (_, __) => SizedBox(width: gap),
                itemBuilder: (context, index) {
                  final item = widget.section.items[index];
                  return SizedBox(
                    width: cardWidth,
                    child: DiscoverPosterCard(
                      item: item,
                      posterUrl:
                          widget.imageBuilder(item.posterPath, size: 'w500'),
                      width: cardWidth,
                      onTap: widget.onItemTap == null
                          ? null
                          : () => widget.onItemTap!(item),
                      quickPlayButtons:
                          widget.quickPlayBuilder?.call(item) ?? const [],
                      overlayAction: widget.overlayActionBuilder?.call(item),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ScrollArrowGroup extends StatelessWidget {
  const _ScrollArrowGroup({
    required this.canScrollLeft,
    required this.canScrollRight,
    required this.onScrollLeft,
    required this.onScrollRight,
  });

  final bool canScrollLeft;
  final bool canScrollRight;
  final VoidCallback onScrollLeft;
  final VoidCallback onScrollRight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = MaterialLocalizations.of(context);
    final style = IconButton.styleFrom(
      iconSize: 16,
      backgroundColor: scheme.onSurface.withValues(alpha: 0.07),
      foregroundColor: scheme.onSurface,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l.previousPageTooltip,
          style: style,
          icon: const Icon(CupertinoIcons.chevron_left),
          onPressed: canScrollLeft ? onScrollLeft : null,
        ),
        const SizedBox(width: 6),
        IconButton(
          tooltip: l.nextPageTooltip,
          style: style,
          icon: const Icon(CupertinoIcons.chevron_right),
          onPressed: canScrollRight ? onScrollRight : null,
        ),
      ],
    );
  }
}

class DiscoverSectionHeading extends StatelessWidget {
  const DiscoverSectionHeading(
      {super.key, required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.headlineMedium)),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(subtitle, style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}
