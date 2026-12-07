import 'dart:async';
import 'dart:convert';

import 'package:bova_player_flutter/mpv_android_player_page.dart';
import 'package:bova_player_flutter/player/playback_request.dart';
import 'package:bova_player_flutter/player/playback_session.dart';
import 'package:bova_player_flutter/player/player_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.bovaplayer/mpv');
  final sessions = <PlaybackSession>[];
  final reports = <({String path, Map<String, dynamic> body})>[];
  final saved = <({String? itemId, Duration position})>[];
  final calls = <MethodCall>[];
  Map<String, dynamic>? nativeState;
  Completer<void>? initializeGate;

  setUp(() {
    sessions.clear();
    reports.clear();
    saved.clear();
    calls.clear();
    nativeState = null;
    initializeGate = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'initialize') await initializeGate?.future;
      if (call.method == 'getPlaybackState') return nativeState;
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> emit(String method, Map<String, dynamic> snapshot) async {
    final completion = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall(method, snapshot)),
      (_) => completion.complete(),
    );
    await completion.future;
  }

  Widget page(PlaybackRequest request) => MaterialApp(
        home: MpvAndroidPlayerPage(
          url: request.url,
          title: request.title,
          request: request,
          sessionFactory: (currentRequest) {
            final session = PlaybackSession(
              request: currentRequest,
              client: MockClient((request) async {
                reports.add((
                  path: request.url.path,
                  body: Map<String, dynamic>.from(
                      jsonDecode(request.body) as Map),
                ));
                return http.Response('{}', 200);
              }),
              reportInterval: const Duration(seconds: 1),
              loadPosition: (_) async => null,
              savePosition: (itemId, position, _) async {
                saved.add((itemId: itemId, position: position));
              },
            );
            sessions.add(session);
            return session;
          },
        ),
      );

  PlaybackRequest request({List<PlaybackPlaylistItem>? playlist}) =>
      PlaybackRequest(
        url: playlist?.first.url ??
            'https://fixture/video.mp4?StartTimeTicks=1000000000',
        title: 'fixture',
        itemId: playlist?.first.itemId ?? 'first',
        serverUrl: 'https://fixture',
        accessToken: 'fixture-token',
        playlist: playlist,
        playlistIndex: playlist == null ? null : 0,
      );

  testWidgets(
      'MPV progress updates the absolute timeline and periodic Emby reports',
      (tester) async {
    await tester.pumpWidget(page(request()));
    await tester.pump();
    await emit('onMpvProgress', {
      'positionMs': 12000,
      'durationMs': 500000,
      'isPaused': false,
      'volume': 0.4,
      'playbackRate': 1.5,
    });
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final progress =
        reports.lastWhere((report) => report.path.endsWith('/Progress')).body;
    expect(progress['PositionTicks'], 1120000000);
    expect(progress['PlaybackRate'], 1.5);
    expect(progress['VolumeLevel'], 40);
    expect(saved.last.position, const Duration(seconds: 112));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(sessions.single.hasStopped, isTrue);
  });

  testWidgets(
      'MPV episode changes stop the old session before starting the next',
      (tester) async {
    final playlist = [
      PlaybackPlaylistItem(
          url: 'https://fixture/one.mp4', title: 'one', itemId: 'first'),
      PlaybackPlaylistItem(
          url: 'https://fixture/two.mp4', title: 'two', itemId: 'second'),
    ];
    await tester.pumpWidget(page(request(playlist: playlist)));
    await tester.pump();
    await emit('onMpvProgress',
        {'positionMs': 30000, 'durationMs': 60000, 'playlistIndex': 0});
    await emit('onMpvEpisodeChanged',
        {'positionMs': 0, 'durationMs': 0, 'playlistIndex': 1});
    await emit('onMpvProgress',
        {'positionMs': 5000, 'durationMs': 60000, 'playlistIndex': 1});
    await emit('onMpvClosed',
        {'positionMs': 7000, 'durationMs': 60000, 'playlistIndex': 1});
    await emit('onMpvClosed',
        {'positionMs': 7000, 'durationMs': 60000, 'playlistIndex': 1});
    await tester.pump();
    expect(reports.map((report) => (report.path, report.body['ItemId'])), [
      ('/Sessions/Playing', 'first'),
      ('/Sessions/Playing/Stopped', 'first'),
      ('/Sessions/Playing', 'second'),
      ('/Sessions/Playing/Stopped', 'second'),
    ]);
    expect(reports[1].body['PositionTicks'], 300000000);
    expect(reports.last.body['PositionTicks'], 70000000);
    expect(sessions, hasLength(2));
    expect(sessions.every((session) => session.hasStopped), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'returning from an Android overlay does not close a running player',
      (tester) async {
    await tester.pumpWidget(page(request()));
    await tester.pump();
    nativeState = {'isRunning': true, 'positionMs': 8000, 'durationMs': 60000};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(sessions.single.hasStopped, isFalse);
    expect(sessions.single.value.position, const Duration(seconds: 108));
    nativeState = {'isRunning': false, 'positionMs': 9000, 'durationMs': 60000};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(sessions.single.hasStopped, isTrue);
    expect(sessions.single.value.position, const Duration(seconds: 109));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'late native initialization cannot restart a disposed MPV session',
      (tester) async {
    initializeGate = Completer<void>();
    await tester.pumpWidget(page(request()));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    initializeGate!.complete();
    await tester.pump();
    expect(sessions.single.hasStarted, isFalse);
    expect(sessions.single.hasStopped, isTrue);
    expect(calls.any((call) => call.method == 'dispose'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each native playlist entry keeps its own headers and subtitles',
      (tester) async {
    final playlist = [
      PlaybackPlaylistItem(
        url: 'https://fixture/one.mp4',
        title: 'one',
        httpHeaders: {'Authorization': 'Bearer first'},
        subtitles: [
          {'url': 'https://fixture/one.srt', 'title': 'first'}
        ],
      ),
      PlaybackPlaylistItem(
        url: 'https://fixture/two.mp4',
        title: 'two',
        httpHeaders: {
          'Authorization': 'Bearer second',
          'Referer': 'https://fixture/two'
        },
        subtitles: [
          {'url': 'https://fixture/two.srt', 'language': 'zh'}
        ],
      ),
      PlaybackPlaylistItem(url: 'https://fixture/three.mp4', title: 'three'),
    ];
    await tester.pumpWidget(page(PlaybackRequest(
      url: playlist.first.url,
      title: 'one',
      playlist: playlist,
      playlistIndex: 0,
      httpHeaders: {'Authorization': 'Bearer inherited'},
      accessToken: 'emby-fixture',
    )));
    await tester.pump();
    final params = calls
        .singleWhere((call) => call.method == 'initialize')
        .arguments as Map;
    final entries = params['playlist'] as List;
    expect(entries[0]['httpHeaders'], {
      'Authorization': 'Bearer first',
      'X-Emby-Token': 'emby-fixture',
    });
    expect(entries[1]['httpHeaders'], {
      'Authorization': 'Bearer second',
      'Referer': 'https://fixture/two',
      'X-Emby-Token': 'emby-fixture',
    });
    expect(entries[2]['httpHeaders'], {
      'Authorization': 'Bearer inherited',
      'X-Emby-Token': 'emby-fixture',
    });
    expect(entries[0]['subtitles'], playlist[0].subtitles);
    expect(entries[1]['subtitles'], playlist[1].subtitles);
    expect(entries[2].containsKey('subtitles'), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('MPV initialize forwards Emby credentials and PlayerConfig audio filters',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final config = PlayerConfig();
    await config.setLoudnessNorm(true);
    await config.setEq(true, preset: 'bass');
    await config.setAudioChannels('stereo');
    try {
      await tester.pumpWidget(page(PlaybackRequest(
        url: 'https://fixture/ep1.mkv',
        title: 'Episode 1',
        itemId: 'ep_1',
        serverUrl: 'https://emby.fixture',
        accessToken: 'fixture-token',
        userId: 'user_42',
      )));
      await tester.pump();
      final params = calls
          .singleWhere((call) => call.method == 'initialize')
          .arguments as Map;
      expect(params['itemId'], 'ep_1');
      expect(params['serverUrl'], 'https://emby.fixture');
      expect(params['accessToken'], 'fixture-token');
      expect(params['userId'], 'user_42');
      expect(params['audioChannels'], 'stereo');
      expect(params['audioFilter'], contains('lavfi=[loudnorm='));
      expect(params['audioFilter'], contains('equalizer=f=60:'));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    } finally {
      await config.setLoudnessNorm(false);
      await config.setEq(false, preset: 'flat');
      await config.setAudioChannels('auto');
    }
  });
}
