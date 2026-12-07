import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/domain/entities/user.dart' as auth_entities;
import '../../features/auth/presentation/pages/account_page.dart';
import '../../features/auth/presentation/providers/auth_provider.dart'
    as auth_provider;
import '../../features/content_sources/models/content_source.dart';
import '../../features/content_sources/pages/content_source_home_view.dart';
import '../../features/content_sources/services/content_source_store.dart';
import '../../features/discover/models/discover_feed.dart';
import '../../features/discover/models/tmdb_media_item.dart';
import '../../features/discover/pages/discover_bookmarks_page.dart';
import '../../features/discover/pages/discover_page.dart';
import '../../features/discover/pages/discover_search_page.dart';
import '../../features/discover/services/discover_bookmark_service.dart';
import '../../features/discover/services/discover_follow_series_service.dart';
import '../../features/discover/services/discover_library_resolver_service.dart';
import '../../features/discover/services/tmdb_service.dart';
import '../../features/settings/pages/settings_page.dart';
import '../../services/emby_quick_play_service.dart';
import '../../emby_page.dart' hide AppTheme;
import '../../features/media_library/models/media_source.dart';
import '../../media_library_page.dart';
import '../../player_screen.dart';
import '../../l10n/generated/app_localizations.dart';
import '../providers/theme_provider.dart';
import '../theme/app_theme.dart';
import '../theme/bova_icons.dart';
import '../theme/design_system.dart';
import 'bova_bottom_nav.dart';
import 'desktop_sidebar.dart';
import 'shell_top_bar.dart';

enum _AppSection {
  discover,
  movies,
  shows,
  player,
  library,
  account,
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  final GlobalKey<MediaLibraryPageState> _mediaLibraryKey =
      GlobalKey<MediaLibraryPageState>();
  final GlobalKey<NavigatorState> _libraryNavigatorKey =
      GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _accountNavigatorKey =
      GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _discoverNavigatorKey =
      GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _moviesNavigatorKey =
      GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _showsNavigatorKey =
      GlobalKey<NavigatorState>();
  final DiscoverLibraryResolverService _discoverLibraryResolver =
      DiscoverLibraryResolverService();
  final DiscoverBookmarkService _discoverBookmarkService =
      DiscoverBookmarkService();
  final DiscoverFollowSeriesService _discoverFollowSeriesService =
      DiscoverFollowSeriesService();
  final EmbyQuickPlayService _embyQuickPlayService = EmbyQuickPlayService();
  final Set<String> _discoverQuickPlayInFlight = <String>{};
  final TmdbService _tmdbService = TmdbService();

  final Map<String, Future<List<DiscoverLibraryMatch>>>
      _discoverMatchFutureCache = {};
  final Map<String, TmdbMediaItem> _discoverBookmarksByKey = {};
  final Map<String, DiscoverFollowSeriesState> _discoverFollowStates = {};
  final Set<String> _discoverFollowRefreshingKeys = {};
  final ValueNotifier<List<TmdbMediaItem>> _discoverBookmarksNotifier =
      ValueNotifier<List<TmdbMediaItem>>(const []);
  final ValueNotifier<Map<String, DiscoverFollowSeriesState>>
      _discoverFollowStatesNotifier =
      ValueNotifier<Map<String, DiscoverFollowSeriesState>>(const {});

  _AppSection _currentSection = _AppSection.discover;
  final Set<_AppSection> _visitedSections = <_AppSection>{_AppSection.discover};
  bool _isSidebarExpanded = true;
  bool _showSettings = false;
  int _settingsInitialTab = 0;
  int _settingsOpenNonce = 0;
  String? _localAvatarPath;
  String? _desktopOverlayTitle;
  IconData? _desktopOverlayIcon;

  @override
  void initState() {
    super.initState();
    _loadLocalAvatar();
    _loadDiscoverBookmarks();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authProvider =
          Provider.of<auth_provider.AuthProvider>(context, listen: false);
      authProvider.addListener(_onAuthStateChanged);
    });
  }

  Future<void> _loadLocalAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('local_avatar_path');
    if (path != null && File(path).existsSync()) {
      setState(() => _localAvatarPath = path);
    }
  }

  Future<void> _loadDiscoverBookmarks() async {
    final bookmarks = await _discoverBookmarkService.loadBookmarks();
    final followStates = await _discoverFollowSeriesService.loadStates();
    if (!mounted) return;
    setState(() {
      _discoverBookmarksByKey
        ..clear()
        ..addEntries(
          bookmarks.map((item) => MapEntry(_discoverItemKey(item), item)),
        );
      _discoverFollowStates
        ..clear()
        ..addAll(followStates);
      _publishDiscoverState();
    });
    unawaited(_refreshDiscoverFollowStates());
  }

  @override
  void dispose() {
    final authProvider =
        Provider.of<auth_provider.AuthProvider>(context, listen: false);
    authProvider.removeListener(_onAuthStateChanged);
    _discoverLibraryResolver.dispose();
    _discoverFollowSeriesService.dispose();
    _discoverBookmarksNotifier.dispose();
    _discoverFollowStatesNotifier.dispose();
    super.dispose();
  }

  void _onAuthStateChanged() {
    final authProvider =
        Provider.of<auth_provider.AuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated) {
      debugPrint('[MainNavigation] 检测到登出，AuthWrapper 将显示登录页');
    }
  }

  Future<bool> _showExitConfirmDialog() async {
    final l = S.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
            ),
            title: Text(l.exitAppTitle),
            content: Text(l.exitAppMessage),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l.exit),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _confirmAndLogout() async {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
        ),
        title: Text(l.accountLogoutConfirmTitle),
        content: Text(l.accountLogoutConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: Colors.white,
            ),
            child: Text(l.accountLogoutButton),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _logout();
    }
  }

  Future<void> _logout() async {
    final authProvider =
        Provider.of<auth_provider.AuthProvider>(context, listen: false);
    await authProvider.logout();
  }

  void _openSettings() => _openSettingsTab(0);

  void _openSettingsTab(int tabIndex) {
    if (DesignSystem.isDesktop(context)) {
      setState(() {
        _settingsInitialTab = tabIndex;
        _settingsOpenNonce++;
        _showSettings = true;
      });
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SettingsPage(initialTabIndex: tabIndex),
        ),
      );
    }
  }

  void _showWorkspaceSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? DesignSystem.error : const Color(0xFF111827),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        ),
      ),
    );
  }

  EmbyServer _embyServerFromSource(MediaSource source) {
    return EmbyServer(
      name: source.name,
      url: source.url,
      username: source.username,
      password: source.password,
      accessToken: source.accessToken,
      userId: source.userId,
    );
  }

  Future<void> _openResolvedDiscoverMatch(
    DiscoverLibraryMatch match, {
    bool autoplay = false,
  }) async {
    final page = EmbyPage(
      initialServer: _embyServerFromSource(match.source),
      embedded: DesignSystem.isDesktop(context),
      initialItemId: match.itemId,
      initialItemName: match.itemName,
      initialAutoplay: autoplay,
    );

    if (DesignSystem.isDesktop(context)) {
      setState(() => _currentSection = _AppSection.library);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = _libraryNavigatorKey.currentState;
        if (navigator == null) return;
        navigator.popUntil((route) => route.isFirst);
        navigator.push(
          MaterialPageRoute(builder: (_) => page),
        );
      });
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  String _discoverItemKey(TmdbMediaItem item) => '${item.mediaType}-${item.id}';

  List<TmdbMediaItem> _sortedDiscoverBookmarks() {
    final originalBookmarks =
        _discoverBookmarksByKey.values.toList(growable: false);
    final orderIndexByKey = <String, int>{
      for (var index = 0; index < originalBookmarks.length; index++)
        _discoverItemKey(originalBookmarks[index]): index,
    };
    final bookmarks = List<TmdbMediaItem>.from(originalBookmarks);
    bookmarks.sort((left, right) {
      final leftState = _discoverFollowStates[_discoverItemKey(left)];
      final rightState = _discoverFollowStates[_discoverItemKey(right)];
      final leftPriority = leftState?.hasNewEpisodes == true ? 1 : 0;
      final rightPriority = rightState?.hasNewEpisodes == true ? 1 : 0;
      final priorityCompare = rightPriority.compareTo(leftPriority);
      if (priorityCompare != 0) {
        return priorityCompare;
      }

      final leftIndex = orderIndexByKey[_discoverItemKey(left)] ?? 1 << 30;
      final rightIndex = orderIndexByKey[_discoverItemKey(right)] ?? 1 << 30;
      return leftIndex.compareTo(rightIndex);
    });
    return bookmarks;
  }

  void _publishDiscoverState() {
    _discoverBookmarksNotifier.value =
        List.unmodifiable(_sortedDiscoverBookmarks());
    _discoverFollowStatesNotifier.value = Map.unmodifiable(
      Map<String, DiscoverFollowSeriesState>.from(_discoverFollowStates),
    );
  }

  DiscoverFollowSeriesState? _followStateFor(TmdbMediaItem item) {
    return _discoverFollowStates[_discoverItemKey(item)];
  }

  bool _canFollowItem(TmdbMediaItem item,
      [List<DiscoverLibraryMatch>? matches]) {
    if (item.mediaType != 'tv') return false;
    if (matches == null) return false;
    return _discoverFollowSeriesService.exactSeriesMatches(matches).isNotEmpty;
  }

  Future<void> _toggleDiscoverFollowSeries(TmdbMediaItem item) async {
    final key = _discoverItemKey(item);
    final existingState = _followStateFor(item);

    if (existingState?.isFollowing == true) {
      final updatedState = existingState!.copyWith(
        isFollowing: false,
        hasNewEpisodes: false,
        clearLastCheckedAt: true,
      );
      _discoverFollowStates[key] = updatedState;
      await _discoverFollowSeriesService.upsertState(key, updatedState);
      if (!mounted) return;
      setState(_publishDiscoverState);
      _showWorkspaceSnackBar(S.of(context).followSeriesCanceled(item.title));
      return;
    }

    final matches = await _resolveDiscoverMatches(item);
    final exactMatches =
        _discoverFollowSeriesService.exactSeriesMatches(matches);
    if (exactMatches.isEmpty) {
      if (!mounted) return;
      _showWorkspaceSnackBar(S.of(context).followSeriesUnavailable,
          isError: true);
      return;
    }

    final selected = exactMatches.first;
    final updatedState = DiscoverFollowSeriesState(
      isFollowing: true,
      followedAt: DateTime.now(),
      sourceId: selected.source.id,
      embyItemId: selected.itemId,
      matchedByTmdbId: true,
      hasNewEpisodes: false,
    );
    _discoverFollowStates[key] = updatedState;
    await _discoverFollowSeriesService.upsertState(key, updatedState);
    if (!mounted) return;
    setState(_publishDiscoverState);
    _showWorkspaceSnackBar(S.of(context).followSeriesStarted(item.title));
    unawaited(_refreshDiscoverFollowState(item));
  }

  Future<void> _refreshDiscoverFollowStates() async {
    final candidates = _discoverBookmarksByKey.values
        .where((item) {
          final state = _followStateFor(item);
          return item.mediaType == 'tv' && state?.isFollowing == true;
        })
        .take(10)
        .toList(growable: false);

    for (final item in candidates) {
      await _refreshDiscoverFollowState(item);
    }
  }

  Future<void> _refreshDiscoverFollowState(TmdbMediaItem item) async {
    final key = _discoverItemKey(item);
    final state = _followStateFor(item);
    if (state == null || !state.isFollowing) return;
    if (_discoverFollowRefreshingKeys.contains(key)) return;

    _discoverFollowRefreshingKeys.add(key);
    try {
      final matches = await _resolveDiscoverMatches(item);
      final result = await _discoverFollowSeriesService.refreshState(
        state: state,
        matches: matches,
      );
      final updatedState = state.copyWith(
        sourceId: result.sourceId,
        embyItemId: result.embyItemId,
        matchedByTmdbId: result.sourceId != null && result.embyItemId != null,
        hasNewEpisodes: result.hasNewEpisodes,
        lastCheckedAt: DateTime.now(),
      );
      _discoverFollowStates[key] = updatedState;
      await _discoverFollowSeriesService.upsertState(key, updatedState);
      if (!mounted) return;
      setState(_publishDiscoverState);
    } finally {
      _discoverFollowRefreshingKeys.remove(key);
    }
  }

  Future<List<DiscoverLibraryMatch>> _resolveDiscoverMatches(
    TmdbMediaItem item,
  ) {
    return _discoverMatchFutureCache.putIfAbsent(
      _discoverItemKey(item),
      () => _discoverLibraryResolver.resolveItem(item),
    );
  }

  Future<void> _handleDiscoverQuickPlay(
    TmdbMediaItem item,
    DiscoverLibraryMatch match,
  ) async {
    final quickPlayKey =
        '${_discoverItemKey(item)}-${match.source.id}-${match.itemId}';
    if (_discoverQuickPlayInFlight.contains(quickPlayKey)) {
      return;
    }

    _discoverQuickPlayInFlight.add(quickPlayKey);
    try {
      await _embyQuickPlayService.play(
        context: context,
        source: match.source,
        itemId: match.itemId,
        fallbackTitle: match.itemName.isNotEmpty ? match.itemName : item.title,
      );
    } on EmbyQuickPlayException catch (error) {
      if (!mounted) return;
      _showWorkspaceSnackBar(error.message, isError: true);
    } catch (error) {
      if (!mounted) return;
      _showWorkspaceSnackBar(S.of(context).quickPlayFailed, isError: true);
    } finally {
      _discoverQuickPlayInFlight.remove(quickPlayKey);
    }
  }

  bool _isBookmarked(TmdbMediaItem item) {
    return _discoverBookmarksByKey.containsKey(_discoverItemKey(item));
  }

  Future<void> _toggleDiscoverBookmark(TmdbMediaItem item) async {
    try {
      final wasBookmarked = _isBookmarked(item);
      final updated = await _discoverBookmarkService.toggleBookmark(item);
      if (!mounted) return;
      final updatedKeys = updated.map(_discoverItemKey).toSet();
      final removedKeys = _discoverFollowStates.keys
          .where((key) => !updatedKeys.contains(key))
          .toList(growable: false);
      for (final key in removedKeys) {
        _discoverFollowStates.remove(key);
        await _discoverFollowSeriesService.removeState(key);
      }
      setState(() {
        _discoverBookmarksByKey
          ..clear()
          ..addEntries(
            updated.map((entry) => MapEntry(_discoverItemKey(entry), entry)),
          );
        _publishDiscoverState();
      });
      if (!mounted) return;
      final l = S.of(context);
      _showWorkspaceSnackBar(
        wasBookmarked
            ? l.bookmarkRemoved(item.title)
            : l.bookmarkAdded(item.title),
      );
    } catch (error) {
      if (!mounted) return;
      _showWorkspaceSnackBar(S.of(context).bookmarkSaveFailed, isError: true);
    }
  }

  GlobalKey<NavigatorState>? _currentDiscoverNavigatorKey() {
    switch (_currentSection) {
      case _AppSection.discover:
        return _discoverNavigatorKey;
      case _AppSection.movies:
        return _moviesNavigatorKey;
      case _AppSection.shows:
        return _showsNavigatorKey;
      case _AppSection.player:
      case _AppSection.library:
      case _AppSection.account:
        return null;
    }
  }

  GlobalKey<NavigatorState>? _currentEmbeddedNavigatorKey() {
    switch (_currentSection) {
      case _AppSection.discover:
        return _discoverNavigatorKey;
      case _AppSection.movies:
        return _moviesNavigatorKey;
      case _AppSection.shows:
        return _showsNavigatorKey;
      case _AppSection.library:
        return _libraryNavigatorKey;
      case _AppSection.account:
        return _accountNavigatorKey;
      case _AppSection.player:
        return null;
    }
  }

  bool _shouldShowTopBarBackButton() {
    if (!DesignSystem.isDesktop(context)) return false;
    return _currentEmbeddedNavigatorKey()?.currentState?.canPop() ?? false;
  }

  Future<void> _handleTopBarBack() async {
    final navigator = _currentEmbeddedNavigatorKey()?.currentState;
    if (navigator == null) return;
    await navigator.maybePop();
    if (!mounted) return;
    setState(() {
      if (!(navigator.canPop())) {
        _desktopOverlayTitle = null;
        _desktopOverlayIcon = null;
      }
    });
  }

  Future<void> _openDiscoverWorkspacePage(
    Widget page, {
    String? desktopTitle,
    IconData? desktopIcon,
  }) async {
    if (DesignSystem.isDesktop(context)) {
      final navigator = _currentDiscoverNavigatorKey()?.currentState;
      if (navigator != null) {
        if (mounted) {
          setState(() {
            _desktopOverlayTitle = desktopTitle;
            _desktopOverlayIcon = desktopIcon;
          });
        }
        await navigator.push(MaterialPageRoute(builder: (_) => page));
        if (!mounted) return;
        setState(() {
          if (!navigator.canPop()) {
            _desktopOverlayTitle = null;
            _desktopOverlayIcon = null;
          }
        });
        return;
      }
    }

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  Future<void> _openDiscoverSearch() async {
    await _openDiscoverWorkspacePage(
      DiscoverSearchPage(
        embedded: DesignSystem.isDesktop(context),
        tmdbService: _tmdbService,
        onExploreItem: _handleDiscoverExplore,
        resolveLibraryMatches: _resolveDiscoverMatches,
        onQuickPlayMatch: _handleDiscoverQuickPlay,
        onToggleBookmark: _toggleDiscoverBookmark,
        isBookmarked: _isBookmarked,
        bookmarkListenable: _discoverBookmarksNotifier,
        onOpenSettings: _openSettings,
      ),
      desktopTitle: 'Search',
      desktopIcon: BovaIcons.searchOutline,
    );
  }

  Future<void> _openDiscoverBookmarks() async {
    await _openDiscoverWorkspacePage(
      DiscoverBookmarksPage(
        embedded: DesignSystem.isDesktop(context),
        bookmarksListenable: _discoverBookmarksNotifier,
        followStatesListenable: _discoverFollowStatesNotifier,
        imageBuilder: _tmdbService.imageUrl,
        onExploreItem: _handleDiscoverExplore,
        resolveLibraryMatches: _resolveDiscoverMatches,
        onQuickPlayMatch: _handleDiscoverQuickPlay,
        onToggleBookmark: _toggleDiscoverBookmark,
        onToggleFollowSeries: _toggleDiscoverFollowSeries,
        canFollowItem: _canFollowItem,
        isBookmarked: _isBookmarked,
      ),
      desktopTitle: 'Bookmarks',
      desktopIcon: BovaIcons.bookmarkOutline,
    );
  }

  Future<void> _handleDiscoverSave(TmdbMediaItem item) async {
    await _toggleDiscoverBookmark(item);
  }

  Future<DiscoverLibraryMatch?> _pickDiscoverLibraryMatch(
    TmdbMediaItem item,
    List<DiscoverLibraryMatch> matches,
  ) async {
    if (matches.isEmpty) return null;
    if (matches.length == 1) return matches.first;

    return showDialog<DiscoverLibraryMatch>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
          ),
          title: Text(S.of(context).selectLibrary),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.title,
                    style: TextStyle(
                      color: scheme.onSurface.withValues(alpha: 0.6),
                      fontSize: DesignSystem.textSm,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ...matches.map(
                  (match) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius:
                          BorderRadius.circular(DesignSystem.radiusLg),
                      onTap: () => Navigator.of(dialogContext).pop(match),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius:
                              BorderRadius.circular(DesignSystem.radiusLg),
                          border: Border.all(
                            color: scheme.outline.withValues(alpha: 0.16),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                BovaIcons.cloudOutline,
                                color: scheme.primary,
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    match.source.name,
                                    style: TextStyle(
                                      fontSize: DesignSystem.textBase,
                                      fontWeight: DesignSystem.weightSemibold,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    match.itemName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: DesignSystem.textSm,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: scheme.onSurface.withValues(alpha: 0.45),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleDiscoverExplore(TmdbMediaItem item) async {
    final matches = await _discoverLibraryResolver.resolveItem(item);

    if (!mounted) return;

    if (matches.isEmpty) {
      _showWorkspaceSnackBar(
          S.of(context).discoverNotFoundInLibrary(item.title),
          isError: true);
      return;
    }

    final selectedMatch = await _pickDiscoverLibraryMatch(item, matches);
    if (selectedMatch == null || !mounted) return;

    await _openResolvedDiscoverMatch(selectedMatch);
  }

  void _selectSection(_AppSection section) {
    setState(() {
      _currentSection = section;
      _visitedSections.add(section);
      _showSettings = false;
      _desktopOverlayTitle = null;
      _desktopOverlayIcon = null;
    });
  }

  Widget _buildAddButton(
      {double size = 44, double iconSize = 21, double radius = 16}) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final btnBg = isDark ? scheme.surfaceContainerHighest : Colors.white;
    final btnBorder = isDark
        ? scheme.outline.withValues(alpha: 0.18)
        : const Color(0xFFF0F1F4);

    return PopupMenuButton<String>(
      icon: Icon(
        BovaIcons.addOutline,
        color: scheme.primary,
        size: iconSize,
      ),
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.all(btnBg),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(color: btnBorder),
          ),
        ),
        fixedSize: WidgetStateProperty.all(Size(size, size)),
        padding: WidgetStateProperty.all(EdgeInsets.zero),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
      ),
      offset: const Offset(0, 40),
      onSelected: (type) {
        if (type == 'emby') {
          _mediaLibraryKey.currentState?.showAddSourceDialog(SourceType.emby);
        } else if (type == 'smb') {
          _mediaLibraryKey.currentState?.showAddSourceDialog(SourceType.smb);
        } else if (type == 'ftp') {
          _mediaLibraryKey.currentState?.showAddSourceDialog(SourceType.ftp);
        }
      },
      itemBuilder: (ctx) {
        final l = S.of(ctx);
        return [
          PopupMenuItem(
            value: 'emby',
            child: Row(
              children: [
                Icon(BovaIcons.cloudOutline,
                    size: 18, color: Theme.of(ctx).iconTheme.color),
                const SizedBox(width: DesignSystem.space3),
                Text(l.addEmbyServer),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'smb',
            child: Row(
              children: [
                Icon(BovaIcons.folderOutline,
                    size: 18, color: Theme.of(ctx).iconTheme.color),
                const SizedBox(width: DesignSystem.space3),
                Text(l.addSmbShare),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'ftp',
            child: Row(
              children: [
                Icon(BovaIcons.uploadOutline,
                    size: 18, color: Theme.of(ctx).iconTheme.color),
                const SizedBox(width: DesignSystem.space3),
                Text(l.addFtpServer),
              ],
            ),
          ),
        ];
      },
    );
  }

  Widget _buildAvatar(auth_entities.User? user, {double size = 38}) {
    final initial = user?.username?.substring(0, 1).toUpperCase() ??
        user?.email.substring(0, 1).toUpperCase() ??
        '?';

    Color bgColor;
    switch (user?.accountType) {
      case auth_entities.AccountType.pro:
        bgColor = DesignSystem.proGradientStart;
        break;
      case auth_entities.AccountType.lifetime:
        bgColor = DesignSystem.lifetimeGradientStart;
        break;
      default:
        bgColor = DesignSystem.neutral600;
    }

    Widget avatarContent;
    if (_localAvatarPath != null) {
      avatarContent = ClipOval(
        child: Image.file(
          File(_localAvatarPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) =>
              _buildDefaultAvatar(initial, bgColor, size),
        ),
      );
    } else {
      avatarContent = _buildDefaultAvatar(initial, bgColor, size);
    }

    if (user?.accountType == auth_entities.AccountType.pro ||
        user?.accountType == auth_entities.AccountType.lifetime) {
      return Container(
        width: size + 4,
        height: size + 4,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: user?.accountType == auth_entities.AccountType.pro
              ? DesignSystem.proGradient
              : DesignSystem.lifetimeGradient,
        ),
        padding: const EdgeInsets.all(2),
        child: Container(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
          ),
          child: avatarContent,
        ),
      );
    }

    return avatarContent;
  }

  Widget _buildDefaultAvatar(String initial, Color bgColor, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bgColor,
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.42,
            fontWeight: DesignSystem.weightSemibold,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  DiscoverFeed get _discoverFeed {
    switch (_currentSection) {
      case _AppSection.movies:
        return DiscoverFeed.movies;
      case _AppSection.shows:
        return DiscoverFeed.shows;
      case _AppSection.discover:
      case _AppSection.player:
      case _AppSection.library:
      case _AppSection.account:
        return DiscoverFeed.home;
    }
  }

  String _sectionTitle() {
    if (_desktopOverlayTitle != null) return _desktopOverlayTitle!;
    final l = S.of(context);
    switch (_currentSection) {
      case _AppSection.discover:
      case _AppSection.movies:
      case _AppSection.shows:
        return l.navHome;
      case _AppSection.player:
        return l.navPlayer;
      case _AppSection.library:
        return l.navMediaLibrary;
      case _AppSection.account:
        return l.navAccount;
    }
  }

  IconData _sectionIcon() {
    if (_desktopOverlayIcon != null) return _desktopOverlayIcon!;
    switch (_currentSection) {
      case _AppSection.discover:
      case _AppSection.movies:
      case _AppSection.shows:
        return BovaIcons.homeFilled;
      case _AppSection.player:
        return BovaIcons.playerFilled;
      case _AppSection.library:
        return BovaIcons.libraryFilled;
      case _AppSection.account:
        return BovaIcons.personFilled;
    }
  }

  String _profileName(auth_entities.User? user) {
    final raw = user?.username?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    final email = user?.email.trim();
    if (email == null || email.isEmpty) return 'Guest';
    return email.split('@').first;
  }

  String _profileSubtitle() {
    final l = S.of(context);
    switch (_currentSection) {
      case _AppSection.discover:
      case _AppSection.movies:
      case _AppSection.shows:
        return l.profileDiscovering;
      case _AppSection.player:
        return l.profileWatching;
      case _AppSection.library:
        return l.profileBrowsing;
      case _AppSection.account:
        return l.profileManagingAccount;
    }
  }

  List<DesktopSidebarDestination> _buildDestinations() {
    final l = S.of(context);
    return [
      DesktopSidebarDestination(
        label: l.navHome,
        icon: BovaIcons.homeOutline,
        activeIcon: BovaIcons.homeFilled,
        isSelected: _currentSection == _AppSection.discover ||
            _currentSection == _AppSection.movies ||
            _currentSection == _AppSection.shows,
        onTap: () => _selectSection(_AppSection.discover),
      ),
      DesktopSidebarDestination(
        label: l.navPlayer,
        icon: BovaIcons.playerOutline,
        activeIcon: BovaIcons.playerFilled,
        isSelected: _currentSection == _AppSection.player,
        onTap: () => _selectSection(_AppSection.player),
      ),
      DesktopSidebarDestination(
        label: l.navMediaLibrary,
        icon: BovaIcons.libraryOutline,
        activeIcon: BovaIcons.libraryFilled,
        isSelected: _currentSection == _AppSection.library,
        onTap: () => _selectSection(_AppSection.library),
      ),
      DesktopSidebarDestination(
        label: l.navAccount,
        icon: BovaIcons.personOutline,
        activeIcon: BovaIcons.personFilled,
        isSelected: _currentSection == _AppSection.account,
        onTap: () => _selectSection(_AppSection.account),
      ),
    ];
  }

  List<Widget> _buildTopActions() {
    final l = S.of(context);
    if (_currentSection == _AppSection.library) {
      return [
        _TopActionButton(
          icon: BovaIcons.refreshOutline,
          onTap: () {
            _discoverMatchFutureCache.clear();
            _mediaLibraryKey.currentState?.refreshAndSync();
          },
          tooltip: l.actionRefreshSync,
        ),
        const SizedBox(width: 10),
        _buildAddButton(),
      ];
    }

    if (_currentSection == _AppSection.account) {
      return const [];
    }

    if (_currentSection == _AppSection.player) {
      return [
        _TopActionButton(
          icon: BovaIcons.searchOutline,
          onTap: _openDiscoverSearch,
          tooltip: l.actionSearchMedia,
        ),
      ];
    }

    return [
      _buildHomeSourceSelector(),
      const SizedBox(width: 10),
      _TopActionButton(
        icon: BovaIcons.searchOutline,
        onTap: _openDiscoverSearch,
        tooltip: l.actionSearch,
      ),
      const SizedBox(width: 10),
      _TopActionButton(
        icon: BovaIcons.bookmarkOutline,
        onTap: _openDiscoverBookmarks,
        tooltip: l.actionBookmarks,
      ),
    ];
  }

  void _syncEmbeddedNavigatorState() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final canPop =
          _currentEmbeddedNavigatorKey()?.currentState?.canPop() ?? false;
      setState(() {
        if (!canPop) {
          _desktopOverlayTitle = null;
          _desktopOverlayIcon = null;
        }
      });
    });
  }

  Widget _buildEmbeddedNavigator({
    required GlobalKey<NavigatorState> navigatorKey,
    required Widget child,
  }) {
    return Navigator(
      key: navigatorKey,
      observers: [_WorkspaceNavigatorObserver(_syncEmbeddedNavigatorState)],
      onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => child),
    );
  }

  int get _desktopIndex {
    switch (_currentSection) {
      case _AppSection.discover:
        return 0;
      case _AppSection.movies:
        return 1;
      case _AppSection.shows:
        return 2;
      case _AppSection.player:
        return 3;
      case _AppSection.library:
        return 4;
      case _AppSection.account:
        return 5;
    }
  }

  Widget _buildDesktopContent() {
    final isDiscover = _currentSection == _AppSection.discover ||
        _currentSection == _AppSection.movies ||
        _currentSection == _AppSection.shows;
    return ListenableBuilder(
      listenable: ContentSourceStore.instance,
      builder: (context, _) {
        final activeSource = ContentSourceStore.instance.activeHomeSource;
        final showContentSource = isDiscover && activeSource != null;
        return Column(
          children: [
            if (isDiscover) _buildDesktopFeedSwitcher(),
            Expanded(
              child: IndexedStack(
                index: showContentSource ? 6 : _desktopIndex,
                children: [
                  _buildEmbeddedNavigator(
                    navigatorKey: _discoverNavigatorKey,
                    child: DiscoverPage(
                      feed: DiscoverFeed.home,
                      tmdbService: _tmdbService,
                      onExploreItem: _handleDiscoverExplore,
                      resolveLibraryMatches: _resolveDiscoverMatches,
                      onQuickPlayMatch: _handleDiscoverQuickPlay,
                      onSaveItem: _handleDiscoverSave,
                      isBookmarked: _isBookmarked,
                      bookmarkListenable: _discoverBookmarksNotifier,
                      onOpenSettings: _openSettings,
                    ),
                  ),
                  _visitedSections.contains(_AppSection.movies)
                      ? _buildEmbeddedNavigator(
                          navigatorKey: _moviesNavigatorKey,
                          child: DiscoverPage(
                            feed: DiscoverFeed.movies,
                            tmdbService: _tmdbService,
                            onExploreItem: _handleDiscoverExplore,
                            resolveLibraryMatches: _resolveDiscoverMatches,
                            onQuickPlayMatch: _handleDiscoverQuickPlay,
                            onSaveItem: _handleDiscoverSave,
                            isBookmarked: _isBookmarked,
                            bookmarkListenable: _discoverBookmarksNotifier,
                            onOpenSettings: _openSettings,
                          ),
                        )
                      : const SizedBox.shrink(),
                  _visitedSections.contains(_AppSection.shows)
                      ? _buildEmbeddedNavigator(
                          navigatorKey: _showsNavigatorKey,
                          child: DiscoverPage(
                            feed: DiscoverFeed.shows,
                            tmdbService: _tmdbService,
                            onExploreItem: _handleDiscoverExplore,
                            resolveLibraryMatches: _resolveDiscoverMatches,
                            onQuickPlayMatch: _handleDiscoverQuickPlay,
                            onSaveItem: _handleDiscoverSave,
                            isBookmarked: _isBookmarked,
                            bookmarkListenable: _discoverBookmarksNotifier,
                            onOpenSettings: _openSettings,
                          ),
                        )
                      : const SizedBox.shrink(),
                  PopScope(
                    canPop: false,
                    onPopInvokedWithResult: (didPop, _) async {
                      if (didPop) return;
                      final shouldExit = await _showExitConfirmDialog();
                      if (shouldExit && mounted) {
                        Navigator.of(context).maybePop();
                      }
                    },
                    child: const PlayerScreen(),
                  ),
                  _buildEmbeddedNavigator(
                    navigatorKey: _libraryNavigatorKey,
                    child: MediaLibraryPage(
                      key: _mediaLibraryKey,
                      embedded: true,
                      onSourcesChanged: _discoverMatchFutureCache.clear,
                    ),
                  ),
                  _buildEmbeddedNavigator(
                    navigatorKey: _accountNavigatorKey,
                    child: const AccountPage(embedded: true),
                  ),
                  activeSource != null
                      ? ContentSourceHomeView(
                          source: activeSource,
                          onOpenSourceSettings: () => _openSettingsTab(
                            _settingsTabIndexForSourceType(activeSource.type),
                          ),
                        )
                      : const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  int get _mobileIndex {
    switch (_currentSection) {
      case _AppSection.player:
        return 1;
      case _AppSection.library:
        return 2;
      case _AppSection.account:
        return 3;
      case _AppSection.discover:
      case _AppSection.movies:
      case _AppSection.shows:
        return 0;
    }
  }

  Widget _buildDesktopFeedSwitcher() => _buildFeedSwitcher(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      );

  Widget _buildMobileFeedSwitcher() => _buildFeedSwitcher(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      );

  int _settingsTabIndexForSourceType(ContentSourceType type) {
    switch (type) {
      case ContentSourceType.json:
        return 1;
      case ContentSourceType.js:
        return 2;
      case ContentSourceType.vod:
        return 3;
      case ContentSourceType.m3u:
        return 4;
    }
  }

  Widget _buildHomeSourceSelector({bool compact = false}) {
    final store = ContentSourceStore.instance;
    final active = store.activeHomeSource;
    final sources = store.enabledHomeSources;
    final scheme = Theme.of(context).colorScheme;

    return PopupMenuButton<String>(
      tooltip: '切换首页数据源',
      onSelected: (value) async {
        if (value == '__manage__') {
          _openSettingsTab(
            active != null ? _settingsTabIndexForSourceType(active.type) : 2,
          );
          return;
        }
        await store.setActiveHomeSourceId(value == '__tmdb__' ? null : value);
      },
      itemBuilder: (menuContext) => [
        PopupMenuItem<String>(
          value: '__tmdb__',
          child: Row(
            children: [
              Icon(
                Icons.movie_filter_outlined,
                size: 18,
                color: active == null ? scheme.primary : scheme.onSurface,
              ),
              const SizedBox(width: 10),
              const Expanded(child: Text('TMDB 影视墙')),
              if (active == null)
                Icon(Icons.check_rounded, size: 18, color: scheme.primary),
            ],
          ),
        ),
        if (sources.isNotEmpty) const PopupMenuDivider(),
        ...sources.map(
          (src) => PopupMenuItem<String>(
            value: src.id,
            child: Row(
              children: [
                Icon(
                  src.type.icon,
                  size: 18,
                  color:
                      active?.id == src.id ? scheme.primary : scheme.onSurface,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    src.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    src.formatBadge,
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
                if (active?.id == src.id) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.check_rounded, size: 18, color: scheme.primary),
                ],
              ],
            ),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: '__manage__',
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 10),
              const Text('管理与导入内容源...'),
            ],
          ),
        ),
      ],
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 6 : 7,
        ),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
          border: Border.all(
            color: scheme.primary.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active?.type.icon ?? Icons.movie_filter_outlined,
              size: compact ? 15 : 16,
              color: scheme.primary,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: compact ? 92 : 140),
              child: Text(
                active?.name ??
                    (sources.isEmpty ? 'TMDB' : 'TMDB (${sources.length}源)'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? DesignSystem.textXs : DesignSystem.textSm,
                  fontWeight: DesignSystem.weightSemibold,
                  color: scheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: scheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedSwitcher({required EdgeInsets padding}) {
    final l = S.of(context);
    final activeSource = ContentSourceStore.instance.activeHomeSource;
    final selected = {_discoverFeed};
    final segments = <ButtonSegment<DiscoverFeed>>[
      ButtonSegment(value: DiscoverFeed.home, label: Text(l.navHome)),
      ButtonSegment(value: DiscoverFeed.movies, label: Text(l.navMovies)),
      ButtonSegment(value: DiscoverFeed.shows, label: Text(l.navShows)),
    ];

    return Padding(
      padding: padding,
      child: Row(
        children: [
          _buildHomeSourceSelector(),
          if (activeSource == null) ...[
            const SizedBox(width: 10),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<DiscoverFeed>(
                  segments: segments,
                  selected: selected,
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle: WidgetStatePropertyAll(
                      TextStyle(
                        fontSize: DesignSystem.textSm,
                        fontWeight: DesignSystem.weightMedium,
                      ),
                    ),
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    ),
                  ),
                  onSelectionChanged: (selection) {
                    if (selection.isEmpty) return;
                    final section = switch (selection.first) {
                      DiscoverFeed.home => _AppSection.discover,
                      DiscoverFeed.movies => _AppSection.movies,
                      DiscoverFeed.shows => _AppSection.shows,
                    };
                    _selectSection(section);
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileTabBody() {
    return IndexedStack(
      index: _mobileIndex,
      children: [
        ListenableBuilder(
          listenable: ContentSourceStore.instance,
          builder: (context, _) {
            final activeSource = ContentSourceStore.instance.activeHomeSource;
            return Column(
              children: [
                _buildMobileFeedSwitcher(),
                Expanded(
                  child: IndexedStack(
                    index: activeSource != null ? 1 : 0,
                    children: [
                      DiscoverPage(
                        feed: _discoverFeed,
                        tmdbService: _tmdbService,
                        onExploreItem: _handleDiscoverExplore,
                        resolveLibraryMatches: _resolveDiscoverMatches,
                        onQuickPlayMatch: _handleDiscoverQuickPlay,
                        onSaveItem: _handleDiscoverSave,
                        isBookmarked: _isBookmarked,
                        bookmarkListenable: _discoverBookmarksNotifier,
                        onOpenSettings: _openSettings,
                      ),
                      activeSource != null
                          ? ContentSourceHomeView(
                              source: activeSource,
                              onOpenSourceSettings: () => _openSettingsTab(
                                _settingsTabIndexForSourceType(
                                    activeSource.type),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            final shouldExit = await _showExitConfirmDialog();
            if (shouldExit && mounted) {
              Navigator.of(context).maybePop();
            }
          },
          child: const PlayerScreen(),
        ),
        MediaLibraryPage(key: _mediaLibraryKey),
        const AccountPage(embedded: true),
      ],
    );
  }

  Widget _buildMobileTitleWidget(auth_entities.User? user) {
    final theme = Theme.of(context);
    final accentColor = theme.colorScheme.primary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: theme.dividerTheme.color?.withValues(alpha: 0.92) ??
                  DesignSystem.neutral200,
            ),
            boxShadow: DesignSystem.shadowSm,
          ),
          child: Icon(
            _sectionIcon(),
            size: 17,
            color: accentColor,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _sectionTitle(),
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: DesignSystem.textBase,
                fontWeight: DesignSystem.weightSemibold,
                height: 1.0,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _profileName(user),
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                fontSize: DesignSystem.textXs,
                fontWeight: DesignSystem.weightMedium,
                letterSpacing: 0.2,
                height: 1.0,
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _buildMobileTopActions() {
    final l = S.of(context);
    final actions = <Widget>[];

    if (_currentSection == _AppSection.library) {
      actions.addAll([
        _TopActionButton(
          icon: BovaIcons.refreshOutline,
          onTap: () {
            _discoverMatchFutureCache.clear();
            _mediaLibraryKey.currentState?.refreshAndSync();
          },
          tooltip: l.actionRefreshSync,
          size: 40,
          iconSize: 19,
          radius: 14,
        ),
        const SizedBox(width: 8),
        _buildAddButton(size: 40, iconSize: 19, radius: 14),
      ]);
    } else if (_currentSection != _AppSection.player &&
        _currentSection != _AppSection.account) {
      actions.addAll([
        _buildHomeSourceSelector(compact: true),
        const SizedBox(width: 8),
        _TopActionButton(
          icon: BovaIcons.searchOutline,
          onTap: _openDiscoverSearch,
          tooltip: l.actionSearch,
          size: 40,
          iconSize: 19,
          radius: 14,
        ),
        const SizedBox(width: 8),
        _TopActionButton(
          icon: BovaIcons.bookmarkOutline,
          onTap: _openDiscoverBookmarks,
          tooltip: l.actionBookmarks,
          size: 40,
          iconSize: 19,
          radius: 14,
        ),
      ]);
    }

    if (actions.isNotEmpty) {
      actions.add(const SizedBox(width: 8));
    }
    actions.add(
      _TopActionButton(
        icon: Icons.settings_outlined,
        onTap: _openSettings,
        tooltip: l.settingsTitle,
        size: 40,
        iconSize: 19,
        radius: 14,
      ),
    );
    return actions;
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<auth_provider.AuthProvider>(context);
    final user = authProvider.user;
    final isDesktop = DesignSystem.isDesktop(context);
    final theme = Theme.of(context);
    if (!isDesktop) {
      return _buildMobileScaffold();
    }

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        // Leave room for native macOS traffic lights, not a floating panel.
        minimum: EdgeInsets.only(top: Platform.isMacOS ? 24 : 0),
        child: Row(
          children: [
            DesktopSidebar(
              isExpanded: _isSidebarExpanded,
              isSettingsSelected: _showSettings,
              profileName: _profileName(user),
              profileSubtitle: _profileSubtitle(),
              avatar: _buildAvatar(user, size: 24),
              destinations: _buildDestinations(),
              onToggle: () {
                setState(() => _isSidebarExpanded = !_isSidebarExpanded);
              },
              onAccountTap: () => _selectSection(_AppSection.account),
              onLogoutTap: _confirmAndLogout,
              onSettingsTap: _openSettings,
            ),
            Expanded(
              child: Column(
                children: [
                  // Library routes own the same toolbar, with their current
                  // path/actions. Never stack a generic section bar above it.
                  if (_showSettings || _currentSection != _AppSection.library)
                    ListenableBuilder(
                      listenable: ContentSourceStore.instance,
                      builder: (context, _) => ShellTopBar(
                        title: _showSettings
                            ? S.of(context).settingsTitle
                            : _sectionTitle(),
                        sectionIcon: _showSettings
                            ? Icons.settings_outlined
                            : _sectionIcon(),
                        onBack: _showSettings
                            ? () => setState(() => _showSettings = false)
                            : _shouldShowTopBarBackButton()
                                ? _handleTopBarBack
                                : null,
                        actions: _showSettings ? const [] : _buildTopActions(),
                      ),
                    ),
                  Expanded(
                    // Settings are an overlay workspace, not a replacement
                    // for the nested navigators. Keep the current library
                    // folder and playback/discover state alive underneath.
                    child: IndexedStack(
                      index: _showSettings ? 1 : 0,
                      children: [
                        _buildDesktopContent(),
                        SettingsPage(
                          key: ValueKey('settings_$_settingsOpenNonce'),
                          embedded: true,
                          initialTabIndex: _settingsInitialTab,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileScaffold() {
    final authProvider = Provider.of<auth_provider.AuthProvider>(context);
    final user = authProvider.user;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final themeMode = context.watch<ThemeProvider>().themeMode;
    final isCyberpunk = themeMode == AppThemeMode.cyberpunk;
    final isSweetieMobile = themeMode == AppThemeMode.sweetiePro;
    final isSpecialMobile = isCyberpunk || isSweetieMobile;
    final specialNeonMobile =
        isSweetieMobile ? AppTheme.sweetieHotPink : AppTheme.cyberNeon;
    final specialBgMobile =
        isSweetieMobile ? AppTheme.sweetieBg : AppTheme.cyberBg;
    final specialCardMobile =
        isSweetieMobile ? AppTheme.sweetieCard : AppTheme.cyberCard;
    final mobileTopActions = _buildMobileTopActions();
    final currentPage = _buildMobileTabBody();

    final mobileBg = isSpecialMobile
        ? specialBgMobile
        : isDark
            ? const Color(0xFF0C0C0E)
            : const Color(0xFFF1F3F6);
    final appBarBg = isSpecialMobile
        ? specialCardMobile
        : isDark
            ? const Color(0xFF1A1A1F)
            : Colors.white;
    final appBarBorder = isSpecialMobile
        ? specialNeonMobile.withValues(alpha: 0.1)
        : isDark
            ? const Color(0xFF2A2A30)
            : DesignSystem.neutral200;

    return Scaffold(
      backgroundColor: mobileBg,
      extendBody: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(56),
        child: Container(
          decoration: BoxDecoration(
            color: appBarBg,
            border: Border(
              bottom: BorderSide(
                color: appBarBorder,
                width: 1,
              ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
                child: Row(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _buildMobileTitleWidget(user),
                    ),
                    const Spacer(),
                    if (mobileTopActions.isNotEmpty) ...[
                      ...mobileTopActions,
                    ] else ...[
                      const SizedBox.shrink(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          color: isSpecialMobile
              ? specialBgMobile
              : isDark
                  ? const Color(0xFF111114)
                  : const Color(0xFFF9FAFB),
        ),
        child: currentPage,
      ),
      bottomNavigationBar: BovaBottomNav(
        currentIndex: _mobileIndex,
        onTap: (index) {
          setState(() {
            _currentSection = switch (index) {
              1 => _AppSection.player,
              2 => _AppSection.library,
              3 => _AppSection.account,
              _ => _AppSection.discover,
            };
          });
        },
        items: [
          BovaBottomNavItem(
            icon: BovaIcons.homeOutline,
            activeIcon: BovaIcons.homeFilled,
            label: S.of(context).mobileNavDiscover,
          ),
          BovaBottomNavItem(
            icon: BovaIcons.playerOutline,
            activeIcon: BovaIcons.playerFilled,
            label: S.of(context).mobileNavPlayer,
          ),
          BovaBottomNavItem(
            icon: BovaIcons.libraryOutline,
            activeIcon: BovaIcons.libraryFilled,
            label: S.of(context).mobileNavLibrary,
          ),
          BovaBottomNavItem(
            icon: BovaIcons.personOutline,
            activeIcon: BovaIcons.personFilled,
            label: S.of(context).navAccount,
          ),
        ],
      ),
    );
  }
}

class _WorkspaceNavigatorObserver extends NavigatorObserver {
  _WorkspaceNavigatorObserver(this.onChanged);

  final VoidCallback onChanged;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      onChanged();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      onChanged();
}

class _TopActionButton extends StatelessWidget {
  const _TopActionButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.size = 32,
    this.iconSize = 18,
    this.radius = 6,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final btnBg = isDark ? scheme.surfaceContainerHighest : Colors.white;
    final btnBorder = isDark
        ? scheme.outline.withValues(alpha: 0.18)
        : const Color(0xFFF0F1F4);

    if (size == 32) {
      return WorkspaceIconButton(
          icon: icon, tooltip: tooltip, onPressed: onTap);
    }

    return Tooltip(
      message: tooltip,
      child: Material(
        color: btnBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: btnBorder),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: iconSize, color: scheme.primary),
          ),
        ),
      ),
    );
  }
}
