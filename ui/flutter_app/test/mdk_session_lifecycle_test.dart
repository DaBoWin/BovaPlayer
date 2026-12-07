import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:bova_player_flutter/mdk_player_page.dart';
import 'package:bova_player_flutter/player/playback_request.dart';
import 'package:bova_player_flutter/player/playback_session.dart';

class _ControlledVideoController extends VideoPlayerController {
  final Completer<void>? initializeGate;
  final List<Duration> seeks = [];
  int playCalls = 0;
  int disposeCalls = 0;
  bool closed = false;
  double requestedVolume = 1;
  double requestedRate = 1;

  _ControlledVideoController({this.initializeGate}) : super.networkUrl(Uri.parse('https://fixture/a.mp4'));

  @override
  Future<void> initialize() async {
    if (initializeGate != null) await initializeGate!.future;
    if (closed) return;
    value = const VideoPlayerValue(duration: Duration(seconds: 600), size: Size(1920, 1080), isInitialized: true);
  }
  @override
  Future<void> play() async { playCalls++; if (!closed) value = value.copyWith(isPlaying: true); }
  @override
  Future<void> pause() async { if (!closed) value = value.copyWith(isPlaying: false); }
  @override
  Future<void> seekTo(Duration position) async { seeks.add(position); if (!closed) value = value.copyWith(position: position); }
  @override
  Future<void> setVolume(double volume) async { requestedVolume = volume; }
  @override
  Future<void> setPlaybackSpeed(double speed) async { requestedRate = speed; }
  @override
  Future<void> dispose() async {
    if (closed) return;
    closed = true;
    disposeCalls++;
    await super.dispose();
  }
}

void main() {
  PlaybackSession sessionFor(PlaybackRequest request) => PlaybackSession(request: request,
    loadPosition: (_) async => null, savePosition: (_, __, ___) async {});

  Widget page(PlaybackRequest request, PlaybackSession session, _ControlledVideoController controller, {GlobalKey<MdkPlayerPageState>? key}) => MaterialApp(home: MdkPlayerPage(
    key: key, url: request.url, title: request.title,
    startPosition: request.startPosition, startTimeTicks: request.startTimeTicks,
    httpHeaders: request.httpHeaders, subtitles: request.subtitles,
    playbackRequest: request, playbackSession: session,
    manageWindowLifecycle: false, controllerFactory: (received) {
      expect(received.toJson(), request.toJson());
      return controller;
    },
  ));

  testWidgets('MDK回退保持完整request且仅seek相对流偏移，无2.5秒等待', (tester) async {
    final request = PlaybackRequest(url: 'https://host/a.mp4?StartTimeTicks=1000000000&signature=exact', title: 'fallback',
      startPosition: const Duration(seconds: 100), startTimeTicks: 1000000000,
      resumePosition: const Duration(seconds: 112), httpHeaders: {'Authorization': 'Bearer TOKEN'},
      subtitles: [{'url': 'https://host/captions.srt', 'language': 'zh'}], volume: 0.25, playbackRate: 1.5);
    final session = sessionFor(request);
    final controller = _ControlledVideoController();
    final key = GlobalKey<MdkPlayerPageState>();
    await tester.pumpWidget(page(request, session, controller, key: key));
    await tester.pump();
    expect(controller.playCalls, 1);
    expect(controller.seeks, [const Duration(seconds: 12)]);
    expect(controller.requestedVolume, 0.25);
    expect(controller.requestedRate, 1.5);
    expect(session.value.position, const Duration(seconds: 112));
    expect(session.hasStarted, isTrue);
    expect(key.currentState!.controller, same(controller));
    expect(find.text('01:52'), findsOneWidget);
    expect(find.text('继续播放'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.disposeCalls, 1);
    expect(session.hasStopped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MDK显式普通起点立即seek，不把startTimeTicks当URL偏移', (tester) async {
    final request = PlaybackRequest(url: 'https://host/a.mkv', title: 'explicit',
      startPosition: const Duration(seconds: 40), startTimeTicks: 400000000);
    final controller = _ControlledVideoController();
    await tester.pumpWidget(page(request, sessionFor(request), controller));
    await tester.pump();
    expect(controller.seeks, [const Duration(seconds: 40)]);
    expect(controller.playCalls, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(controller.disposeCalls, 1);
  });

  testWidgets('MDK运行时错误覆盖旧画面并提供退出', (tester) async {
    final request = PlaybackRequest(url: 'https://host/a.mkv', title: 'runtime error');
    final controller = _ControlledVideoController();
    final session = sessionFor(request);
    await tester.pumpWidget(page(request, session, controller));
    await tester.pump();
    controller.value = controller.value.copyWith(errorDescription: 'decoder failed', isBuffering: true);
    await tester.pump();
    expect(find.text('decoder failed'), findsOneWidget);
    expect(find.byType(VideoPlayer), findsNothing);
    expect(find.byKey(const ValueKey('mdk-status-exit')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mdk-status-exit')));
    await tester.pump();
    await tester.pump();
    expect(controller.disposeCalls, 1);
    expect(session.hasStopped, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('MDK initialize晚完成不在已卸载页面play/setState/启动会话', (tester) async {
    final gate = Completer<void>();
    final request = PlaybackRequest(url: 'https://host/a.mkv', title: 'late');
    final session = sessionFor(request);
    final controller = _ControlledVideoController(initializeGate: gate);
    await tester.pumpWidget(page(request, session, controller));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    gate.complete();
    await tester.pump();
    await tester.pump();
    expect(controller.playCalls, 0);
    expect(controller.disposeCalls, 1);
    expect(session.hasStarted, isFalse);
    expect(session.hasStopped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MDK 选择本地或网络外挂 SRT 字幕后按绝对时间轴渲染在画面上', (tester) async {
    final tempDir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('bova_srt_test_'),
    );
    final srtFile = File('${tempDir!.path}/sample.srt');
    await tester.runAsync(() async {
      await srtFile.writeAsString(
        '\uFEFF1\r\n'
        '0:00:05.000 --> 0:00:15.000\r\n'
        '<i>第一行外挂中文字幕</i>\r\n\r\n\r\n'
        '2\r\n'
        '00:00:20,000 --> 00:00:30,000\r\n'
        '第二行字幕\r\n',
      );
    });

    final request = PlaybackRequest(
      url: 'https://host/a.mkv',
      title: 'ext-srt',
      subtitles: [
        {'title': '本地测试字幕', 'language': 'zh', 'url': srtFile.path},
      ],
    );
    final controller = _ControlledVideoController();
    final session = sessionFor(request);
    await tester.pumpWidget(page(request, session, controller));
    await tester.pump();
    await controller.seekTo(const Duration(seconds: 10));
    await tester.pump();

    await tester.tap(find.text('字幕'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('本地测试字幕 (外挂)'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('本地测试字幕 (外挂)'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('第一行外挂中文字幕'), findsOneWidget);

    await controller.seekTo(const Duration(seconds: 25));
    await tester.pump();
    expect(find.text('第二行字幕'), findsOneWidget);

    // 切换为“关闭字幕”应立刻关闭菜单并清除画面外挂字幕，不阻塞 UI
    await tester.tap(find.text('字幕'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('关闭字幕'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('关闭字幕'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('关闭字幕'), findsNothing);
    expect(find.text('第二行字幕'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() => tempDir.delete(recursive: true));
    expect(tester.takeException(), isNull);
  });
}
