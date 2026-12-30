import 'package:bova_player_flutter/core/theme/app_theme.dart';
import 'package:bova_player_flutter/core/widgets/bova_button.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:bova_player_flutter/player/player_start_view.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(
  Widget child, {
  bool dark = false,
  double scale = 1,
  Size? surface,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    locale: locale,
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(scale),
        disableAnimations: true,
        padding: padding,
        viewInsets: viewInsets,
      ),
      child: child!,
    ),
    home: Scaffold(
      body: surface == null
          ? child
          : Center(child: SizedBox.fromSize(size: surface, child: child)),
    ),
  );
}

Widget _start({
  bool isPicking = false,
  String? errorMessage,
  List<String> recentFiles = const [],
  ValueChanged<String>? onOpen,
  VoidCallback? onPickFile,
  bool mobile = false,
}) {
  return PlayerStartView(
    isPicking: isPicking,
    errorMessage: errorMessage,
    recentFiles: recentFiles,
    onPickFile: onPickFile ?? () {},
    onOpen: onOpen ?? (_) {},
    mobile: mobile,
  );
}

FilledButton _openButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Open'));

Future<void> _openDialog(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(BovaButton, 'Open URL'));
  await tester.pumpAndSettle();
  expect(find.byType(TextField), findsOneWidget);
}

void main() {
  group('link validation', () {
    test('accepts supported schemes with a host', () {
      expect(isPlayerNetworkTarget('http://example.com/a.mp4'), isTrue);
      expect(
          isPlayerNetworkTarget('https://example.com/a.mp4?token=1'), isTrue);
      expect(isPlayerNetworkTarget('rtsp://cam.example.com:554/live'), isTrue);
      expect(
          isPlayerNetworkTarget('rtmp://cdn.example.com/app/stream'), isTrue);
      expect(isPlayerNetworkTarget('HTTPS://EXAMPLE.COM/a'), isTrue);
    });

    test('rejects missing hosts, other schemes and plain text', () {
      for (final value in [
        '',
        '   ',
        'not a link',
        'movie.mkv',
        'file:///Users/me/movie.mkv',
        'http://',
        'https:///path',
        'ftp://example.com/a.mp4',
        'smb://example.com/share/a.mp4',
        'http:example.com',
        '://example.com',
        'http://exa mple.com/a',
      ]) {
        expect(isPlayerNetworkTarget(value), isFalse, reason: value);
      }
    });

    test('display names hide query, fragment and credentials', () {
      expect(
        playerDisplayName(
            'https://user:pass@example.com:8443/vod/movie.mp4?token=secret#t=3'),
        'movie.mp4',
      );
      expect(playerDisplayName('rtsp://10.0.0.2/live/cam1'), 'cam1');
      expect(playerDisplayName('https://example.com/'), 'example.com');
      expect(playerDisplayName('/Users/me/Films/Train.mp4'), 'Train.mp4');
    });
  });

  group('open link dialog', () {
    testWidgets('submit is disabled while empty and accepts Enter',
        (tester) async {
      String? opened;
      await tester.pumpWidget(_app(_start(onOpen: (value) => opened = value)));
      await _openDialog(tester);

      expect(_openButton(tester).onPressed, isNull);

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(_openButton(tester).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(opened, isNull);

      await tester.enterText(
          find.byType(TextField), '  https://fixture.invalid/movie  ');
      await tester.pump();
      expect(_openButton(tester).onPressed, isNotNull);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(opened, 'https://fixture.invalid/movie');
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('submit button opens a valid link', (tester) async {
      String? opened;
      await tester.pumpWidget(_app(_start(onOpen: (value) => opened = value)));
      await _openDialog(tester);
      await tester.enterText(
          find.byType(TextField), 'rtmp://fixture.invalid/live/show');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Open'));
      await tester.pumpAndSettle();
      expect(opened, 'rtmp://fixture.invalid/live/show');
    });

    testWidgets('cancel closes without opening', (tester) async {
      String? opened;
      await tester.pumpWidget(_app(_start(onOpen: (value) => opened = value)));
      await _openDialog(tester);
      await tester.enterText(
          find.byType(TextField), 'https://fixture.invalid/movie');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(opened, isNull);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('invalid input shows inline feedback and recovers after edit',
        (tester) async {
      String? opened;
      await tester.pumpWidget(_app(_start(onOpen: (value) => opened = value)));
      await _openDialog(tester);

      await tester.enterText(find.byType(TextField), 'just some text');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();

      expect(opened, isNull);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Enter a valid HTTP, HTTPS, RTSP or RTMP link.'),
          findsOneWidget);
      expect(_openButton(tester).onPressed, isNotNull);

      await tester.enterText(
          find.byType(TextField), 'https://fixture.invalid/movie');
      await tester.pump();
      expect(find.text('Enter a valid HTTP, HTTPS, RTSP or RTMP link.'),
          findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Open'));
      await tester.pumpAndSettle();
      expect(opened, 'https://fixture.invalid/movie');
    });

    testWidgets('clear button empties the field and disables submit',
        (tester) async {
      await tester.pumpWidget(_app(_start()));
      await _openDialog(tester);
      await tester.enterText(find.byType(TextField), 'not a link');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid HTTP, HTTPS, RTSP or RTMP link.'),
          findsOneWidget);

      await tester.tap(find.byIcon(CupertinoIcons.clear_circled_solid).first);
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty);
      expect(find.text('Enter a valid HTTP, HTTPS, RTSP or RTMP link.'),
          findsNothing);
      expect(_openButton(tester).onPressed, isNull);
    });

    testWidgets('localized invalid feedback in Chinese', (tester) async {
      await tester.pumpWidget(_app(_start(), locale: const Locale('zh')));
      await tester.tap(find.widgetWithText(BovaButton, '打开网络链接'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'not a link');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(find.text('请输入有效的 HTTP、HTTPS、RTSP 或 RTMP 链接。'), findsOneWidget);
    });
  });

  group('narrow layout', () {
    testWidgets('small phone with large text keeps actions reachable',
        (tester) async {
      String? opened;
      var picked = 0;
      await tester.pumpWidget(_app(
        _start(
          recentFiles: const [
            'https://user:pass@fixture.invalid:8443/vod/Mountain.mov?token=secret#t=4',
            '/Users/me/Films/Train.mp4',
          ],
          onOpen: (value) => opened = value,
          onPickFile: () => picked++,
        ),
        dark: true,
        scale: 2.0,
        surface: const Size(320, 568),
      ));

      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.widgetWithText(BovaButton, 'Open URL'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(BovaButton, 'Open URL'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextField), 'https://fixture.invalid/movie');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(opened, 'https://fixture.invalid/movie');

      await tester
          .ensureVisible(find.widgetWithText(BovaButton, 'Select Video File'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(BovaButton, 'Select Video File'));
      expect(picked, 1);

      await tester.ensureVisible(find.text('Mountain.mov'));
      await tester.pumpAndSettle();
      expect(find.textContaining('token=secret'), findsNothing);
      expect(find.textContaining('user:pass'), findsNothing);
      expect(find.text('fixture.invalid:8443'), findsOneWidget);
      await tester.tap(find.text('Mountain.mov'));
      expect(opened, contains('token=secret'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('short landscape viewport with keyboard scrolls to the field',
        (tester) async {
      await tester.pumpWidget(_app(
        _start(
          recentFiles: const ['/Users/me/Films/Train.mp4'],
          mobile: true,
        ),
        surface: const Size(640, 320),
        padding: const EdgeInsets.only(bottom: 16),
        viewInsets: const EdgeInsets.only(bottom: 180),
      ));
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(BovaButton, 'Open URL'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('file and link recents are visually distinguishable',
        (tester) async {
      await tester.pumpWidget(_app(
        _start(recentFiles: const [
          'https://fixture.invalid/vod/Movie.mp4?token=abc',
          '/Users/me/Films/Train.mp4',
        ]),
      ));
      expect(find.text('Movie.mp4'), findsOneWidget);
      expect(find.text('fixture.invalid'), findsOneWidget);
      expect(find.text('Train.mp4'), findsOneWidget);
      expect(find.text('/Users/me/Films/Train.mp4'), findsOneWidget);
      final list = find
          .ancestor(
            of: find.text('Movie.mp4'),
            matching: find.byType(Material),
          )
          .first;
      expect(
          find.descendant(of: list, matching: find.byIcon(CupertinoIcons.link)),
          findsOneWidget);
      expect(
          find.descendant(of: list, matching: find.byIcon(CupertinoIcons.film)),
          findsOneWidget);
      expect(find.textContaining('token=abc'), findsNothing);
    });

    testWidgets('error message is announced and shown', (tester) async {
      await tester.pumpWidget(_app(
        _start(errorMessage: 'Playback failed: fixture'),
        dark: true,
      ));
      expect(find.text('Playback failed: fixture'), findsOneWidget);
      final semantics = tester.widget<Semantics>(
        find
            .ancestor(
              of: find.text('Playback failed: fixture'),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(semantics.properties.liveRegion, isTrue);
    });
  });
}
