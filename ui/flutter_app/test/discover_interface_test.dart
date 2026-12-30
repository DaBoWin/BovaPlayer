import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:bova_player_flutter/core/providers/locale_provider.dart';
import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/core/widgets/bova_button.dart';
import 'package:bova_player_flutter/features/discover/models/discover_feed.dart';
import 'package:bova_player_flutter/features/discover/models/discover_section.dart';
import 'package:bova_player_flutter/features/discover/models/tmdb_media_item.dart';
import 'package:bova_player_flutter/features/discover/pages/discover_bookmarks_page.dart';
import 'package:bova_player_flutter/features/discover/pages/discover_page.dart';
import 'package:bova_player_flutter/features/discover/pages/discover_search_page.dart';
import 'package:bova_player_flutter/features/auth/domain/entities/user.dart';
import 'package:bova_player_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:bova_player_flutter/features/discover/services/discover_follow_series_service.dart';
import 'package:bova_player_flutter/features/discover/services/discover_library_resolver_service.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_credentials.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_service.dart';
import 'package:bova_player_flutter/features/discover/widgets/discover_empty_state.dart';
import 'package:bova_player_flutter/features/media_library/models/media_source.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoSearchTextField;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tvItem = TmdbMediaItem(
  id: 1001,
  mediaType: 'tv',
  title: 'Fixture Show',
  originalTitle: 'Fixture Show',
  overview: 'A show used by offline widget tests.',
  posterPath: '/fixture-tv.jpg',
  backdropPath: '/fixture-tv-backdrop.jpg',
  releaseDate: '2024-02-01',
  voteAverage: 8.1,
  voteCount: 100,
  genreIds: <int>[18],
  popularity: 42,
);

const _movieItem = TmdbMediaItem(
  id: 2002,
  mediaType: 'movie',
  title: 'Fixture Movie',
  originalTitle: 'Fixture Movie',
  overview: 'A movie used by offline widget tests.',
  posterPath: '/fixture-movie.jpg',
  backdropPath: '/fixture-movie-backdrop.jpg',
  releaseDate: '2025-05-09',
  voteAverage: 7.4,
  voteCount: 80,
  genreIds: <int>[28],
  popularity: 31,
);

/// Never touches the network: every request is completed by the test.
class _ControlledTmdbService extends Fake implements TmdbService {
  _ControlledTmdbService({this.configured = true});

  final bool configured;
  DiscoverPayload? nextPayload;
  Object? nextError;
  final payloadCompleters = <Completer<DiscoverPayload>>[];
  final searchCompleters = <Completer<List<TmdbMediaItem>>>[];
  int fetchCalls = 0;
  int searchCalls = 0;

  @override
  bool get isConfigured => configured;

  @override
  String imageUrl(String? path, {String size = 'w780'}) => '';

  @override
  Future<DiscoverPayload> fetchPayload(DiscoverFeed feed) {
    fetchCalls++;
    if (nextError != null) {
      final error = nextError!;
      nextError = null;
      return Future<DiscoverPayload>.error(error);
    }
    if (nextPayload != null) {
      final payload = nextPayload!;
      nextPayload = null;
      return Future<DiscoverPayload>.value(payload);
    }
    final completer = Completer<DiscoverPayload>();
    payloadCompleters.add(completer);
    return completer.future;
  }

  @override
  Future<List<TmdbMediaItem>> searchMulti(String query) {
    searchCalls++;
    if (nextError != null) {
      final error = nextError!;
      nextError = null;
      return Future<List<TmdbMediaItem>>.error(error);
    }
    final completer = Completer<List<TmdbMediaItem>>();
    searchCompleters.add(completer);
    return completer.future;
  }
}

const _embySource = MediaSource(
  id: 'emby-fixture',
  name: 'Fixture Emby',
  type: SourceType.emby,
  url: 'https://emby.invalid',
  username: 'fixture',
  password: '',
);

List<DiscoverLibraryMatch> _matchedSeries(TmdbMediaItem item) => [
      DiscoverLibraryMatch(
        source: _embySource,
        itemId: 'series-1',
        itemName: item.title,
        itemType: 'Series',
        score: 1,
        matchedByTmdbId: true,
        responseTimeMs: 12,
      ),
    ];

class _FixtureAuth extends Fake with ChangeNotifier implements AuthProvider {
  @override
  String? get errorMessage => null;
  @override
  User? get user => null;
  @override
  Future<void> refreshUser() async {}
  @override
  bool get isAuthenticated => false;
}

Widget _app(
  Widget child, {
  bool dark = false,
  double scale = 1,
  Locale locale = const Locale('en'),
}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => _FixtureAuth()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
      ],
      child: MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        locale: locale,
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(body: child),
      ),
    );

Future<void> _setView(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Finds the [FocusNode] owned by the first [Focus] widget below [finder].
FocusNode? _focusNodeFor(Finder finder) {
  final focus = find.descendant(of: finder, matching: find.byType(Focus));
  final elements = focus.evaluate();
  if (elements.isEmpty) return null;
  return (elements.first.widget as Focus).focusNode;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TmdbCredentials.resetForTest();
    dotenv.testLoad(
      fileInput:
          'TMDB_READ_ACCESS_TOKEN=\nTMDB_API_KEY=\nTMDB_BASE_URL=https://api.themoviedb.org/3\nTMDB_LANGUAGE=en-US',
    );
  });

  testWidgets('first-run welcome offers configure and player actions',
      (tester) async {
    var configure = 0;
    var player = 0;
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () => configure++,
        onOpenPlayer: () => player++,
      ),
    ));
    await tester.pumpAndSettle();

    final l = S.of(tester.element(find.byType(DiscoverPage)));
    expect(find.text(l.discoverTmdbCredentials('Discover')), findsOneWidget);
    expect(find.text(l.discoverTmdbCredentialsHint), findsOneWidget);

    final configureButton =
        find.byKey(const ValueKey('discover-configure-tmdb'));
    expect(configureButton, findsOneWidget);
    expect(find.text(l.discoverOpenPlayer), findsOneWidget);
    expect(find.byType(DiscoverEmptyState), findsOneWidget);

    await tester.tap(configureButton);
    expect(configure, 1);
    expect(player, 0);

    await tester.tap(find.text(l.discoverOpenPlayer));
    expect(player, 1);
    expect(configure, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first-run welcome falls back to the settings route',
      (tester) async {
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('discover-configure-tmdb')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('first-run welcome uses the feed-specific title for movies',
      (tester) async {
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.movies,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () {},
        onOpenPlayer: () {},
      ),
    ));
    await tester.pumpAndSettle();
    final l = S.of(tester.element(find.byType(DiscoverPage)));
    expect(find.text(l.discoverTmdbCredentials('Movies')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('discover-configure-tmdb')), findsOneWidget);
  });

  testWidgets('welcome fits a narrow phone with large text', (tester) async {
    await _setView(tester, const Size(288, 560));
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () {},
        onOpenPlayer: () {},
      ),
      scale: 1.8,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Set Up TMDB'), findsOneWidget);
    expect(find.text('Open Player'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome scrolls to both actions in a short landscape window',
      (tester) async {
    var configure = 0;
    var player = 0;
    await _setView(tester, const Size(640, 320));
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () => configure++,
        onOpenPlayer: () => player++,
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The primary action is reachable after scrolling the compact layout.
    final configureButton =
        find.byKey(const ValueKey('discover-configure-tmdb'));
    await tester.scrollUntilVisible(configureButton, 80,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(configureButton);
    await tester.pump();
    expect(configure, 1);
    expect(player, 0);

    final openPlayer = find.byKey(const ValueKey('discover-open-player'));
    await tester.scrollUntilVisible(openPlayer, 80,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(openPlayer);
    await tester.pump();
    expect(player, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome keeps actions above the keyboard on a phone',
      (tester) async {
    var configure = 0;
    await _setView(tester, const Size(390, 844));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () => configure++,
        onOpenPlayer: () {},
      ),
      scale: 1.3,
    ));
    await tester.pumpAndSettle();
    final configureButton =
        find.byKey(const ValueKey('discover-configure-tmdb'));
    await tester.ensureVisible(configureButton);
    await tester.pumpAndSettle();
    await tester.tap(configureButton);
    await tester.pump();
    expect(configure, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome respects the dark theme and exposes no decorative text',
      (tester) async {
    await _setView(tester, const Size(390, 844));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () {},
        onOpenPlayer: () {},
      ),
      dark: true,
    ));
    await tester.pumpAndSettle();
    expect(find.byType(DiscoverEmptyState), findsOneWidget);
    final theme = Theme.of(tester.element(find.byType(DiscoverPage)));
    expect(theme.brightness, Brightness.dark);
    expect(find.bySemanticsLabel('Set Up TMDB'), findsOneWidget);
    expect(find.bySemanticsLabel('Open Player'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('keyboard tab reaches both first-run actions', (tester) async {
    final handle = tester.ensureSemantics();
    var configure = 0;
    var player = 0;
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(
        feed: DiscoverFeed.home,
        tmdbService: _ControlledTmdbService(configured: false),
        onOpenSettings: () => configure++,
        onOpenPlayer: () => player++,
      ),
    ));
    await tester.pumpAndSettle();

    // Tab until the primary action owns the keyboard focus.
    var focusedConfigure = false;
    for (var i = 0; i < 8 && !focusedConfigure; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      focusedConfigure = tester.binding.focusManager.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<BovaButton>()
              ?.key ==
          const ValueKey('discover-configure-tmdb');
    }
    expect(focusedConfigure, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(configure, 1);
    expect(player, 0);

    // Continue to the secondary action and activate it with the keyboard.
    var focusedPlayer = false;
    for (var i = 0; i < 8 && !focusedPlayer; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      focusedPlayer = tester.binding.focusManager.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<BovaButton>()
              ?.key ==
          const ValueKey('discover-open-player');
    }
    expect(focusedPlayer, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(player, 1);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('configured feed with no items shows a friendly empty state',
      (tester) async {
    final service = _ControlledTmdbService()
      ..nextPayload = const DiscoverPayload(
        featured: null,
        wallItems: [],
        sections: [],
      );
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(feed: DiscoverFeed.home, tmdbService: service),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(DiscoverEmptyState), findsOneWidget);
    expect(find.text('No results'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(CustomScrollView), findsNothing);
  });

  testWidgets('a failed feed never renders the raw exception message',
      (tester) async {
    final service = _ControlledTmdbService()
      ..nextError = Exception('TMDB request failed (503)');
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(feed: DiscoverFeed.home, tmdbService: service),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load discover feed'), findsOneWidget);
    expect(find.textContaining('TMDB request failed'), findsNothing);
    expect(find.text('Cannot reach TMDB. Check your network.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byType(DiscoverEmptyState), findsOneWidget);
  });

  testWidgets('retry on a failed feed triggers a fresh request',
      (tester) async {
    final service = _ControlledTmdbService()..nextError = Exception('offline');
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverPage(feed: DiscoverFeed.home, tmdbService: service),
    ));
    await tester.pumpAndSettle();
    expect(service.fetchCalls, 1);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(service.fetchCalls, 2);
    service.payloadCompleters.last.complete(
      const DiscoverPayload(
        featured: _movieItem,
        wallItems: [_movieItem],
        sections: [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fixture Movie'), findsWidgets);
  });

  testWidgets('search shows setup prompt when TMDB is not configured',
      (tester) async {
    var opened = 0;
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverSearchPage(
        tmdbService: _ControlledTmdbService(configured: false),
        onExploreItem: (_) async {},
        resolveLibraryMatches: (_) async => const [],
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async {},
        isBookmarked: (_) => false,
        onOpenSettings: () => opened++,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Set up search'), findsOneWidget);
    expect(find.text('Set Up TMDB'), findsOneWidget);
    await tester.tap(find.text('Set Up TMDB'));
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search prompt and result states are scrollable and readable',
      (tester) async {
    final service = _ControlledTmdbService();
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverSearchPage(
        tmdbService: service,
        onExploreItem: (_) async {},
        resolveLibraryMatches: (_) async => const [],
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async {},
        isBookmarked: (_) => false,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Start searching'), findsOneWidget);
    expect(find.byType(CupertinoSearchTextField), findsOneWidget);

    // Typing schedules the controller's debounce; advance to fire the search.
    await tester.enterText(find.byType(CupertinoSearchTextField), 'fixture');
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.searchCalls, 1);
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);

    service.searchCompleters.last.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('No results'), findsOneWidget);
    expect(find.text('Try another title, original name, or shorter keyword.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search failure shows a friendly message and retry works',
      (tester) async {
    final service = _ControlledTmdbService()..nextError = Exception('socket');
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverSearchPage(
        tmdbService: service,
        onExploreItem: (_) async {},
        resolveLibraryMatches: (_) async => const [],
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async {},
        isBookmarked: (_) => false,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoSearchTextField), 'fixture');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load discover feed'), findsOneWidget);
    expect(find.textContaining('socket'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(service.searchCalls, 2);
  });

  testWidgets('search result bookmark and tap remain independent',
      (tester) async {
    final service = _ControlledTmdbService();
    final bookmarked = <TmdbMediaItem>[];
    var explores = 0;
    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(
      DiscoverSearchPage(
        tmdbService: service,
        onExploreItem: (_) async => explores++,
        resolveLibraryMatches: (_) async => const [],
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (item) async {
          bookmarked.add(item);
        },
        isBookmarked: (item) => bookmarked.contains(item),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoSearchTextField), 'fixture');
    await tester.pump(const Duration(milliseconds: 400));
    service.searchCompleters.last.complete(const [_tvItem]);
    await tester.pumpAndSettle();

    expect(find.text('Fixture Show'), findsOneWidget);
    await tester.tap(find.byTooltip('Save'));
    await tester.pumpAndSettle();
    expect(bookmarked, [_tvItem]);
    expect(explores, 0);

    await tester.tap(find.text('Fixture Show'));
    await tester.pumpAndSettle();
    expect(explores, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bookmarks empty state explains how to save a title',
      (tester) async {
    await _setView(tester, const Size(390, 844));
    final bookmarks = ValueNotifier<List<TmdbMediaItem>>(const []);
    final follows =
        ValueNotifier<Map<String, DiscoverFollowSeriesState>>(const {});
    addTearDown(bookmarks.dispose);
    addTearDown(follows.dispose);
    await tester.pumpWidget(_app(
      DiscoverBookmarksPage(
        bookmarksListenable: bookmarks,
        followStatesListenable: follows,
        imageBuilder: (_, {size = 'w780'}) => '',
        onExploreItem: (_) async {},
        resolveLibraryMatches: (_) async => const [],
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async {},
        onToggleFollowSeries: (_) async {},
        canFollowItem: (_, [__]) => false,
        isBookmarked: (_) => true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No bookmarks yet'), findsOneWidget);
    expect(
        find.text(
            'Tap the bookmark on a poster or search result to save it here.'),
        findsOneWidget);
    expect(find.byType(DiscoverEmptyState), findsOneWidget);
  });

  testWidgets('following a series toggles without opening the poster',
      (tester) async {
    final bookmarks = ValueNotifier<List<TmdbMediaItem>>(const [_tvItem]);
    final follows = ValueNotifier<Map<String, DiscoverFollowSeriesState>>(
      const {'tv-1001': DiscoverFollowSeriesState(isFollowing: true)},
    );
    addTearDown(bookmarks.dispose);
    addTearDown(follows.dispose);
    var explores = 0;
    var unfollows = 0;
    var bookmarkToggles = 0;
    await _setView(tester, const Size(900, 900));
    await tester.pumpWidget(_app(
      DiscoverBookmarksPage(
        embedded: true,
        bookmarksListenable: bookmarks,
        followStatesListenable: follows,
        imageBuilder: (_, {size = 'w780'}) => '',
        onExploreItem: (_) async => explores++,
        resolveLibraryMatches: (item) async => _matchedSeries(item),
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async => bookmarkToggles++,
        onToggleFollowSeries: (item) async {
          unfollows++;
          follows.value = {
            'tv-1001': const DiscoverFollowSeriesState(isFollowing: false),
          };
        },
        canFollowItem: (item, [matches]) => item.mediaType == 'tv',
        isBookmarked: (_) => true,
      ),
    ));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('discover-follow-toggle-tv-1001'));
    expect(toggle, findsOneWidget);
    final semantics = tester.getSemantics(toggle);
    expect(semantics.flagsCollection.isToggled, Tristate.isTrue);
    expect(semantics.label, contains('Following'));

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(unfollows, 1);
    expect(explores, 0);
    expect(bookmarkToggles, 0);

    // After the state flips to not-following the chip reads "Follow".
    final followButton = find.text('Follow');
    expect(followButton, findsOneWidget);
    expect(
        tester
            .getSemantics(
                find.byKey(const ValueKey('discover-follow-toggle-tv-1001')))
            .flagsCollection
            .isToggled,
        Tristate.isFalse);

    await tester.tap(followButton);
    await tester.pumpAndSettle();
    expect(unfollows, 2);
    expect(explores, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard can activate the follow toggle independently',
      (tester) async {
    final handle = tester.ensureSemantics();
    final bookmarks = ValueNotifier<List<TmdbMediaItem>>(const [_tvItem]);
    final follows = ValueNotifier<Map<String, DiscoverFollowSeriesState>>(
      const {'tv-1001': DiscoverFollowSeriesState(isFollowing: true)},
    );
    addTearDown(bookmarks.dispose);
    addTearDown(follows.dispose);
    var explores = 0;
    var toggles = 0;
    await _setView(tester, const Size(900, 900));
    await tester.pumpWidget(_app(
      DiscoverBookmarksPage(
        embedded: true,
        bookmarksListenable: bookmarks,
        followStatesListenable: follows,
        imageBuilder: (_, {size = 'w780'}) => '',
        onExploreItem: (_) async => explores++,
        resolveLibraryMatches: (_) async => const [],
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async {},
        onToggleFollowSeries: (_) async => toggles++,
        canFollowItem: (item, [matches]) => item.mediaType == 'tv',
        isBookmarked: (_) => true,
      ),
    ));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('discover-follow-toggle-tv-1001'));
    final node = tester.getSemantics(toggle);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    // Screen reader activation follows the same callback as a tap.
    tester.binding.pipelineOwner.semanticsOwner!
        .performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(toggles, 1);

    // Keyboard focus reaches the chip through its own focus node.
    final focusNode = _focusNodeFor(toggle);
    expect(focusNode, isNotNull);
    focusNode!.requestFocus();
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(toggles, 2);
    expect(explores, 0);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('dark theme bookmarks keep controls legible with long titles',
      (tester) async {
    final bookmarks = ValueNotifier<List<TmdbMediaItem>>(const [
      TmdbMediaItem(
        id: 1002,
        mediaType: 'tv',
        title: 'An extremely long series title that needs to wrap or truncate',
        originalTitle: 'Long fixture',
        overview: '',
        posterPath: null,
        backdropPath: null,
        releaseDate: '2026-01-01',
        voteAverage: 9.0,
        voteCount: 10,
        genreIds: <int>[],
        popularity: 1,
      ),
    ]);
    final follows = ValueNotifier<Map<String, DiscoverFollowSeriesState>>(
      const {
        'tv-1002': DiscoverFollowSeriesState(
          isFollowing: true,
          hasNewEpisodes: true,
        ),
      },
    );
    addTearDown(bookmarks.dispose);
    addTearDown(follows.dispose);
    await _setView(tester, const Size(360, 720));
    await tester.pumpWidget(_app(
      DiscoverBookmarksPage(
        embedded: true,
        bookmarksListenable: bookmarks,
        followStatesListenable: follows,
        imageBuilder: (_, {size = 'w780'}) => '',
        onExploreItem: (_) async {},
        resolveLibraryMatches: (item) async => _matchedSeries(item),
        onQuickPlayMatch: (_, __) async {},
        onToggleBookmark: (_) async {},
        onToggleFollowSeries: (_) async {},
        canFollowItem: (item, [matches]) => item.mediaType == 'tv',
        isBookmarked: (_) => true,
      ),
      dark: true,
      scale: 1.8,
    ));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('An extremely long series title'), findsOneWidget);
    expect(find.text('New episode'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('embedded and standalone pages keep their own scaffolding',
      (tester) async {
    final bookmarks = ValueNotifier<List<TmdbMediaItem>>(const []);
    final follows =
        ValueNotifier<Map<String, DiscoverFollowSeriesState>>(const {});
    addTearDown(bookmarks.dispose);
    addTearDown(follows.dispose);

    Widget page({required bool embedded}) => DiscoverBookmarksPage(
          embedded: embedded,
          bookmarksListenable: bookmarks,
          followStatesListenable: follows,
          imageBuilder: (_, {size = 'w780'}) => '',
          onExploreItem: (_) async {},
          resolveLibraryMatches: (_) async => const [],
          onQuickPlayMatch: (_, __) async {},
          onToggleBookmark: (_) async {},
          onToggleFollowSeries: (_) async {},
          canFollowItem: (_, [__]) => false,
          isBookmarked: (_) => true,
        );

    await _setView(tester, const Size(390, 844));
    await tester.pumpWidget(_app(page(embedded: true)));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(DiscoverEmptyState), findsOneWidget);

    await tester.pumpWidget(_app(page(embedded: false)));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Bookmarks'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty state stays centered and fits a tiny height',
      (tester) async {
    await _setView(tester, const Size(320, 180));
    await tester.pumpWidget(_app(
      const DiscoverEmptyState(
        title: 'No bookmarks yet',
        subtitle:
            'Tap the bookmark on a poster or search result to save it here.',
      ),
      scale: 1.6,
    ));
    await tester.pumpAndSettle();
    expect(find.text('No bookmarks yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('discover library match helper stays offline', () {
    final matches = _matchedSeries(_tvItem);
    expect(matches.single.matchedByTmdbId, isTrue);
    expect(matches.single.source.type, SourceType.emby);
  });
}
