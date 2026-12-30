import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons, CupertinoSearchTextField;
import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../controllers/discover_search_controller.dart';
import '../models/tmdb_media_item.dart';
import '../services/discover_library_resolver_service.dart';
import '../services/tmdb_credentials.dart';
import '../services/tmdb_service.dart';
import '../widgets/discover_bookmark_button.dart';
import '../widgets/discover_empty_state.dart';
import '../widgets/discover_matched_source_strip.dart';
import '../widgets/discover_poster_card.dart';

class DiscoverSearchPage extends StatefulWidget {
  const DiscoverSearchPage({
    super.key,
    this.embedded = false,
    required this.tmdbService,
    required this.onExploreItem,
    required this.resolveLibraryMatches,
    required this.onQuickPlayMatch,
    required this.onToggleBookmark,
    required this.isBookmarked,
    this.bookmarkListenable,
    this.onOpenSettings,
  });

  final bool embedded;
  final TmdbService tmdbService;
  final Future<void> Function(TmdbMediaItem item) onExploreItem;
  final Future<List<DiscoverLibraryMatch>> Function(TmdbMediaItem item)
      resolveLibraryMatches;
  final Future<void> Function(TmdbMediaItem item, DiscoverLibraryMatch match)
      onQuickPlayMatch;
  final Future<void> Function(TmdbMediaItem item) onToggleBookmark;
  final bool Function(TmdbMediaItem item) isBookmarked;
  final Listenable? bookmarkListenable;
  final VoidCallback? onOpenSettings;

  @override
  State<DiscoverSearchPage> createState() => _DiscoverSearchPageState();
}

class _DiscoverSearchPageState extends State<DiscoverSearchPage> {
  late DiscoverSearchController _controller;
  late final TextEditingController _textController;

  @override
  void initState() {
    super.initState();
    _controller = DiscoverSearchController(service: widget.tmdbService);
    _textController = TextEditingController();
    _textController.addListener(_handleTextChanged);
    TmdbCredentials.revision.addListener(_handleCredentialChange);
  }

  void _handleTextChanged() {
    if (!mounted) return;
    final value = _textController.text;
    final trimmed = value.trim();
    // The controller trims its query, so a trailing space would otherwise be
    // treated as a new query and restart the debounce before the user stops.
    if (trimmed == _controller.query) return;
    if (trimmed.isEmpty) {
      _controller.updateQuery('');
      return;
    }
    _controller.updateQuery(value);
  }

  void _handleCredentialChange() {
    if (!mounted) return;
    final query = _textController.text;
    _controller.dispose();
    _controller = DiscoverSearchController(service: widget.tmdbService);
    if (query.isNotEmpty) _controller.updateQuery(query);
    setState(() {});
  }

  @override
  void dispose() {
    TmdbCredentials.revision.removeListener(_handleCredentialChange);
    _controller.dispose();
    _textController.removeListener(_handleTextChanged);
    _textController.dispose();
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

  Widget _buildBody() {
    final animation = widget.bookmarkListenable == null
        ? _controller
        : Listenable.merge([_controller, widget.bookmarkListenable!]);

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final inset = MediaQuery.sizeOf(context).width < 680 ? 16.0 : 28.0;
        final l = S.of(context);

        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(inset, 16, inset, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CupertinoSearchTextField(
                      controller: _textController,
                      autofocus: _controller.isConfigured,
                      enabled: _controller.isConfigured,
                      placeholder: l.discoverSearchHint,
                      style: Theme.of(context).textTheme.bodyLarge,
                      placeholderStyle: Theme.of(context)
                          .textTheme
                          .bodyLarge
                          ?.copyWith(color: scheme.onSurfaceVariant),
                      padding: const EdgeInsets.symmetric(
                          vertical: 12, horizontal: 6),
                      backgroundColor: scheme.onSurface.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(12),
                      onSubmitted: (_) => _controller.searchNow(),
                    ),
                    if (_controller.query.isNotEmpty &&
                        _controller.isConfigured) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        header: true,
                        child: Text(
                          l.discoverSearchResultsFor(_controller.query),
                          style: Theme.of(context).textTheme.titleLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!_controller.isConfigured)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DiscoverEmptyState(
                  icon: CupertinoIcons.search,
                  title: l.discoverTmdbNotConfigured,
                  subtitle: l.discoverTmdbNotConfiguredHint,
                  actionLabel: l.discoverConfigureTmdb,
                  actionIcon: CupertinoIcons.gear_alt,
                  onAction: widget.onOpenSettings,
                ),
              )
            else if (_controller.query.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DiscoverEmptyState(
                  icon: CupertinoIcons.search,
                  title: l.discoverStartSearching,
                  subtitle: l.discoverSearchExploreHint,
                ),
              )
            else if (_controller.isLoading)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CupertinoActivityIndicator(
                    radius: 13,
                    color: scheme.primary,
                  ),
                ),
              )
            else if (_controller.errorMessage != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DiscoverEmptyState(
                  tone: DiscoverEmptyTone.error,
                  icon: CupertinoIcons.wifi_slash,
                  title: l.discoverUnableToLoad,
                  subtitle: l.settingsTmdbTestNetworkError,
                  actionLabel: l.discoverTryAgain,
                  actionIcon: CupertinoIcons.arrow_clockwise,
                  onAction: _controller.searchNow,
                ),
              )
            else if (_controller.results.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: DiscoverEmptyState(
                  icon: CupertinoIcons.search,
                  title: l.discoverNoResults,
                  subtitle: l.discoverNoResultsHint,
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(inset, 8, inset, 28),
                sliver: DiscoverPosterGrid(
                  itemCount: _controller.results.length,
                  itemBuilder: (context, index) {
                    final item = _controller.results[index];
                    return DiscoverPosterCard(
                      key: ValueKey(
                          'discover-search-${item.mediaType}-${item.id}'),
                      item: item,
                      posterUrl:
                          _controller.imageUrl(item.posterPath, size: 'w500'),
                      onTap: () => widget.onExploreItem(item),
                      quickPlayButtons: _buildQuickPlayButtons(item),
                      overlayAction: DiscoverBookmarkButton(
                        key: ValueKey(
                            'discover-search-bookmark-${item.mediaType}-${item.id}'),
                        isActive: widget.isBookmarked(item),
                        onTap: () async {
                          await widget.onToggleBookmark(item);
                          if (mounted) setState(() {});
                        },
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

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;

    if (widget.embedded) {
      return ColoredBox(
        color: bg,
        child: _buildBody(),
      );
    }

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text(S.of(context).actionSearch,
            style: Theme.of(context).textTheme.titleLarge),
      ),
      body: SafeArea(top: false, child: _buildBody()),
    );
  }
}
