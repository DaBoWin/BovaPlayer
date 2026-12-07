import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:bova_player_flutter/player/native_av_player_controller.dart';
import 'package:bova_player_flutter/player/playback_coordinator.dart';
import 'package:bova_player_flutter/player/playback_request.dart';
import 'package:bova_player_flutter/player/playback_router.dart';
import 'package:bova_player_flutter/player/playback_session.dart';
import 'package:bova_player_flutter/unified_player_page.dart';

import 'support/native_av_mock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockAvHost host;
  final coordinators = <PlaybackCoordinator>[];
  var widgetTestActive = false;
  setUp(() { widgetTestActive = false; host = MockAvHost()..install(); });
  tearDown(() async {
    for (final coordinator in coordinators) {
      if (widgetTestActive) {
        // Widget 用例已在 FakeAsync 内 pump 卸载；不要在外层 zone await
        // 一个在 FakeAsync 内创建的 completed Future，否则其 continuation 无法推进。
        unawaited(coordinator.close());
      } else {
        await coordinator.close();
        await coordinator.session.pendingReports;
      }
    }
    coordinators.clear();
    host.uninstall();
  });

  PlaybackSession sessionFor(PlaybackRequest request, {http.Client? client, Future<Duration?> Function(String?)? load}) => PlaybackSession(
    request: request, client: client,
    loadPosition: load ?? (_) async => null,
    savePosition: (_, __, ___) async {},
  );

  PlaybackCoordinator make(PlaybackRequest request, {PlaybackSession? session, Duration firstFrame = const Duration(seconds: 20), PlaybackRouteDecider? routeDecider}) {
    final coordinator = PlaybackCoordinator(request: request, session: session ?? sessionFor(request), platform: 'macos', nativeAvailable: true,
      nativeControllerFactory: () => NativeAvPlayerController(channel: host.channel, firstFrameTimeout: firstFrame, snapshotInterval: const Duration(hours: 1)),
      routeDecider: routeDecider ?? (r, available) => PlaybackRouter.decide(r.url, profile: r.profile,
        hasExternalSubtitles: r.subtitles?.isNotEmpty == true,
        platform: 'macos', nativeAvailable: available, rustDecider: (_) => null));
    coordinators.add(coordinator);
    return coordinator;
  }

  PlaybackRequest request({String url = 'https://host/a.mp4', Duration? startPosition, List<Map<String, String>>? subtitles}) => PlaybackRequest(
    url: url, title: 'title', startPosition: startPosition, subtitles: subtitles,
    profile: const PlaybackProfile(videoCodec: 'h264', audioCodec: 'aac'),
  );

  test('原生错误只回退一次，释放先于MDK且完整请求/断点不丢', () async {
    final input = PlaybackRequest(
      url: 'https://host/a.mp4?StartTimeTicks=1200000000&signature=UNCHANGED', title: 'FULL',
      httpHeaders: {'Authorization': 'Bearer TOKEN', 'Cookie': 'a=1'},
      subtitles: [{'url': 'https://host/sub.srt', 'language': 'zh'}],
      serverUrl: 'https://host/emby', userId: 'USER', itemId: 'ITEM', accessToken: 'TOKEN',
      isSubWindow: true, startPosition: const Duration(seconds: 120), startTimeTicks: 1200000000,
      volume: 0.3, playbackRate: 1.5,
    );
    final client = MockClient((_) async => http.Response('{}', 200));
    // 注入决策只隔离协调器的请求传递；生产路由的字幕 veto 在独立矩阵测试覆盖。
    final coordinator = make(input, session: sessionFor(input, client: client), routeDecider: (_, __) => const RouteDecision(
      route: PlaybackRoute.native, reason: 'controller contract test', container: MediaContainer.mp4));
    final observer = NativeAvPlayerController(channel: host.channel); // 保留 dispatcher 验证已释放 ID 的迟到事件。
    await coordinator.start();
    final native = coordinator.nativeController!;
    final id = native.playerId!;
    expect(host.arguments('seek'), isEmpty, reason: '服务端已从120秒开始，不能double seek');
    await host.emit(id, 'startup', {'ms': 20});
    host.snapshots[id]!['position'] = 18.25;
    await native.refreshSnapshot();
    var disposeBeforeMdk = false;
    coordinator.state.addListener(() {
      if (coordinator.value.phase == CoordinatedPlaybackPhase.mdk) disposeBeforeMdk = host.count('dispose', id) == 1;
    });
    await host.emit(id, 'error', {'message': 'decode failed'});
    await coordinator.switchToMdk();
    await host.emit(id, 'error', {'message': 'late duplicate'});
    await coordinator.switchToMdk();
    expect(coordinator.value.phase, CoordinatedPlaybackPhase.mdk);
    expect(coordinator.value.fallbackCount, 1);
    expect(disposeBeforeMdk, isTrue);
    expect(host.count('create'), 1);
    expect(host.count('dispose', id), 1);
    final output = coordinator.value.request;
    expect(output.url, input.url);
    expect(output.httpHeaders, input.httpHeaders);
    expect(output.subtitles, input.subtitles);
    expect(output.serverUrl, input.serverUrl);
    expect(output.userId, input.userId);
    expect(output.itemId, input.itemId);
    expect(output.accessToken, input.accessToken);
    expect(output.isSubWindow, isTrue);
    expect(output.startPosition, input.startPosition);
    expect(output.startTimeTicks, input.startTimeTicks);
    expect(output.resumePosition, const Duration(milliseconds: 138250));
    expect(output.initialStreamPosition, const Duration(milliseconds: 18250));
    expect(output.volume, 0.3);
    expect(output.playbackRate, 1.5);
    expect(native.isDisposed, isTrue);
    await observer.dispose();
  });

  test('首帧超时回退保留显式起点而不是未播放的0秒', () async {
    final coordinator = make(request(startPosition: const Duration(seconds: 42)), firstFrame: const Duration(milliseconds: 15));
    await coordinator.start();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await coordinator.switchToMdk();
    expect(coordinator.value.phase, CoordinatedPlaybackPhase.mdk);
    expect(coordinator.value.fallbackCount, 1);
    expect(coordinator.value.request.initialStreamPosition, const Duration(seconds: 42));
    expect(coordinator.value.decision!.reason, contains('首帧'));
    expect(host.count('dispose'), 1);
  });

  test('closed通知中重入close共用释放future', () async {
    final coordinator = make(request());
    await coordinator.start();
    Future<void>? nested;
    coordinator.state.addListener(() {
      if (coordinator.value.phase == CoordinatedPlaybackPhase.closed) nested = coordinator.close();
    });
    final closing = coordinator.close();
    await closing;
    expect(identical(nested, closing), isTrue);
    expect(host.count('dispose'), 1);
  });

  test('MKV/外挂字幕直接MDK且不创建native', () async {
    final mkv = make(request(url: '/film.mkv'));
    await mkv.start();
    final subtitles = make(request(subtitles: [{'url': '/captions.srt'}]));
    await subtitles.start();
    expect(mkv.value.phase, CoordinatedPlaybackPhase.mdk);
    expect(mkv.value.fallbackCount, 0);
    expect(subtitles.value.phase, CoordinatedPlaybackPhase.mdk);
    expect(subtitles.value.decision!.reason, contains('字幕'));
    expect(host.count('create'), 0);
  });

  test('历史续播只询问一次，显式进度不再询问', () async {
    final input = request();
    final session = sessionFor(input, load: (_) async => const Duration(seconds: 80));
    final coordinator = make(input, session: session);
    var prompts = 0;
    await coordinator.start(confirmResume: (_) async { prompts++; return true; });
    expect(prompts, 1);
    expect(host.arguments('seek').single['seconds'], 80);
    await coordinator.switchToMdk();
    expect(coordinator.value.request.hasExplicitStart, isTrue);
    final explicit = make(request(startPosition: const Duration(seconds: 25)));
    await explicit.start(confirmResume: (_) async { prompts++; return true; });
    expect(prompts, 1);
    expect(host.arguments('seek').last['seconds'], 25);
  });

  test('会话按绝对时间轴有序start/progress/stop；重复start/stop幂等', () async {
    final requests = <http.Request>[];
    final saved = <Duration>[];
    final input = PlaybackRequest(url: 'https://host/a.mp4?StartTimeTicks=1200000000&PlaySessionId=SERVER_SESSION', title: 'session',
      itemId: 'ITEM', serverUrl: 'https://host/emby/', userId: 'USER', accessToken: 'TOKEN',
      httpHeaders: {'Authorization': 'Bearer TOKEN'});
    final session = PlaybackSession(request: input,
      client: MockClient((request) async { requests.add(request); return http.Response('{}', 200); }),
      savePosition: (_, position, __) async { saved.add(position); });
    session.updateStream(input, position: const Duration(seconds: 5), duration: const Duration(seconds: 200), isPaused: false, volume: 0.4, playbackRate: 1.5);
    await session.start();
    await session.start();
    session.updateStream(input, position: const Duration(seconds: 9), duration: const Duration(seconds: 200), isPaused: true);
    await session.reportProgress();
    await session.stop();
    await session.stop();
    expect(requests.map((r) => r.url.path), ['/emby/Sessions/Playing', '/emby/Sessions/Playing/Progress', '/emby/Sessions/Playing/Stopped']);
    final bodies = requests.map((r) => jsonDecode(r.body) as Map<String, dynamic>).toList();
    expect(bodies.first['PositionTicks'], 1250000000);
    expect(bodies[1]['PositionTicks'], 1290000000);
    expect(bodies.last['PositionTicks'], 1290000000);
    expect(bodies.every((b) => b['PlaySessionId'] == 'SERVER_SESSION'), isTrue);
    expect(bodies[1]['IsPaused'], isTrue);
    expect(bodies.first['VolumeLevel'], 40);
    expect(bodies.first['PlaybackRate'], 1.5);
    expect(requests.first.headers['authorization'], 'Bearer TOKEN');
    expect(requests.first.headers['x-emby-token'], 'TOKEN');
    expect(saved.single, const Duration(seconds: 129));
  });

  testWidgets('普通页面 native 比例/loading真实，手动切换MDK后请求/会话相同', (tester) async {
    widgetTestActive = true;
    final coordinator = make(request(startPosition: const Duration(seconds: 12)));
    PlaybackRequest? handedOff;
    PlaybackSession? handedSession;
    await tester.pumpWidget(MaterialApp(home: UnifiedPlayerPage(url: coordinator.originalRequest.url, title: 'native',
      coordinator: coordinator, fallbackBuilder: (_, request, session) {
        handedOff = request;
        handedSession = session;
        return const Scaffold(body: Text('MDK ready for request'));
      })));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.byKey(const ValueKey('native-loading')), findsOneWidget);
    final aspect = tester.widget<AspectRatio>(find.byKey(const ValueKey('native-video-aspect')));
    expect(aspect.aspectRatio, closeTo(16 / 9, 0.001));
    final startupEvent = host.emit(coordinator.nativeController!.playerId!, 'startup', {'ms': 40});
    await tester.pump();
    await startupEvent;
    expect(find.byKey(const ValueKey('native-loading')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('native-play-pause')));
    await tester.pump();
    expect(coordinator.nativeController!.value.wantsToPlay, isFalse);
    await tester.tap(find.byKey(const ValueKey('native-switch-mdk')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('MDK ready for request'), findsOneWidget);
    expect(handedOff!.startPosition, const Duration(seconds: 12));
    expect(handedOff!.resumePosition, const Duration(seconds: 12));
    expect(handedOff!.autoplay, isFalse);
    expect(identical(handedSession, coordinator.session), isTrue);
    expect(host.count('dispose'), 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('同URL换认证重建生命周期，诊断key只包含sha256不包含凭据', (tester) async {
    widgetTestActive = true;
    final created = <PlaybackCoordinator>[];
    Widget pageWith(String token) => MaterialApp(home: UnifiedPlayerPage(
      url: 'https://host/private.mp4?api_key=SECRET', title: 'private media',
      httpHeaders: {'Authorization': token}, platform: 'macos', nativeAvailable: false,
      onCoordinatorCreated: (coordinator) { created.add(coordinator); coordinators.add(coordinator); },
      fallbackBuilder: (_, __, ___) => const Scaffold(body: Text('MDK fallback')),
    ));
    await tester.pumpWidget(pageWith('FIRST_TOKEN'));
    await tester.pump();
    final finder = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_CoordinatedPlayerHost');
    final firstKey = tester.widget(finder).key! as ValueKey<String>;
    expect(firstKey.value, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(firstKey.toString(), isNot(contains('FIRST_TOKEN')));
    expect(firstKey.toString(), isNot(contains('SECRET')));
    await tester.pumpWidget(pageWith('SECOND_TOKEN'));
    await tester.pump();
    expect(created, hasLength(2));
    expect(created.first.value.phase, CoordinatedPlaybackPhase.closed);
    expect(created.last.originalRequest.httpHeaders!['Authorization'], 'SECOND_TOKEN');
    expect(tester.widget(finder).key, isNot(firstKey));
    expect(host.count('create'), 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('卸载普通页面时pending create返回后立即销毁', (tester) async {
    widgetTestActive = true;
    host.createGate = Completer<Map<String, dynamic>>();
    final coordinator = make(request());
    await tester.pumpWidget(MaterialApp(home: UnifiedPlayerPage(url: '/a.mp4', title: 'pending', coordinator: coordinator)));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    host.createGate!.complete({'playerId': 91, 'textureId': 191});
    await tester.pump();
    await tester.pump();
    expect(host.count('dispose', 91), 1);
    expect(host.count('play'), 0);
    expect(tester.takeException(), isNull);
  });
}
