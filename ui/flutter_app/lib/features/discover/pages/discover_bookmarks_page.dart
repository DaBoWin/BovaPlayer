import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/tmdb_media_item.dart';
import '../services/discover_follow_series_service.dart';
import '../services/discover_library_resolver_service.dart';
import '../widgets/discover_bookmark_button.dart';
import '../widgets/discover_matched_source_strip.dart';
import '../widgets/discover_poster_card.dart';
import '../widgets/discover_empty_state.dart';

class DiscoverBookmarksPage extends StatefulWidget {
  const DiscoverBookmarksPage({
    super.key,
    this.embedded = false,
    required this.bookmarksListenable,
    required this.followStatesListenable,
    required this.imageBuilder,
    required this.onExploreItem,
    required this.resolveLibraryMatches,
    required this.onQuickPlayMatch,
    required this.onToggleBookmark,
    required this.onToggleFollowSeries,
    required this.canFollowItem,
    required this.isBookmarked,
  });

  final bool embedded;
  final ValueNotifier<List<TmdbMediaItem>> bookmarksListenable;
  final ValueNotifier<Map<String, DiscoverFollowSeriesState>>
      followStatesListenable;
  final String Function(String? path, {String size}) imageBuilder;
  final Future<void> Function(TmdbMediaItem item) onExploreItem;
  final Future<List<DiscoverLibraryMatch>> Function(TmdbMediaItem item)
      resolveLibraryMatches;
  final Future<void> Function(TmdbMediaItem item, DiscoverLibraryMatch match)
      onQuickPlayMatch;
  final Future<void> Function(TmdbMediaItem item) onToggleBookmark;
  final Future<void> Function(TmdbMediaItem item) onToggleFollowSeries;
  final bool Function(TmdbMediaItem item, [List<DiscoverLibraryMatch>? matches])
      canFollowItem;
  final bool Function(TmdbMediaItem item) isBookmarked;

  @override
  State<DiscoverBookmarksPage> createState() => _DiscoverBookmarksPageState();
}

class _DiscoverBookmarksPageState extends State<DiscoverBookmarksPage> {
  /// One focus node per tappable follow chip, so keyboard focus lands on the
  /// exact chip the user sees and the semantics node owns the toggle action.
  final Map<String, FocusNode> _followFocusNodes = <String, FocusNode>{};

  FocusNode _focusNodeFor(String key) {
    return _followFocusNodes.putIfAbsent(
      key,
      () => FocusNode(debugLabel: 'discover-follow-$key'),
    );
  }

  @override
  void dispose() {
    for (final node in _followFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<Widget> _buildQuickPlayButtons(TmdbMediaItem item) {
    return [
      FutureBuilder<List<DiscoverLibraryMatch>>(
        future: widget.resolveLibraryMatches(item),
        builder: (context, snapshot) {
          final matches = snapshot.data ?? const <DiscoverLibraryMatch>[];
          if (matches.isEmpty) return const SizedBox.shrink();

          return DiscoverMatchedSourceStrip(
            matches: matches,
            chipMaxWidth: 208,
            onTap: (match) => widget.onQuickPlayMatch(item, match),
          );
        },
      ),
    ];
  }

  String _itemKey(TmdbMediaItem item) => '${item.mediaType}-${item.id}';

  Widget _buildFollowChip(
    BuildContext context,
    TmdbMediaItem item,
    DiscoverFollowSeriesState? state,
  ) {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isFollowing = state?.isFollowing == true;
    final hasUpdates = isFollowing && state!.hasNewEpisodes;
    final itemKey = _itemKey(item);
    final focusNode = _focusNodeFor(itemKey);

    final label = !isFollowing
        ? l.followSeriesStart
        : hasUpdates
            ? l.followSeriesUpdated
            : l.followSeriesActive;
    final semanticLabel = isFollowing
        ? '${l.followSeriesActive} · ${hasUpdates ? l.followSeriesUpdated : l.followSeriesCancel}'
        : l.followSeriesStart;

    final background = !isFollowing
        ? (isDark
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.92)
            : Colors.white.withValues(alpha: 0.94))
        : hasUpdates
            ? scheme.primary
            : (isDark
                ? scheme.surfaceContainerHighest.withValues(alpha: 0.96)
                : Colors.white.withValues(alpha: 0.96));
    final foreground = !isFollowing
        ? scheme.onSurface
        : hasUpdates
            ? scheme.onPrimary
            : scheme.onSurface;
    final borderColor = !isFollowing || !hasUpdates
        ? scheme.onSurface.withValues(alpha: isDark ? 0.16 : 0.10)
        : Colors.transparent;
    final icon = !isFollowing
        ? CupertinoIcons.bell
        : hasUpdates
            ? CupertinoIcons.sparkles
            : CupertinoIcons.bell_fill;

    void toggle() => widget.onToggleFollowSeries(item);

    return Semantics(
      key: ValueKey('discover-follow-chip-$itemKey'),
      container: true,
      button: true,
      toggled: isFollowing,
      label: semanticLabel,
      hint: isFollowing ? l.followSeriesCancel : null,
      excludeSemantics: true,
      onTap: toggle,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('discover-follow-toggle-$itemKey'),
          focusNode: focusNode,
          focusColor: scheme.primary.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
          onTap: toggle,
          child: AnimatedContainer(
            duration: DesignSystem.motion(context),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(
              minHeight: DesignSystem.touchTargetMin,
              minWidth: DesignSystem.touchTargetMin,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              border: Border.all(color: borderColor),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.10),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: foreground),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: DesignSystem.textXs,
                      fontWeight: DesignSystem.weightSemibold,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFollowOverlay(
    BuildContext context,
    TmdbMediaItem item,
    DiscoverFollowSeriesState? state,
  ) {
    return FutureBuilder<List<DiscoverLibraryMatch>>(
      future: widget.resolveLibraryMatches(item),
      builder: (context, snapshot) {
        final matches = snapshot.data ?? const <DiscoverLibraryMatch>[];
        final canFollow = widget.canFollowItem(item, matches);
        if (item.mediaType != 'tv' ||
            (!canFollow && !(state?.isFollowing ?? false))) {
          return const SizedBox.shrink();
        }

        return _buildFollowChip(context, item, state);
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<TmdbMediaItem> bookmarks,
    Map<String, DiscoverFollowSeriesState> followStates,
  ) {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;

    if (bookmarks.isEmpty) {
      return DiscoverEmptyState(
        icon: CupertinoIcons.bookmark,
        title: l.discoverNoBookmarks,
        subtitle: l.discoverNoBookmarksHint,
      );
    }

    final inset = MediaQuery.sizeOf(context).width < 680 ? 16.0 : 28.0;
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(inset, 20, inset, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.discoverBookmarkCount(bookmarks.length),
                  style: TextStyle(
                    fontSize: DesignSystem.textBase,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (followStates.values
                    .any((state) => state.hasNewEpisodes)) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.new_releases_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            l.discoverBookmarksSortedByUpdates,
                            style: TextStyle(
                              fontSize: DesignSystem.textSm,
                              fontWeight: DesignSystem.weightMedium,
                              color: scheme.primary,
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
        SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, 8, inset, 28),
          sliver: DiscoverPosterGrid(
            itemCount: bookmarks.length,
            itemBuilder: (context, index) {
              final item = bookmarks[index];
              final itemKey = _itemKey(item);
              final followState = followStates[itemKey];
              return DiscoverPosterCard(
                key: ValueKey('discover-bookmark-$itemKey'),
                item: item,
                onTap: () => widget.onExploreItem(item),
                posterUrl: widget.imageBuilder(item.posterPath, size: 'w500'),
                overlayAction: DiscoverBookmarkButton(
                  key: ValueKey('discover-bookmark-remove-$itemKey'),
                  isActive: widget.isBookmarked(item),
                  onTap: () => widget.onToggleBookmark(item),
                ),
                overlayBadge: _buildFollowOverlay(context, item, followState),
                quickPlayButtons: _buildQuickPlayButtons(item),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;

    return ValueListenableBuilder<List<TmdbMediaItem>>(
      valueListenable: widget.bookmarksListenable,
      builder: (context, bookmarks, _) {
        return ValueListenableBuilder<Map<String, DiscoverFollowSeriesState>>(
          valueListenable: widget.followStatesListenable,
          builder: (context, followStates, __) {
            if (widget.embedded) {
              return ColoredBox(
                color: bg,
                child: _buildBody(context, bookmarks, followStates),
              );
            }

            return Scaffold(
              backgroundColor: bg,
              appBar: AppBar(
                backgroundColor: bg,
                title: Text(S.of(context).actionBookmarks,
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              body: SafeArea(
                  top: false,
                  child: _buildBody(context, bookmarks, followStates)),
            );
          },
        );
      },
    );
  }
}
