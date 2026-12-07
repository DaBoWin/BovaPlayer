// Run on a real macOS runner (no engine/channel mocks):
// flutter drive -d macos --target=integration_test/dual_engine_playback_test.dart \
//   --driver=test_driver/dual_engine_driver.dart \
//   --dart-define=BOVA_FIXTURE_DIR=/absolute/path/to/fixtures
// Use drive, not flutter test: the latter wraps main in a RemoteListener that
// waits for runner messages which a desktop_multi_window child never receives.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:window_manager/window_manager.dart';

import 'package:bova_player_flutter/mdk_player_page.dart';
import 'package:bova_player_flutter/player/native_av_player_controller.dart';
import 'package:bova_player_flutter/player/playback_coordinator.dart';
import 'package:bova_player_flutter/player/playback_metrics.dart';
import 'package:bova_player_flutter/player/playback_request.dart';
import 'package:bova_player_flutter/player/playback_router.dart';
import 'package:bova_player_flutter/player/rust_playback_bridge.dart';
import 'package:bova_player_flutter/player_window/desktop_player_window.dart';
import 'package:bova_player_flutter/unified_player_page.dart';

const _fixtureDirectory = String.fromEnvironment('BOVA_FIXTURE_DIR');
const _resultsDirectory = String.fromEnvironment('BOVA_RESULTS_DIR');
const _token = 'TOKEN';
const _authorization = 'Bearer TOKEN';
const _timeout = Duration(seconds: 65);
const _testTimeout = Timeout(Duration(minutes: 4));

Future<void> main([List<String> arguments = const <String>[]]) async {
  // Flutter's entrypoint hook supplies desktop_multi_window's real arguments.
  // Choose the child BEFORE creating IntegrationTestWidgetsFlutterBinding: a
  // child must not register a second suite or an ext.flutter.driver endpoint.
  if (arguments.isNotEmpty && arguments.first == 'multi_window') {
    await _runDetachedChild(arguments);
    return;
  }
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  SharedPreferences.setMockInitialValues({}); // Settings only; neither playback engine is mocked.
  // Keep all parent test declarations synchronous. In drive's direct entrypoint
  // the standalone test runner starts on the next event-loop turn; async setup
  // before registering the tests would race that runner.

  late _FixtureServer server;
  late Directory results;
  final observations = <String, dynamic>{
    'frameMeaning': 'Distinct video buffers consumed by Flutter copyPixelBuffer, not physical display scan-outs',
    'hevcFixture': '3840x2160 SDR 8-bit; this is not an HDR verification',
  };
  setUpAll(() async {
    expect(Platform.isMacOS, isTrue, reason: 'This suite requires a real macOS Flutter runner');
    await windowManager.ensureInitialized();
    expect(_fixtureDirectory, isNotEmpty, reason: 'Pass --dart-define=BOVA_FIXTURE_DIR=...');
    final fixtures = Directory(_fixtureDirectory);
    for (final name in _FixtureServer.names) {
      expect(await File('${fixtures.path}/$name').exists(), isTrue, reason: 'Missing fixture $name');
    }
    results = Directory(_resultsDirectory.isNotEmpty ? _resultsDirectory : '${fixtures.parent.path}/results');
    await results.create(recursive: true);
    server = await _FixtureServer.start(fixtures);
    await windowManager.show();
    await windowManager.focus();
    expect(await NativeAvPlayerController.isAvailable(), isTrue);
    expect(RustPlaybackBridge.isAvailable, isTrue, reason: RustPlaybackBridge.lastError);
    observations['bundledRustBridgeAvailable'] = true;
  });
  tearDownAll(() async {
    observations['httpRequests'] = server.requests;
    observations['sessionEvents'] = server.sessions;
    observations['detachedEvents'] = server.events;
    final path = '${results.path}/dual-engine-${DateTime.now().millisecondsSinceEpoch}.json';
    await File(path).writeAsString(const JsonEncoder.withIndent('  ').convert(observations));
    binding.reportData = {'observations': observations, 'reportPath': path};
    await server.close();
  });

  for (final fixture in [
    ('h264-720p.mp4', 'h264', 1280, 720),
    ('h264-1080p.mp4', 'h264', 1920, 1080),
    ('hevc-4k.mp4', 'hevc', 3840, 2160),
  ]) {
    testWidgets('real native ${fixture.$1}: texture consumption and controls', (tester) async {
      final request = PlaybackRequest(url: '${Directory(_fixtureDirectory).absolute.path}/${fixture.$1}', title: fixture.$1, volume: 0,
        profile: PlaybackProfile(container: MediaContainer.mp4, videoCodec: fixture.$2, audioCodec: 'aac', width: fixture.$3, height: fixture.$4));
      final mounted = await _mount(tester, request);
      final evidence = <String, dynamic>{'first': null, 'steady': null, 'afterControls': null};
      observations[fixture.$1] = evidence;
      try {
        await _until(tester, () => mounted.coordinator.nativeController?.value.hasFirstFrame == true, 'first consumed native frame');
        expect(mounted.coordinator.value.phase, CoordinatedPlaybackPhase.native);
        final native = mounted.coordinator.nativeController!;
        final first = await _nativeSnapshot(native);
        evidence['first'] = first;
        evidence['route'] = mounted.coordinator.value.decision.toString();
        await _until(tester, () => native.value.position >= const Duration(milliseconds: 800), 'native position advancing');
        final later = await _nativeSnapshot(native);
        expect((later['renderedFramesTotal'] as num).toInt(), greaterThan((first['renderedFramesTotal'] as num).toInt()));
        expect((later['renderedFramesTotal'] as num).toInt(), greaterThan(5));
        expect((later['width'] as num).toInt(), fixture.$3);
        expect((later['height'] as num).toInt(), fixture.$4);
        expect(later['firstConsumedFrameMs'], isNonNegative);
        // 真正等待至少两次warm-up之后的稳态样本；不把首次frame或ready当成性能通过。
        await _until(tester, () => native.metrics.sampleCount >= 6, 'six actual native metric intervals');
        final budget = PerformanceBudget.forResolution(width: fixture.$3, height: fixture.$4);
        final report = native.metrics.report(budget: budget);
        final steady = await _nativeSnapshot(native);
        evidence['steady'] = steady;
        evidence['steadyMetrics'] = report.summary();
        evidence['steadyAvgFps'] = report.avgFps.isFinite ? report.avgFps : null;
        evidence['budgetMinFps'] = budget.minFps;
        evidence['steadyScreenshot'] = await _screenshot(tester, mounted.boundary, results, '${fixture.$1}-steady');
        // No play retry or controls before this checkpoint: historical position
        // and first-frame success must not hide an unsolicited pause/stall.
        expect(steady['isPlaying'], isTrue, reason: 'Native must still be playing before any pause/seek controls');
        expect(report.avgFps.isFinite, isTrue, reason: report.summary());
        expect(report.avgFps, greaterThanOrEqualTo(budget.minFps), reason: report.summary());
        expect((steady['position'] as num).toDouble(), greaterThan((first['position'] as num).toDouble()));
        // CPU is reported and unknown GPU/drops remain unknown; no allPass claim.
        await native.pause();
        await tester.pump(const Duration(milliseconds: 200));
        final pausedAt = ((await _nativeSnapshot(native))['position'] as num).toDouble();
        await tester.pump(const Duration(milliseconds: 650));
        final stillPaused = await _nativeSnapshot(native);
        expect((stillPaused['position'] as num).toDouble(), closeTo(pausedAt, 0.12));
        expect(stillPaused['isPlaying'], isFalse);
        await native.seek(const Duration(seconds: 5));
        expect(((await _nativeSnapshot(native))['position'] as num).toDouble(), closeTo(5, 0.15));
        await native.setVolume(0.35);
        await native.setRate(1.5);
        final settings = await _nativeSnapshot(native);
        expect((settings['volume'] as num).toDouble(), closeTo(0.35, 0.01));
        expect((settings['requestedRate'] as num).toDouble(), closeTo(1.5, 0.01));
        expect(settings['isPlaying'], isFalse, reason: 'Changing rate must not resume a paused player');
        evidence['pausedControls'] = settings;
        await native.setVolume(0);
        await native.play();
        await _untilAsync(tester, () async {
          final snapshot = await _nativeSnapshot(native);
          return snapshot['isPlaying'] == true && (snapshot['position'] as num).toDouble() > 5.6;
        }, 'resumed playback after seek');
        final afterControls = await _nativeSnapshot(native);
        evidence['afterControls'] = afterControls;
        evidence['snapshot'] = afterControls;
        evidence['screenshot'] = await _screenshot(tester, mounted.boundary, results, fixture.$1);
        expect(afterControls['isPlaying'], isTrue);
        expect((afterControls['volume'] as num).toDouble(), closeTo(0, 0.01));
      } finally { await _closeMounted(tester, mounted.coordinator); }
    }, timeout: _testTimeout);
  }

  testWidgets('real authenticated HTTP native: Range plus ordered session reports', (tester) async {
    final request = PlaybackRequest(url: server.mediaUrl('h264-720p.mp4', 'native-http'), title: 'authenticated native',
      httpHeaders: const {'Authorization': _authorization, 'X-Fixture-Request': 'native-http'},
      serverUrl: '${server.baseUrl}/emby', accessToken: _token, userId: 'USER', itemId: 'native-http',
      startPosition: const Duration(seconds: 2),
      profile: const PlaybackProfile(videoCodec: 'h264', audioCodec: 'aac'));
    final mounted = await _mount(tester, request);
    try {
      await _until(tester, () => mounted.coordinator.nativeController?.value.hasFirstFrame == true, 'authenticated native first frame');
      final native = mounted.coordinator.nativeController!;
      await _until(tester, () => native.value.position > const Duration(milliseconds: 2500), 'authenticated native progress');
      await native.pause();
      await native.seek(const Duration(seconds: 4));
      await mounted.coordinator.session.reportProgress();
      expect(server.mediaRequests('native-http'), isNotEmpty);
      expect(server.mediaRequests('native-http').every((r) => r['authorization'] == _authorization), isTrue);
      expect(server.mediaRequests('native-http').any((r) => (r['range'] as String).isNotEmpty), isTrue);
      observations['native-http'] = await _nativeSnapshot(native);
    } finally { await _closeMounted(tester, mounted.coordinator); }
    final reports = server.sessions.where((s) => (s['body'] as Map)['ItemId'] == 'native-http').toList();
    expect(reports.first['path'], '/emby/Sessions/Playing');
    expect(reports.last['path'], '/emby/Sessions/Playing/Stopped');
    expect(reports.where((s) => s['path'] == '/emby/Sessions/Playing'), hasLength(1));
    expect(reports.any((s) => s['path'] == '/emby/Sessions/Playing/Progress'), isTrue);
    expect((reports.last['body'] as Map)['PositionTicks'] as num, greaterThanOrEqualTo(39000000));
    expect(reports.map((s) => (s['body'] as Map)['PlaySessionId']).toSet(), hasLength(1));
  }, timeout: _testTimeout);

  testWidgets('real MKV uses MDK directly and retains subtitle selection', (tester) async {
    final request = PlaybackRequest(url: server.mediaUrl('fallback.mkv', 'mdk-direct'), title: 'MDK subtitles',
      httpHeaders: const {'Authorization': _authorization},
      subtitles: [{'url': File('$_fixtureDirectory/captions.srt').absolute.uri.toString(), 'title': '验证字幕', 'language': 'zh'}]);
    final mounted = await _mount(tester, request);
    try {
      await _until(tester, () => _mdkState()?.controller?.value.isInitialized == true, 'MDK initialization');
      expect(mounted.coordinator.value.phase, CoordinatedPlaybackPhase.mdk);
      expect(mounted.coordinator.value.fallbackCount, 0);
      expect(mounted.coordinator.value.decision!.reason, contains('字幕'));
      final controller = _mdkState()!.controller!;
      await _until(tester, () => controller.value.position > const Duration(milliseconds: 700), 'MDK real media time advancing');
      expect(controller.value.size.width, greaterThan(0));
      expect(server.mediaRequests('mdk-direct'), isNotEmpty);
      expect(server.mediaRequests('mdk-direct').every((r) => r['authorization'] == _authorization), isTrue);
      await tester.tap(find.text('字幕').first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('验证字幕 (外挂)'), findsOneWidget);
      await tester.tap(find.text('验证字幕 (外挂)'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(await _totalHostCount(), 0);
      observations['mdk-direct'] = {'positionMs': controller.value.position.inMilliseconds, 'size': '${controller.value.size}',
        'route': mounted.coordinator.value.decision.toString(), 'screenshot': await _screenshot(tester, mounted.boundary, results, 'mdk')};
    } finally { await _closeMounted(tester, mounted.coordinator); }
  }, timeout: _testTimeout);

  testWidgets('real misleading extension: AVFoundation failure releases once then MDK resumes', (tester) async {
    final request = PlaybackRequest(url: server.mediaUrl('misleading.mp4', 'real-fallback'), title: 'real fallback',
      httpHeaders: const {'Authorization': _authorization, 'X-Fixture-Request': 'real-fallback'},
      subtitles: const [], serverUrl: '${server.baseUrl}/emby', accessToken: _token, userId: 'USER', itemId: 'real-fallback',
      startPosition: const Duration(seconds: 2), startTimeTicks: 20000000, volume: 0.4, playbackRate: 1.25,
      profile: const PlaybackProfile(videoCodec: 'h264', audioCodec: 'aac'));
    final mounted = await _mount(tester, request);
    var requestsBeforeMdk = -1;
    final phases = <String>[];
    void observe() {
      phases.add(mounted.coordinator.value.phase.name);
      if (mounted.coordinator.value.phase == CoordinatedPlaybackPhase.switchingToMdk) requestsBeforeMdk = server.mediaRequests('real-fallback').length;
    }
    mounted.coordinator.state.addListener(observe);
    try {
      await _until(tester, () => mounted.coordinator.value.phase == CoordinatedPlaybackPhase.mdk && _mdkState()?.controller?.value.isInitialized == true,
        'real native failure followed by initialized MDK');
      final controller = _mdkState()!.controller!;
      await _until(tester, () => controller.value.position > const Duration(milliseconds: 2300), 'MDK fallback resumes at explicit 2s');
      final continued = mounted.coordinator.value.request;
      expect(mounted.coordinator.value.fallbackCount, 1);
      expect(phases, contains('switchingToMdk'));
      expect(mounted.coordinator.nativeController, isNull);
      expect(await _totalHostCount(), 0);
      expect(continued.url, request.url);
      expect(continued.httpHeaders, request.httpHeaders);
      expect(continued.subtitles, request.subtitles);
      expect(continued.serverUrl, request.serverUrl);
      expect(continued.accessToken, request.accessToken);
      expect(continued.userId, request.userId);
      expect(continued.itemId, request.itemId);
      expect(continued.startPosition, request.startPosition);
      expect(continued.startTimeTicks, request.startTimeTicks);
      expect(continued.initialStreamPosition, const Duration(seconds: 2));
      expect(controller.value.volume, closeTo(0.4, 0.01));
      expect(controller.value.playbackSpeed, closeTo(1.25, 0.01));
      final calls = server.mediaRequests('real-fallback');
      expect(requestsBeforeMdk, greaterThan(0), reason: 'Native must have attempted the actual authenticated asset');
      expect(calls.length, greaterThan(requestsBeforeMdk), reason: 'MDK must make its own authenticated request after native release');
      expect(calls.every((r) => r['authorization'] == _authorization), isTrue);
      await tester.pump(const Duration(milliseconds: 800));
      expect(mounted.coordinator.value.fallbackCount, 1);
      observations['real-fallback'] = {'phases': phases, 'request': continued.toJson(), 'positionMs': controller.value.position.inMilliseconds,
        'nativeRequestCount': requestsBeforeMdk, 'totalRequestCount': calls.length};
    } finally {
      mounted.coordinator.state.removeListener(observe);
      await _closeMounted(tester, mounted.coordinator);
    }
  }, timeout: _testTimeout);

  testWidgets('corrupt media does not loop between native and MDK', (tester) async {
    final mounted = await _mount(tester, PlaybackRequest(url: server.mediaUrl('corrupt.mp4', 'corrupt'), title: 'corrupt media',
      httpHeaders: const {'Authorization': _authorization}, profile: const PlaybackProfile(videoCodec: 'h264', audioCodec: 'aac')));
    try {
      await _until(tester, () => mounted.coordinator.value.phase == CoordinatedPlaybackPhase.mdk, 'corrupt native falls back once');
      await _until(tester, () => _mdkState()?.controller?.value.hasError == true || find.textContaining('播放失败:').evaluate().isNotEmpty,
        'MDK reports actual corrupt input error');
      await tester.pump(const Duration(milliseconds: 700));
      expect(mounted.coordinator.value.fallbackCount, 1);
      expect(mounted.coordinator.nativeController, isNull);
      expect(await _totalHostCount(), 0);
      observations['corrupt'] = {'fallbackCount': 1, 'reason': mounted.coordinator.value.decision!.reason};
    } finally { await _closeMounted(tester, mounted.coordinator); }
  }, timeout: _testTimeout);

  for (final name in ['h264-720p.mp4', 'fallback.mkv']) {
    testWidgets('real detached window $name routes and closes every native host', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Detached playback validation'))));
      final id = 'detached-$name-${DateTime.now().millisecondsSinceEpoch}';
      final payload = DesktopPlayerPayload(url: server.mediaUrl(name, id), title: id,
        httpHeaders: const {'Authorization': _authorization},
        profile: const PlaybackProfile(videoCodec: 'h264', audioCodec: 'aac'));
      final args = AppWindowArguments.player(payload).toJson()
        ..['reportUrl'] = '${server.baseUrl}/events'
        ..['validationId'] = id;
      final window = await WindowController.create(WindowConfiguration(arguments: jsonEncode(args), hiddenAtLaunch: true));
      Object? originalError;
      StackTrace? originalStack;
      try {
        await window.show();
        await _until(tester, () {
          final events = server.events.where((e) => e['validationId'] == id);
          final failed = events.where((e) => e['bootstrapStage'] == 'failed');
          if (failed.isNotEmpty) fail('Detached bootstrap failed: ${failed.last['error']}');
          return events.any((e) => (e['positionMs'] as num? ?? 0) > 700);
        }, 'detached media time advancing; child requires the flutter drive direct entrypoint');
        final events = server.events.where((e) => e['validationId'] == id).toList();
        final active = events.lastWhere((e) => (e['positionMs'] as num? ?? 0) > 700);
        expect(active['windowId'], window.windowId);
        expect(active['usesIntegrationTestBinding'], isFalse);
        expect((active['request'] as Map)['isSubWindow'], isTrue);
        if (name.endsWith('.mp4')) {
          expect(active['phase'], 'native');
          expect(active['hasFirstFrame'], isTrue);
          expect(((active['nativeSnapshot'] as Map)['renderedFramesTotal'] as num), greaterThan(0));
          expect(await _totalHostCount(), greaterThan(0));
        } else {
          expect(active['phase'], 'mdk');
          expect(active['mdkInitialized'], isTrue);
          expect(active['fallbackCount'], 0);
        }
        final baseline = (active['positionMs'] as num).toInt();
        await _until(tester, () => server.events.any((e) => e['validationId'] == id && (e['positionMs'] as num? ?? 0) > baseline + 500), 'detached sustained playback');
        expect(active['bundledRustBridgeAvailable'], isTrue);
        expect(server.mediaRequests(id), isNotEmpty);
        expect(server.mediaRequests(id).every((r) => r['authorization'] == _authorization), isTrue);
        observations[id] = active;
      } catch (error, stack) {
        originalError = error;
        originalStack = stack;
        rethrow;
      } finally {
        final cleanup = await _closeDetachedWindow(tester, window);
        observations[id] = <String, dynamic>{
          if (observations[id] is Map) ...Map<String, dynamic>.from(observations[id] as Map),
          'windowId': window.windowId,
          'events': server.events.where((event) => event['validationId'] == id).toList(),
          'cleanup': cleanup,
          if (originalError != null) 'originalError': originalError.toString(),
          if (originalStack != null) 'originalStack': originalStack.toString(),
        };
        if (originalError != null) {
          // Never replace the original playback/telemetry failure with a second
          // CHANNEL_UNREGISTERED error from trying to close an unstarted child.
          debugPrint('Detached $id original failure preserved; cleanup: ${jsonEncode(cleanup)}');
        } else {
          expect(cleanup['windowClosed'], isTrue, reason: jsonEncode(cleanup));
          expect(cleanup['nativeHostCount'], 0, reason: 'All engines must release their native hosts: ${jsonEncode(cleanup)}');
        }
      }
    }, timeout: _testTimeout);
  }
}

Future<Map<String, dynamic>> _closeDetachedWindow(WidgetTester tester, WindowController window) async {
  final errors = <String>{};
  var closeAcknowledged = false;
  try {
    // desktop_multi_window 0.3.1 has no native close API; use the real child's
    // production close handler, including its normal coordinator lifecycle.
    await window.invokeMethod('closePlayer').timeout(const Duration(seconds: 8));
    closeAcknowledged = true;
  } catch (error) {
    errors.add('closePlayer: $error');
  }
  List<String>? remainingWindowIds;
  int? nativeHostCount;
  final clock = Stopwatch()..start();
  while (clock.elapsed < const Duration(seconds: 10)) {
    try {
      remainingWindowIds = (await WindowController.getAll().timeout(const Duration(seconds: 2)))
          .map((controller) => controller.windowId).toList();
    } catch (error) {
      errors.add('getAllWindows: $error');
    }
    try {
      nativeHostCount = await _totalHostCount().timeout(const Duration(seconds: 2));
    } catch (error) {
      errors.add('native host count: $error');
    }
    if (remainingWindowIds != null && !remainingWindowIds.contains(window.windowId) && nativeHostCount == 0) break;
    try {
      await tester.pump(const Duration(milliseconds: 100));
    } catch (error) {
      errors.add('cleanup pump: $error');
      break;
    }
  }
  final closed = remainingWindowIds != null && !remainingWindowIds.contains(window.windowId);
  var hiddenAsLastResort = false;
  if (!closed) {
    try {
      // This native show/hide API still works when Dart never bootstrapped.
      // Hiding is NOT a successful close: retain the failure and remaining ids;
      // flutter drive's final app stop releases any unstarted orphan engine.
      await window.hide().timeout(const Duration(seconds: 3));
      hiddenAsLastResort = true;
    } catch (error) {
      errors.add('last-resort hide: $error');
    }
  }
  return {
    'closePlayerAcknowledged': closeAcknowledged,
    'windowClosed': closed,
    'remainingWindowIds': remainingWindowIds,
    'nativeHostCount': nativeHostCount,
    'hiddenAsLastResort': hiddenAsLastResort,
    'errors': errors.toList(),
  };
}

Future<void> _runDetachedChild(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  if (arguments.length < 3) throw StateError('Missing desktop_multi_window entrypoint arguments');
  final raw = jsonDecode(arguments[2]) as Map<String, dynamic>;
  final windowArguments = AppWindowArguments.tryParse(arguments[2]);
  if (windowArguments?.type != kPlayerAppWindowType || windowArguments?.payload == null) {
    throw StateError('Expected a real detached player payload');
  }
  final telemetry = _DetachedTelemetry(
    Uri.parse(raw['reportUrl'] as String), raw['validationId'] as String, arguments[1],
  );
  await telemetry.bootstrap('dart-entrypoint');
  try {
    await windowManager.ensureInitialized();
    final currentWindow = await WindowController.fromCurrentEngine();
    if (currentWindow.windowId != arguments[1]) {
      throw StateError('Native window definition does not match the child entrypoint');
    }
    await telemetry.bootstrap('window-channels-ready');
    await _initializeLocalAuth();
    await telemetry.bootstrap('local-auth-ready');
    final payload = DesktopPlayerPayload.fromJson(windowArguments!.payload!);
    runApp(DesktopPlayerWindowApp(payload: payload, onCoordinatorCreated: telemetry.attach));
    await windowManager.waitUntilReadyToShow(playerWindowOptions(payload), () async {
      await windowManager.show();
      await windowManager.focus();
    });
  } catch (error, stack) {
    await telemetry.bootstrap('failed', error: error, stack: stack);
    rethrow;
  }
}

Future<void> _initializeLocalAuth() async {
  // The production detached app constructs AuthProvider. No login/session exists,
  // refresh and callback detection are disabled, and this is never a cloud URL.
  await Supabase.initialize(url: 'http://127.0.0.1:9', anonKey: _token,
    authOptions: const FlutterAuthClientOptions(autoRefreshToken: false, detectSessionInUri: false));
}

class _MountedPlayback {
  final PlaybackCoordinator coordinator;
  final GlobalKey boundary;
  _MountedPlayback(this.coordinator, this.boundary);
}

Future<_MountedPlayback> _mount(WidgetTester tester, PlaybackRequest request) async {
  late PlaybackCoordinator coordinator;
  final boundary = GlobalKey();
  await tester.pumpWidget(MaterialApp(home: RepaintBoundary(key: boundary, child: UnifiedPlayerPage(
    url: request.url, title: request.title, httpHeaders: request.httpHeaders, subtitles: request.subtitles,
    itemId: request.itemId, serverUrl: request.serverUrl, accessToken: request.accessToken, userId: request.userId,
    startPosition: request.startPosition, startTimeTicks: request.startTimeTicks, resumePosition: request.resumePosition,
    streamOffset: request.streamOffset, profile: request.profile, bandwidthBps: request.bandwidthBps,
    autoplay: request.autoplay, volume: request.volume, playbackRate: request.playbackRate,
    showMetrics: true, onCoordinatorCreated: (created) => coordinator = created,
  ))));
  return _MountedPlayback(coordinator, boundary);
}

MdkPlayerPageState? _mdkState() {
  MdkPlayerPageState? found;
  void visit(Element element) {
    if (element is StatefulElement && element.state is MdkPlayerPageState) found = element.state as MdkPlayerPageState;
    element.visitChildren(visit);
  }
  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

Future<Map<String, dynamic>> _nativeSnapshot(NativeAvPlayerController controller) async =>
    Map<String, dynamic>.from((await NativeAvPlayerController.defaultChannel.invokeMethod<Map>('snapshot', {'playerId': controller.playerId})
      .timeout(const Duration(seconds: 3)))!);

Future<int> _totalHostCount() async {
  final state = await NativeAvPlayerController.defaultChannel.invokeMethod<Map>('debugState').timeout(const Duration(seconds: 3));
  expect(state?['totalHostCount'], isA<num>(), reason: 'debugState must report all engine hosts, not only this channel');
  return (state!['totalHostCount'] as num).toInt();
}

Future<void> _closeMounted(WidgetTester tester, PlaybackCoordinator coordinator) async {
  await _mdkState()?.shutdown();
  await coordinator.close();
  await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
  await coordinator.session.pendingReports.timeout(const Duration(seconds: 20));
  await _untilAsync(tester, () async => await _totalHostCount() == 0, 'native host count returns to zero');
}

Future<void> _until(WidgetTester tester, bool Function() condition, String label, {Duration timeout = _timeout}) async {
  final clock = Stopwatch()..start();
  while (!condition()) {
    if (clock.elapsed > timeout) fail('Timed out after $timeout: $label');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
}

Future<void> _untilAsync(WidgetTester tester, Future<bool> Function() condition, String label) async {
  final clock = Stopwatch()..start();
  while (!await condition()) {
    if (clock.elapsed > _timeout) fail('Timed out: $label');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<String?> _screenshot(WidgetTester tester, GlobalKey key, Directory directory, String label) async {
  await tester.pump();
  final render = key.currentContext?.findRenderObject();
  if (render is! RenderRepaintBoundary || render.debugNeedsPaint) return null;
  final image = await render.toImage(pixelRatio: 1);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    final path = '${directory.path}/$label-${DateTime.now().microsecondsSinceEpoch}.png';
    await File(path).writeAsBytes(png.buffer.asUint8List());
    return path;
  } finally { image.dispose(); }
}

class _DetachedTelemetry {
  final Uri endpoint;
  final String id;
  final String windowId;
  final HttpClient client = HttpClient();
  PlaybackCoordinator? coordinator;
  Timer? timer;
  bool sending = false;
  _DetachedTelemetry(this.endpoint, this.id, this.windowId);

  Future<void> _post(Map<String, dynamic> body) async {
    final request = await client.postUrl(endpoint).timeout(const Duration(seconds: 3));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
    await (await request.close().timeout(const Duration(seconds: 3)))
        .drain<void>().timeout(const Duration(seconds: 3));
  }

  Future<void> bootstrap(String stage, {Object? error, StackTrace? stack}) async {
    try {
      await _post({
        'validationId': id, 'windowId': windowId, 'phase': 'bootstrap', 'bootstrapStage': stage,
        'usesIntegrationTestBinding': WidgetsBinding.instance is IntegrationTestWidgetsFlutterBinding,
        if (error != null) 'error': error.toString(),
        if (stack != null) 'stack': stack.toString(),
      });
    } catch (error) {
      debugPrint('Detached bootstrap telemetry failed at $stage: $error');
    }
  }

  void attach(PlaybackCoordinator value) {
    coordinator?.state.removeListener(_changed);
    coordinator = value;
    value.state.addListener(_changed);
    timer?.cancel();
    timer = Timer.periodic(const Duration(milliseconds: 300), (_) => _changed());
    _changed();
  }

  void _changed() => unawaited(_send());
  Future<void> _send() async {
    if (sending || coordinator == null) return;
    sending = true;
    try {
      final current = coordinator!;
      final native = current.nativeController;
      final mdk = _mdkState()?.controller;
      Map<String, dynamic>? snapshot;
      if (native?.playerId != null && !native!.isDisposed) snapshot = await _nativeSnapshot(native);
      final body = {
        'validationId': id, 'windowId': windowId, 'phase': current.value.phase.name, 'fallbackCount': current.value.fallbackCount,
        'usesIntegrationTestBinding': WidgetsBinding.instance is IntegrationTestWidgetsFlutterBinding,
        'bundledRustBridgeAvailable': RustPlaybackBridge.isAvailable,
        'request': current.value.request.toJson(), 'hasFirstFrame': native?.value.hasFirstFrame ?? false,
        'positionMs': mdk?.value.position.inMilliseconds ?? native?.value.position.inMilliseconds ?? 0,
        'mdkInitialized': mdk?.value.isInitialized ?? false,
        if (snapshot != null) 'nativeSnapshot': snapshot,
        if (current.value.decision != null) 'reason': current.value.decision!.reason,
      };
      await _post(body);
      if (current.value.phase == CoordinatedPlaybackPhase.closed) timer?.cancel();
    } catch (_) {
      // Parent may have closed while the child was delivering its last observation.
    } finally { sending = false; }
  }
}

class _FixtureServer {
  static const names = ['h264-720p.mp4', 'h264-1080p.mp4', 'hevc-4k.mp4', 'fallback.mkv', 'misleading.mp4', 'corrupt.mp4', 'captions.srt'];
  final Directory fixtures;
  final HttpServer server;
  final List<Map<String, dynamic>> requests = [];
  final List<Map<String, dynamic>> sessions = [];
  final List<Map<String, dynamic>> events = [];
  _FixtureServer(this.fixtures, this.server);
  String get baseUrl => 'http://127.0.0.1:${server.port}';
  String mediaUrl(String name, String testCase) => '$baseUrl/media/$name?case=${Uri.encodeQueryComponent(testCase)}';
  List<Map<String, dynamic>> mediaRequests(String testCase) => requests.where((r) => r['case'] == testCase && r['path'].toString().startsWith('/media/')).toList();

  static Future<_FixtureServer> start(Directory fixtures) async {
    final fixtureServer = _FixtureServer(fixtures, await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    fixtureServer.server.listen((request) => unawaited(fixtureServer._serve(request)));
    return fixtureServer;
  }

  Future<void> _serve(HttpRequest request) async {
    try {
      final path = request.uri.path;
      final authorization = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
      requests.add({'path': path, 'case': request.uri.queryParameters['case'], 'method': request.method,
        'authorization': authorization, 'range': request.headers.value(HttpHeaders.rangeHeader) ?? ''});
      if (path == '/events') {
        final decoded = jsonDecode(await utf8.decoder.bind(request).join());
        events.add(Map<String, dynamic>.from(decoded as Map));
        request.response.statusCode = 200;
        await request.response.close();
        return;
      }
      if (path.startsWith('/emby/Sessions/')) {
        final decoded = jsonDecode(await utf8.decoder.bind(request).join());
        sessions.add({'path': path, 'body': decoded, 'authorization': authorization});
        request.response.statusCode = authorization == _authorization ? 200 : 401;
        await request.response.close();
        return;
      }
      if (authorization != _authorization) {
        request.response.statusCode = 401;
        await request.response.close();
        return;
      }
      final name = request.uri.pathSegments.last;
      if (!path.startsWith('/media/') || !names.contains(name)) {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final file = File('${fixtures.path}/$name');
      final length = await file.length();
      var start = 0;
      var end = length - 1;
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
        if (match == null || (match[1]!.isEmpty && match[2]!.isEmpty)) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          await request.response.close();
          return;
        }
        if (match[1]!.isEmpty) {
          start = (length - int.parse(match[2]!)).clamp(0, length);
        } else {
          start = int.parse(match[1]!);
          if (match[2]!.isNotEmpty) end = int.parse(match[2]!).clamp(0, end);
        }
        if (start >= length || start > end) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
          await request.response.close();
          return;
        }
        request.response.statusCode = HttpStatus.partialContent;
        request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$length');
      }
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.headers.contentType = name.endsWith('.srt') ? ContentType.text : ContentType('video', name.endsWith('.mkv') ? 'x-matroska' : 'mp4');
      request.response.contentLength = end - start + 1;
      if (request.method != 'HEAD') await request.response.addStream(file.openRead(start, end + 1));
      await request.response.close();
    } catch (_) {
      // AVFoundation/FFmpeg legitimately cancel old range reads while seeking/closing.
      try { await request.response.close(); } catch (_) {}
    }
  }

  Future<void> close() => server.close(force: true);
}
