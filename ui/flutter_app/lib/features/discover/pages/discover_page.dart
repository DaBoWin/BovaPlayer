import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/config/env_config.dart';
import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/pages/settings_page.dart';
import '../controllers/discover_controller.dart';
import '../models/discover_feed.dart';
import '../models/discover_section.dart';
import '../models/tmdb_media_item.dart';
import '../widgets/discover_bookmark_button.dart';
import '../widgets/discover_empty_state.dart';
import '../widgets/discover_featured_hero.dart';
import '../widgets/discover_latency_indicator.dart';
import '../widgets/discover_matched_source_strip.dart';
import '../widgets/discover_poster_card.dart';
import '../services/discover_library_resolver_service.dart';
import '../services/tmdb_credentials.dart';
import '../services/tmdb_service.dart';
import '../widgets/discover_section_row.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.feed,
    required this.tmdbService,
    this.onExploreItem,
    this.resolveLibraryMatches,
    this.onQuickPlayMatch,
    this.onSaveItem,
    this.isBookmarked,
    this.bookmarkListenable,
    this.onOpenSettings,
    this.onOpenPlayer,
  });

  final DiscoverFeed feed;
  final TmdbService tmdbService;
  final Future<void> Function(TmdbMediaItem item)? onExploreItem;
  final Future<List<DiscoverLibraryMatch>> Function(TmdbMediaItem item)?
      resolveLibraryMatches;
  final Future<void> Function(
    TmdbMediaItem item,
    DiscoverLibraryMatch match,
  )? onQuickPlayMatch;
  final Future<void> Function(TmdbMediaItem item)? onSaveItem;
  final bool Function(TmdbMediaItem item)? isBookmarked;
  final Listenable? bookmarkListenable;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenPlayer;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  late DiscoverController _controller;
  String? _lastLocaleCode;
  String? _lastTmdbLanguage;

  @override
  void initState() {
    super.initState();
    _lastTmdbLanguage = EnvConfig.tmdbLanguage;
    _controller = DiscoverController(service: widget.tmdbService);
    _controller.load(widget.feed, force: true);
    // 用户在设置页保存/清除凭证后，用新凭证重建服务再拉一次。
    TmdbCredentials.revision.addListener(_handleCredentialChange);
  }

  void _handleCredentialChange() {
    if (!mounted) return;
    _controller.dispose();
    _controller = DiscoverController(service: widget.tmdbService);
    _controller.load(widget.feed, force: true);
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant DiscoverPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.feed != widget.feed) {
      _controller.load(widget.feed, force: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final localeCode = Localizations.localeOf(context).languageCode;
    final tmdbLang = EnvConfig.tmdbLanguage;
    if ((_lastLocaleCode != null && _lastLocaleCode != localeCode) ||
        (_lastTmdbLanguage != null && _lastTmdbLanguage != tmdbLang)) {
      _controller.load(widget.feed, force: true);
    }
    _lastLocaleCode = localeCode;
    _lastTmdbLanguage = tmdbLang;
  }

  @override
  void dispose() {
    TmdbCredentials.revision.removeListener(_handleCredentialChange);
    _controller.dispose();
    super.dispose();
  }

  String _itemKey(TmdbMediaItem item) => '${item.mediaType}-${item.id}';

  List<Widget> _buildQuickPlayButtons(TmdbMediaItem item) {
    final resolver = widget.resolveLibraryMatches;
    final onQuickPlayMatch = widget.onQuickPlayMatch;
    if (resolver == null || onQuickPlayMatch == null) {
      return const [];
    }

    return [
      FutureBuilder<List<DiscoverLibraryMatch>>(
        future: resolver(item),
        builder: (context, snapshot) {
          final matches = snapshot.data ?? const <DiscoverLibraryMatch>[];
          if (matches.isEmpty) {
            return const SizedBox.shrink();
          }

          return DiscoverMatchedSourceStrip(
            matches: matches,
            onTap: (match) => onQuickPlayMatch(item, match),
          );
        },
      ),
    ];
  }

  List<Widget> _buildHeroQuickPlayButtons(TmdbMediaItem item) {
    final resolver = widget.resolveLibraryMatches;
    final onQuickPlayMatch = widget.onQuickPlayMatch;
    if (resolver == null || onQuickPlayMatch == null) {
      return const [];
    }

    return [
      FutureBuilder<List<DiscoverLibraryMatch>>(
        future: resolver(item),
        builder: (context, snapshot) {
          final matches = snapshot.data ?? const <DiscoverLibraryMatch>[];
          if (matches.isEmpty) {
            return const SizedBox.shrink();
          }

          final visibleMatches = matches.take(3).toList(growable: false);
          final hiddenCount = matches.length > 3 ? matches.length - 3 : 0;
          final l = S.of(context);
          final scheme = Theme.of(context).colorScheme;
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final pillBg = isDark
              ? Color.alphaBlend(
                  scheme.onSurface.withValues(alpha: 0.10),
                  scheme.surfaceContainerHighest,
                )
              : Colors.white.withValues(alpha: 0.96);
          final pillBorder = isDark
              ? scheme.onSurface.withValues(alpha: 0.24)
              : scheme.onSurface.withValues(alpha: 0.08);

          return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final match in visibleMatches)
                    _QuickPlayButton(
                      key: ValueKey('${_itemKey(item)}-${match.source.id}'),
                      label: match.source.name,
                      latencyMs: match.responseTimeMs,
                      onTap: () => onQuickPlayMatch(item, match),
                    ),
                  if (hiddenCount > 0)
                    PopupMenuButton<DiscoverLibraryMatch>(
                      tooltip: l.discoverExpandSources(hiddenCount),
                      onSelected: (match) => onQuickPlayMatch(item, match),
                      color: scheme.surfaceContainerHigh,
                      elevation: 10,
                      offset: const Offset(0, 8),
                      constraints: const BoxConstraints(
                        minWidth: 220,
                        maxWidth: 260,
                        maxHeight: 280,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: scheme.outlineVariant,
                        ),
                      ),
                      padding: EdgeInsets.zero,
                      itemBuilder: (context) => [
                        for (final match in matches.skip(3))
                          PopupMenuItem<DiscoverLibraryMatch>(
                            value: match,
                            height: 44,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.play_circle_fill_rounded,
                                  size: 15,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    match.source.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: DesignSystem.textSm,
                                      fontWeight: DesignSystem.weightSemibold,
                                      color: scheme.onSurface,
                                      letterSpacing: 0,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                DiscoverLatencyIndicator(
                                  latencyMs: match.responseTimeMs,
                                  compact: true,
                                ),
                              ],
                            ),
                          ),
                      ],
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius:
                              BorderRadius.circular(DesignSystem.radiusFull),
                          border: Border.all(
                            color: pillBorder,
                          ),
                        ),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            '+$hiddenCount',
                            style: TextStyle(
                              fontSize: DesignSystem.textSm,
                              fontWeight: DesignSystem.weightSemibold,
                              color: scheme.onSurface,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ));
        },
      ),
    ];
  }

  Widget? _buildBookmarkOverlay(TmdbMediaItem item) {
    final onSaveItem = widget.onSaveItem;
    final isBookmarked = widget.isBookmarked;
    if (onSaveItem == null || isBookmarked == null) {
      return null;
    }

    return DiscoverBookmarkButton(
      isActive: isBookmarked(item),
      onTap: () => onSaveItem(item),
    );
  }

  Future<void> _handleItemTap(TmdbMediaItem item) async {
    final handler = widget.onExploreItem;
    if (handler != null) {
      await handler(item);
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Selected: ${item.title}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = DesignSystem.isMobile(context);
    final animation = widget.bookmarkListenable == null
        ? _controller
        : Listenable.merge([_controller, widget.bookmarkListenable!]);

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final l = S.of(context);
        if (!_controller.isConfigured) {
          final title = switch (widget.feed) {
            DiscoverFeed.home => l.mobileNavDiscover,
            DiscoverFeed.movies => l.navMovies,
            DiscoverFeed.shows => l.navShows,
          };
          return SafeArea(
            top: false,
            child: DiscoverEmptyState(
              tone: DiscoverEmptyTone.welcome,
              icon: CupertinoIcons.film,
              title: l.discoverTmdbCredentials(title),
              subtitle: l.discoverTmdbCredentialsHint,
              actionKey: const ValueKey('discover-configure-tmdb'),
              actionLabel: l.discoverConfigureTmdb,
              actionIcon: CupertinoIcons.gear_alt,
              secondaryKey: const ValueKey('discover-open-player'),
              secondaryLabel: l.discoverOpenPlayer,
              secondaryIcon: CupertinoIcons.play_circle,
              onSecondary: widget.onOpenPlayer,
              onAction: widget.onOpenSettings ??
                  () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SettingsPage()),
                      ),
            ),
          );
        }

        if (_controller.isLoading && _controller.payload == null) {
          return const Center(
            child: CupertinoActivityIndicator(radius: 13),
          );
        }

        if (_controller.errorMessage != null && _controller.payload == null) {
          return SafeArea(
            top: false,
            child: DiscoverEmptyState(
              tone: DiscoverEmptyTone.error,
              icon: CupertinoIcons.wifi_slash,
              title: l.discoverUnableToLoad,
              subtitle: l.settingsTmdbTestNetworkError,
              actionLabel: l.discoverTryAgain,
              actionIcon: CupertinoIcons.arrow_clockwise,
              onAction: _controller.refresh,
            ),
          );
        }

        final payload = _controller.payload ??
            const DiscoverPayload(featured: null, wallItems: [], sections: []);
        final hasContent = payload.featured != null ||
            payload.wallItems.isNotEmpty ||
            payload.sections.any((section) => section.items.isNotEmpty);

        if (!hasContent) {
          return RefreshIndicator(
            color: Theme.of(context).colorScheme.primary,
            onRefresh: _controller.refresh,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics()),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: DiscoverEmptyState(
                    icon: CupertinoIcons.film,
                    title: l.discoverNoResults,
                    subtitle: l.discoverNoResultsHint,
                    actionLabel: l.discoverTryAgain,
                    actionIcon: CupertinoIcons.arrow_clockwise,
                    onAction: _controller.refresh,
                  ),
                ),
              ),
            ),
          );
        }

        return RefreshIndicator(
          color: Theme.of(context).colorScheme.primary,
          onRefresh: _controller.refresh,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth >= 1200
                  ? 36.0
                  : constraints.maxWidth >= 768
                      ? 24.0
                      : 16.0;
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics()),
                slivers: [
                  if (payload.featured case final TmdbMediaItem featured)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(horizontalPadding,
                          isMobile ? 16 : 20, horizontalPadding, 26),
                      sliver: SliverToBoxAdapter(
                        child: DiscoverFeaturedHero(
                          item: featured,
                          backdropUrl: _controller
                              .imageUrl(featured.backdropPath, size: 'w1280'),
                          compactLayout: isMobile,
                          onPrimaryAction: () => _handleItemTap(featured),
                          onSecondaryAction: widget.onSaveItem == null
                              ? null
                              : () => widget.onSaveItem!(featured),
                          secondaryActive:
                              widget.isBookmarked?.call(featured) ?? false,
                          quickPlayButtons:
                              _buildHeroQuickPlayButtons(featured),
                        ),
                      ),
                    ),
                  if (payload.featured == null)
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  if (payload.wallItems.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPadding, 0, horizontalPadding, 16),
                      sliver: SliverToBoxAdapter(
                        child: DiscoverSectionHeading(
                          title: S.of(context).discoverHotWall,
                          subtitle: S.of(context).discoverHotWallSubtitle,
                        ),
                      ),
                    ),
                  if (payload.wallItems.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPadding, 0, horizontalPadding, 36),
                      sliver: DiscoverPosterGrid(
                        itemCount: payload.wallItems.length,
                        hasQuickPlay: widget.resolveLibraryMatches != null &&
                            widget.onQuickPlayMatch != null,
                        itemBuilder: (context, index) {
                          final item = payload.wallItems[index];
                          return DiscoverPosterCard(
                            item: item,
                            posterUrl: _controller.imageUrl(item.posterPath,
                                size: 'w500'),
                            onTap: () => _handleItemTap(item),
                            quickPlayButtons: _buildQuickPlayButtons(item),
                            overlayAction: _buildBookmarkOverlay(item),
                          );
                        },
                      ),
                    ),
                  for (final section in payload.sections)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                          horizontalPadding, 0, horizontalPadding, 28),
                      sliver: SliverToBoxAdapter(
                        child: DiscoverSectionRow(
                          section: section,
                          imageBuilder: _controller.imageUrl,
                          onItemTap: _handleItemTap,
                          quickPlayBuilder:
                              widget.resolveLibraryMatches == null ||
                                      widget.onQuickPlayMatch == null
                                  ? null
                                  : _buildQuickPlayButtons,
                          overlayActionBuilder: _buildBookmarkOverlay,
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                        height: DesignSystem.isDesktop(context)
                            ? 36
                            : MediaQuery.paddingOf(context).bottom + 24),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _QuickPlayButton extends StatefulWidget {
  const _QuickPlayButton({
    super.key,
    required this.label,
    required this.onTap,
    this.latencyMs,
  });

  final String label;
  final int? latencyMs;
  final Future<void> Function() onTap;

  @override
  State<_QuickPlayButton> createState() => _QuickPlayButtonState();
}

class _QuickPlayButtonState extends State<_QuickPlayButton> {
  bool _isHovered = false;
  bool _isCoolingDown = false;

  Future<void> _handleTap() async {
    if (_isCoolingDown) return;
    setState(() => _isCoolingDown = true);
    try {
      await widget.onTap();
    } finally {
      if (mounted) {
        Future<void>.delayed(const Duration(milliseconds: 1200), () {
          if (!mounted) return;
          setState(() => _isCoolingDown = false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chipBg = _isCoolingDown
        ? (isDark
            ? Color.alphaBlend(
                scheme.onSurface.withValues(alpha: 0.06),
                scheme.surfaceContainerHighest,
              )
            : scheme.surfaceContainerHighest.withValues(alpha: 0.92))
        : (isDark
            ? Color.alphaBlend(
                scheme.onSurface.withValues(alpha: 0.10),
                scheme.surfaceContainerHighest,
              )
            : Colors.white.withValues(alpha: 0.96));
    final borderColor = isDark
        ? scheme.onSurface.withValues(alpha: 0.24)
        : scheme.onSurface.withValues(alpha: 0.08);
    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.20)
        : scheme.onSurface.withValues(alpha: 0.12);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Opacity(
        opacity: _isCoolingDown ? 0.68 : 1,
        child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: _isCoolingDown ? null : _handleTap,
              child: AnimatedContainer(
                duration: DesignSystem.motion(context),
                curve: DesignSystem.easeOutQuart,
                transform: Matrix4.identity()
                  ..translateByDouble(
                    0.0,
                    _isHovered && !_isCoolingDown ? -2.0 : 0.0,
                    0.0,
                    1.0,
                  ),
                constraints: const BoxConstraints(
                  maxWidth: 240,
                  minHeight: 44,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  border: Border.all(color: borderColor),
                  boxShadow: _isHovered && !_isCoolingDown
                      ? [
                          BoxShadow(
                            color: shadowColor,
                            blurRadius: 18,
                            offset: const Offset(0, 10),
                          ),
                        ]
                      : const [],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.play_circle_fill_rounded,
                      size: 16,
                      color: _isCoolingDown
                          ? scheme.onSurface.withValues(alpha: 0.52)
                          : accent,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                        child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    )),
                    const SizedBox(width: 8),
                    DiscoverLatencyIndicator(latencyMs: widget.latencyMs),
                  ],
                ),
              ),
            )),
      ),
    );
  }
}
