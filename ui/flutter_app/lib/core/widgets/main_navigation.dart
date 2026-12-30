import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../features/settings/widgets/tmdb_credential_settings.dart';
import '../../services/emby_quick_play_service.dart';
import '../../emby_page.dart' hide AppTheme;
import '../../features/media_library/models/media_source.dart';
import '../../media_library_page.dart';
import '../../player_screen.dart';
import '../../l10n/generated/app_localizations.dart';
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

enum _DiscoverPanel { search, bookmarks }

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
  _AppSection _lastDiscoverSection = _AppSection.discover;
  final Set<_AppSection> _visitedSections = <_AppSection>{_AppSection.discover};
  bool _isSidebarExpanded = true;
  bool _showSettings = false;
  int _settingsInitialTab = 0;
  String? _localAvatarPath;
  _DiscoverPanel? _panel;

  bool get _inDiscover => _mobileIndex == 0;

  @override
  void initState() {
    super.initState();
    _loadLocalAvatar();
    _loadDiscoverBookmarks();
  }

  Future<void> _loadLocalAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('local_avatar_path');
    if (mounted && path != null && File(path).existsSync()) {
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
    _discoverLibraryResolver.dispose();
    _discoverFollowSeriesService.dispose();
    _discoverBookmarksNotifier.dispose();
    _discoverFollowStatesNotifier.dispose();
    super.dispose();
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
              foregroundColor: scheme.onError,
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
      if (_showSettings) return;
      setState(() {
        _settingsInitialTab = tabIndex;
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

  // First-run setup opens the same editor as Settings, without making the
  // user scroll past the appearance, language and content-source sections.
  Future<void> _configureTmdb() async {
    final editor = _TmdbSetupForm(
      userId: context.read<auth_provider.AuthProvider>().user?.id,
    );
    if (DesignSystem.isDesktop(context)) {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          constraints: const BoxConstraints(maxWidth: 540),
          child: editor,
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SafeArea(top: false, child: editor),
        ),
      );
    }
  }

  void _showWorkspaceSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? scheme.onError : scheme.onInverseSurface,
          ),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? scheme.error : scheme.inverseSurface,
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
      _selectSection(_AppSection.library);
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

  bool get _canGoBack =>
      _showSettings ||
      _panel != null ||
      (_currentSection == _AppSection.account &&
          (_accountNavigatorKey.currentState?.canPop() ?? false));

  void _handleTopBarBack() {
    if (_showSettings) {
      setState(() => _showSettings = false);
    } else if (_panel != null) {
      setState(() => _panel = null);
    } else if (_currentSection == _AppSection.account) {
      _accountNavigatorKey.currentState?.maybePop();
    }
  }

  void _openDiscoverSearch() => _openPanel(_DiscoverPanel.search);
  void _openDiscoverBookmarks() => _openPanel(_DiscoverPanel.bookmarks);

  void _openPanel(_DiscoverPanel panel) {
    if (DesignSystem.isDesktop(context)) {
      if (_panel != panel) setState(() => _panel = panel);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _buildPanel(panel, embedded: false),
    ));
  }

  Widget _buildPanel(_DiscoverPanel panel, {required bool embedded}) {
    if (panel == _DiscoverPanel.search) {
      return DiscoverSearchPage(
        embedded: embedded,
        tmdbService: _tmdbService,
        onExploreItem: _handleDiscoverExplore,
        resolveLibraryMatches: _resolveDiscoverMatches,
        onQuickPlayMatch: _handleDiscoverQuickPlay,
        onToggleBookmark: _toggleDiscoverBookmark,
        isBookmarked: _isBookmarked,
        bookmarkListenable: _discoverBookmarksNotifier,
        onOpenSettings: _configureTmdb,
      );
    }
    return DiscoverBookmarksPage(
      embedded: embedded,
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
          scrollable: true,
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
      if (_inDiscover) {
        _lastDiscoverSection = section;
      }
      _visitedSections.add(section);
      _showSettings = false;
      _panel = null;
    });
  }

  Widget _buildAddButton() {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      icon: Icon(
        BovaIcons.addOutline,
        color: scheme.primary,
        size: 22,
      ),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(44),
        padding: EdgeInsets.zero,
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
    final initial =
        _profileName(user).characters.firstOrNull?.toUpperCase() ?? '?';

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
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Theme.of(context).colorScheme.surface,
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
    switch (_lastDiscoverSection) {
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
    final l = S.of(context);
    if (_panel == _DiscoverPanel.search) return l.actionSearch;
    if (_panel == _DiscoverPanel.bookmarks) return l.actionBookmarks;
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
    if (_panel == _DiscoverPanel.search) return BovaIcons.searchOutline;
    if (_panel == _DiscoverPanel.bookmarks) return BovaIcons.bookmarkOutline;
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
    if (email == null || email.isEmpty) return S.of(context).profileGuest;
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
        onTap: () => _selectSection(_lastDiscoverSection),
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
    if (_panel != null || _currentSection == _AppSection.account) {
      return const [];
    }

    if (_currentSection == _AppSection.player) {
      return [
        WorkspaceIconButton(
          icon: BovaIcons.searchOutline,
          onPressed: _openDiscoverSearch,
          tooltip: l.actionSearchMedia,
        ),
      ];
    }

    return [
      _buildHomeSourceSelector(),
      const SizedBox(width: 10),
      WorkspaceIconButton(
        icon: BovaIcons.searchOutline,
        onPressed: _openDiscoverSearch,
        tooltip: l.actionSearch,
      ),
      const SizedBox(width: 10),
      WorkspaceIconButton(
        icon: BovaIcons.bookmarkOutline,
        onPressed: _openDiscoverBookmarks,
        tooltip: l.actionBookmarks,
      ),
    ];
  }

  void _syncEmbeddedNavigatorState() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _currentSection == _AppSection.account) setState(() {});
    });
  }

  Widget _buildEmbeddedNavigator({
    required GlobalKey<NavigatorState> navigatorKey,
    required Widget child,
  }) {
    return Navigator(
      key: navigatorKey,
      observers: [
        if (navigatorKey == _accountNavigatorKey)
          _WorkspaceNavigatorObserver(_syncEmbeddedNavigatorState)
      ],
      onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => child),
    );
  }

  Widget _buildDiscoverContent({required bool desktop}) {
    return ListenableBuilder(
      listenable: ContentSourceStore.instance,
      builder: (context, _) {
        final activeSource = ContentSourceStore.instance.activeHomeSource;
        return Column(
          children: [
            if (!desktop && activeSource == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: _buildFeedSwitcher(compact: true),
              ),
            Expanded(
              child: IndexedStack(
                index: activeSource == null
                    ? _discoverFeed.index
                    : DiscoverFeed.values.length,
                children: [
                  for (final feed in DiscoverFeed.values)
                    if (_visitedSections.contains(_sectionForFeed(feed)))
                      DiscoverPage(
                        key: PageStorageKey(feed),
                        feed: feed,
                        tmdbService: _tmdbService,
                        onExploreItem: _handleDiscoverExplore,
                        resolveLibraryMatches: _resolveDiscoverMatches,
                        onQuickPlayMatch: _handleDiscoverQuickPlay,
                        onSaveItem: _handleDiscoverSave,
                        isBookmarked: _isBookmarked,
                        bookmarkListenable: _discoverBookmarksNotifier,
                        onOpenSettings: _configureTmdb,
                        onOpenPlayer: () => _selectSection(_AppSection.player),
                      )
                    else
                      const SizedBox.shrink(),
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

  _AppSection _sectionForFeed(DiscoverFeed feed) => switch (feed) {
        DiscoverFeed.home => _AppSection.discover,
        DiscoverFeed.movies => _AppSection.movies,
        DiscoverFeed.shows => _AppSection.shows,
      };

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
      tooltip: S.of(context).switchHomeSource,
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
              const Expanded(child: Text('TMDB')),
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
              Expanded(child: Text(S.of(context).manageHomeSources)),
            ],
          ),
        ),
      ],
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: compact ? 128 : 196, minHeight: compact ? 44 : 32),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  active?.name ?? 'TMDB',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              const SizedBox(width: 4),
              Icon(CupertinoIcons.chevron_down,
                  size: 12, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeedSwitcher({bool compact = false}) {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final control = CupertinoSlidingSegmentedControl<DiscoverFeed>(
      groupValue: _discoverFeed,
      backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
      thumbColor: scheme.brightness == Brightness.dark
          ? Color.alphaBlend(
              scheme.onSurface.withValues(alpha: 0.19), scheme.surface)
          : Colors.white,
      children: {
        for (final entry in {
          DiscoverFeed.home: l.navHome,
          DiscoverFeed.movies: l.navMovies,
          DiscoverFeed.shows: l.navShows,
        }.entries)
          entry.key: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 8 : 4),
            child: Text(
              entry.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: _discoverFeed == entry.key
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontSize: compact ? 14 : 13,
                    height: 1.25,
                    fontWeight: _discoverFeed == entry.key
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
            ),
          ),
      },
      onValueChanged: (feed) {
        if (feed == null || feed == _discoverFeed) return;
        if (compact) HapticFeedback.selectionClick();
        _selectSection(_sectionForFeed(feed));
      },
    );
    return Align(
      alignment: compact ? Alignment.center : Alignment.centerLeft,
      child: SizedBox(width: compact ? 460 : 300, child: control),
    );
  }

  Widget _buildSections({required bool desktop}) {
    final library = MediaLibraryPage(
      key: _mediaLibraryKey,
      embedded: desktop,
      onSourcesChanged: _discoverMatchFutureCache.clear,
    );
    const account = AccountPage(embedded: true);
    // Keep each section alive after its first visit. In particular, opening
    // Discover shouldn't start the library proxy or refresh the account.
    return IndexedStack(
      index: _mobileIndex,
      sizing: StackFit.expand,
      children: [
        _buildDiscoverContent(desktop: desktop),
        if (_visitedSections.contains(_AppSection.player))
          const PlayerScreen()
        else
          const SizedBox.shrink(),
        if (!_visitedSections.contains(_AppSection.library))
          const SizedBox.shrink()
        else if (desktop)
          _buildEmbeddedNavigator(
              navigatorKey: _libraryNavigatorKey, child: library)
        else
          library,
        if (!_visitedSections.contains(_AppSection.account))
          const SizedBox.shrink()
        else if (desktop)
          _buildEmbeddedNavigator(
              navigatorKey: _accountNavigatorKey, child: account)
        else
          account,
      ],
    );
  }

  List<Widget> _buildMobileTopActions() {
    final l = S.of(context);
    Widget action(IconData icon, String label, VoidCallback onTap) =>
        IconButton(
          tooltip: label,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(44),
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
          icon: Icon(icon, size: 22),
          onPressed: onTap,
        );
    return [
      if (_currentSection == _AppSection.library) ...[
        action(BovaIcons.refreshOutline, l.actionRefreshSync, () {
          _discoverMatchFutureCache.clear();
          _mediaLibraryKey.currentState?.refreshAndSync();
        }),
        _buildAddButton(),
      ] else if (_inDiscover) ...[
        action(BovaIcons.searchOutline, l.actionSearch, _openDiscoverSearch),
        action(BovaIcons.bookmarkOutline, l.actionBookmarks,
            _openDiscoverBookmarks),
      ],
      action(BovaIcons.settingsOutline, l.settingsTitle, _openSettings),
    ];
  }

  Map<ShortcutActivator, VoidCallback> _workspaceShortcuts() {
    SingleActivator command(LogicalKeyboardKey key) => SingleActivator(
          key,
          meta: Platform.isMacOS,
          control: !Platform.isMacOS,
          includeRepeats: false,
        );
    return {
      command(LogicalKeyboardKey.digit1): () =>
          _selectSection(_lastDiscoverSection),
      command(LogicalKeyboardKey.digit2): () =>
          _selectSection(_AppSection.player),
      command(LogicalKeyboardKey.digit3): () =>
          _selectSection(_AppSection.library),
      command(LogicalKeyboardKey.digit4): () =>
          _selectSection(_AppSection.account),
      if (!_showSettings) command(LogicalKeyboardKey.comma): _openSettings,
      if (!_showSettings &&
          _panel == null &&
          (_inDiscover || _currentSection == _AppSection.player))
        command(LogicalKeyboardKey.keyF): _openDiscoverSearch,
      if (_canGoBack) ...{
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            _handleTopBarBack,
        command(LogicalKeyboardKey.bracketLeft): _handleTopBarBack,
      },
    };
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

    return CallbackShortcuts(
      bindings: _workspaceShortcuts(),
      child: FocusScope(
        autofocus: true,
        skipTraversal: true,
        child: Scaffold(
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
                  onLogoutTap: user == null ? null : _confirmAndLogout,
                  onSettingsTap: _openSettings,
                  settingsIcon: BovaIcons.settingsOutline,
                  activeSettingsIcon: BovaIcons.settingsFilled,
                  logoutIcon: CupertinoIcons.square_arrow_right,
                ),
                Expanded(
                  child: Column(
                    children: [
                      // Library routes own the same toolbar, with their current
                      // path/actions. Never stack a generic section bar above it.
                      if (_showSettings ||
                          _currentSection != _AppSection.library)
                        ListenableBuilder(
                          listenable: ContentSourceStore.instance,
                          builder: (context, _) => ShellTopBar(
                            titleWidget: _inDiscover &&
                                    !_canGoBack &&
                                    ContentSourceStore
                                            .instance.activeHomeSource ==
                                        null
                                ? _buildFeedSwitcher()
                                : null,
                            title: _showSettings
                                ? S.of(context).settingsTitle
                                : _sectionTitle(),
                            sectionIcon: _showSettings
                                ? BovaIcons.settingsOutline
                                : _sectionIcon(),
                            onBack: _canGoBack ? _handleTopBarBack : null,
                            actions:
                                _showSettings ? const [] : _buildTopActions(),
                          ),
                        ),
                      Expanded(
                        // Settings are an overlay workspace, not a replacement
                        // for the nested navigators. Keep the current library
                        // folder and playback/discover state alive underneath.
                        child: IndexedStack(
                          sizing: StackFit.expand,
                          index: _showSettings ? 2 : (_panel != null ? 1 : 0),
                          children: [
                            _buildSections(desktop: true),
                            if (_panel case final panel?)
                              _buildPanel(panel, embedded: true)
                            else
                              const SizedBox.shrink(),
                            if (_showSettings)
                              SettingsPage(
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
        ),
      ),
    );
  }

  Widget _buildMobileScaffold() {
    final theme = Theme.of(context);
    final discover = _inDiscover;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (!_inDiscover) {
          _selectSection(_lastDiscoverSection);
          return;
        }
        if (!await _showExitConfirmDialog() || !mounted) return;
        final navigator = Navigator.of(context);
        if (navigator.canPop()) {
          navigator.pop();
        } else if (Platform.isAndroid) {
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        extendBody: true,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: theme.colorScheme.surface,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleSpacing: 16,
          toolbarHeight: 60,
          title: Row(
            children: [
              Flexible(
                flex: 3,
                child: Text(
                  discover ? S.of(context).mobileNavDiscover : _sectionTitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.displayMedium,
                ),
              ),
              if (discover)
                Flexible(
                  flex: 2,
                  child: ListenableBuilder(
                    listenable: ContentSourceStore.instance,
                    builder: (context, _) =>
                        _buildHomeSourceSelector(compact: true),
                  ),
                ),
            ],
          ),
          actions: [..._buildMobileTopActions(), const SizedBox(width: 6)],
        ),
        body: _buildSections(desktop: false),
        bottomNavigationBar: BovaBottomNav(
          currentIndex: _mobileIndex,
          onTap: (index) => _selectSection(switch (index) {
            1 => _AppSection.player,
            2 => _AppSection.library,
            3 => _AppSection.account,
            _ => _lastDiscoverSection,
          }),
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
      ),
    );
  }
}

class _TmdbSetupForm extends StatelessWidget {
  const _TmdbSetupForm({required this.userId});

  final String? userId;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Expanded(
                child: Text(S.of(context).settingsTmdbTitle,
                    style: Theme.of(context).textTheme.headlineSmall)),
            const CloseButton(),
          ]),
          const SizedBox(height: 8),
          TmdbCredentialSettings(userId: userId),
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
