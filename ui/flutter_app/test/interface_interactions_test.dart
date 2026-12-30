import 'dart:async';

import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/core/theme/bova_icons.dart';
import 'package:bova_player_flutter/core/widgets/bova_bottom_nav.dart';
import 'package:bova_player_flutter/core/widgets/bova_button.dart';
import 'package:bova_player_flutter/core/widgets/bova_text_field.dart';
import 'package:bova_player_flutter/features/discover/controllers/discover_search_controller.dart';
import 'package:bova_player_flutter/features/discover/models/tmdb_media_item.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_service.dart';
import 'package:bova_player_flutter/features/discover/widgets/discover_bookmark_button.dart';
import 'package:bova_player_flutter/features/discover/widgets/discover_featured_hero.dart';
import 'package:bova_player_flutter/features/discover/widgets/discover_poster_card.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:bova_player_flutter/player/player_start_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _movie = TmdbMediaItem.fromJson({
  'title': 'A very long title for the featured movie',
  'overview':
      'A long description that should wrap instead of pushing the controls off the screen.',
  'release_date': '2026-10-02',
  'vote_average': 8.7,
});

class _SearchService extends Fake implements TmdbService {
  final requests = <String, Completer<List<TmdbMediaItem>>>{};

  @override
  Future<List<TmdbMediaItem>> searchMulti(String query) {
    final request = Completer<List<TmdbMediaItem>>();
    requests[query] = request;
    return request.future;
  }
}

Widget _app(Widget child, {bool dark = false, double scale = 1}) => MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      locale: const Locale('en'),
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
    );

void main() {
  testWidgets('narrow tab bar handles large labels and reduced motion',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(_app(
      SizedBox(
        width: 320,
        child: StatefulBuilder(
            builder: (context, setState) => BovaBottomNav(
                  currentIndex: selected,
                  onTap: (index) => setState(() => selected = index),
                  items: const [
                    BovaBottomNavItem(
                        icon: BovaIcons.homeOutline,
                        activeIcon: BovaIcons.homeFilled,
                        label: 'Discover'),
                    BovaBottomNavItem(
                        icon: BovaIcons.playerOutline,
                        activeIcon: BovaIcons.playerFilled,
                        label: 'Player'),
                    BovaBottomNavItem(
                        icon: BovaIcons.libraryOutline,
                        activeIcon: BovaIcons.libraryFilled,
                        label: 'Library'),
                    BovaBottomNavItem(
                        icon: BovaIcons.personOutline,
                        activeIcon: BovaIcons.personFilled,
                        label: 'Account'),
                  ],
                )),
      ),
      dark: true,
      scale: 1.6,
    ));
    await tester.tap(find.text('Library'));
    await tester.pump();
    expect(selected, 2);
    expect(find.byIcon(BovaIcons.libraryFilled), findsOneWidget);
    expect(tester.widget<AnimatedAlign>(find.byType(AnimatedAlign)).duration,
        Duration.zero);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'featured item supports a separate bookmark action on a small phone',
      (tester) async {
    var saves = 0;
    var opens = 0;
    await tester.pumpWidget(_app(
      SingleChildScrollView(
          child: SizedBox(
        width: 288,
        child: DiscoverFeaturedHero(
          item: _movie,
          backdropUrl: '',
          onPrimaryAction: () => opens++,
          onSecondaryAction: () => saves++,
          quickPlayButtons: const [SizedBox(width: 400, height: 44)],
        ),
      )),
      scale: 1.6,
    ));
    final bookmark = find.byTooltip('Save');
    await tester.ensureVisible(bookmark);
    await tester.tap(bookmark);
    expect(saves, 1);
    expect(opens, 0);
    await tester.ensureVisible(find.text('Open'));
    await tester.tap(find.text('Open'));
    expect(opens, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('poster grid uses scaled captions and keeps independent controls',
      (tester) async {
    var opens = 0;
    var saves = 0;
    await tester.pumpWidget(_app(
      SizedBox(
          width: 288,
          child: CustomScrollView(slivers: [
            DiscoverPosterGrid(
              itemCount: 2,
              itemBuilder: (_, index) => DiscoverPosterCard(
                item: _movie,
                posterUrl: '',
                onTap: () => opens++,
                overlayAction: DiscoverBookmarkButton(
                    isActive: true, onTap: () => saves++),
                quickPlayButtons: const [SizedBox(height: 36)],
              ),
            ),
          ])),
      scale: 1.8,
    ));
    await tester.tap(find.byTooltip('Remove bookmark').first);
    expect(saves, 1);
    expect(opens, 0);
    await tester.tap(find.text(_movie.title).first);
    expect(opens, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard form traversal and submit do not shift the inputs',
      (tester) async {
    String? submitted;
    await tester.pumpWidget(_app(Column(children: [
      const BovaTextField(textInputAction: TextInputAction.next),
      BovaTextField(
        textInputAction: TextInputAction.done,
        onSubmitted: (value) => submitted = value,
      ),
    ])));
    final first = find.byType(TextField).first;
    final last = find.byType(TextField).last;
    final before = tester.getRect(last);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(tester.getRect(last), before);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(last).focusNode!.hasFocus, isTrue);
    await tester.enterText(last, 'fixture');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(submitted, 'fixture');
  });

  testWidgets('player accepts a link via Go and never opens an empty value',
      (tester) async {
    String? opened;
    await tester.pumpWidget(_app(
      PlayerStartView(
        isPicking: false,
        errorMessage: null,
        recentFiles: const [],
        onPickFile: () {},
        onOpen: (value) => opened = value,
      ),
      dark: true,
    ));
    await tester.tap(find.widgetWithText(BovaButton, 'Open URL'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Open'))
            .onPressed,
        isNull);
    await tester.enterText(
        find.byType(TextField), '  https://fixture.invalid/movie  ');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(opened, 'https://fixture.invalid/movie');
    expect(tester.takeException(), isNull);
  });

  test('new search, clear and dispose invalidate earlier network responses',
      () async {
    final service = _SearchService();
    final controller = DiscoverSearchController(service: service);
    controller.updateQuery('a');
    final first = controller.searchNow();
    controller.updateQuery('b');
    final second = controller.searchNow();
    service.requests['b']!.complete([_movie]);
    await second;
    service.requests['a']!.complete([]);
    await first;
    expect(controller.results.single, _movie);
    controller.updateQuery('c');
    final third = controller.searchNow();
    controller.updateQuery('');
    service.requests['c']!.complete([_movie]);
    await third;
    expect(controller.results, isEmpty);
    controller.updateQuery('d');
    final last = controller.searchNow();
    controller.dispose();
    service.requests['d']!.complete([_movie]);
    await last;
  });
}
