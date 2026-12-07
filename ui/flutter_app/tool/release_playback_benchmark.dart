// Independent release-only executable; never imported by lib/main.dart.
// Build from ui/flutter_app (the caller supplies absolute directories):
// flutter build macos --release --no-pub \
//   -t tool/release_playback_benchmark.dart \
//   --dart-define=BOVA_FIXTURE_DIR=/absolute/fixtures \
//   --dart-define=BOVA_RESULTS_DIR=/absolute/results
// Launch the built Contents/MacOS/BovaPlayer executable with BOVA_FFI_LIBRARY
// UNSET. Read its exit status and the new release-*/suite.json. Rebuild the
// ordinary lib/main.dart release before distributing the application.
//
// No flutter_test, integration_test, mock engine, forced routing, fake clock,
// manual copyPixelBuffer call, Supabase initialization, or production changes.
// The only isolated store is SharedPreferences (in-memory historical settings).
// CPU is native getrusage process CPU / measured elapsed time; 100% = one core.
// FPS means distinct buffers consumed by FlutterTexture, not notifications,
// captured output buffers, repeated copies, or physical display scan-outs.
// Exit 0 means uninterrupted sampling and the unchanged production minimum FPS
// gate passed. It does NOT certify every performance budget: CPU may exceed its
// target (reported verbatim), and unknown GPU/drop cannot be claimed as passes.
// Fixture encoding metadata is the supplied SDR 8-bit contract, not a decoder,
// HDR, hardware-decoding, zero-copy, or independently probed codec guarantee.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:fvp/fvp.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'package:bova_player_flutter/mdk_player_page.dart';
import 'package:bova_player_flutter/player/native_av_player_controller.dart';
import 'package:bova_player_flutter/player/playback_coordinator.dart';
import 'package:bova_player_flutter/player/playback_metrics.dart';
import 'package:bova_player_flutter/player/playback_request.dart';
import 'package:bova_player_flutter/player/playback_router.dart';
import 'package:bova_player_flutter/player/rust_playback_bridge.dart';
import 'package:bova_player_flutter/unified_player_page.dart';

const _fixtureDirectory = String.fromEnvironment('BOVA_FIXTURE_DIR');
const _resultsDirectory = String.fromEnvironment('BOVA_RESULTS_DIR');
const _channel = MethodChannel('bova/avplayer');
const _pollInterval = Duration(milliseconds: 200);
final _hostKey = GlobalKey<_BenchmarkHostState>();
final _captureKey = GlobalKey();

Future<void> main() async {
  // Dart assertions disappear in release: the runtime guard is indispensable.
  if (!kReleaseMode) {
    stderr.writeln('BOVA BENCHMARK REFUSED: this entry requires --release.');
    exit(1);
  }
  assert(kReleaseMode);
  _BenchmarkSuite? suite;
  try {
    WidgetsFlutterBinding.ensureInitialized();
    _require(Platform.isMacOS, 'This benchmark requires real macOS AVPlayer.');
    _require(_resultsDirectory.startsWith('/'),
        'BOVA_RESULTS_DIR must be absolute.');
    final root = Directory(_resultsDirectory);
    await root.create(recursive: true);
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final output = Directory('${root.path}/release-$stamp-$pid');
    _require(!await output.exists(),
        'A unique benchmark output directory is required.');
    await output.create();
    suite = _BenchmarkSuite(output);
    final runningSuite = suite;
    FlutterError.onError = (details) {
      runningSuite.recordAsyncError(details.exception,
          details.stack ?? StackTrace.current, 'FlutterError');
      FlutterError.presentError(details);
    };
    ui.PlatformDispatcher.instance.onError = (error, stack) {
      runningSuite.recordAsyncError(error, stack, 'PlatformDispatcher');
      return true; // Recorded errors fail the current case and the whole suite.
    };
    // This standalone diagnostic intentionally uses an in-memory preference
    // store so a release benchmark cannot read/write a user's playback history.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'danmaku_enabled': false});
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: _BenchmarkHost(key: _hostKey),
    ));
    await WidgetsBinding.instance.endOfFrame
        .timeout(const Duration(seconds: 10));
    await windowManager.ensureInitialized().timeout(const Duration(seconds: 5));
    await windowManager
        .setTitle('BovaPlayer Release Playback Benchmark')
        .timeout(const Duration(seconds: 5));
    await windowManager
        .setSize(const Size(1280, 760))
        .timeout(const Duration(seconds: 5));
    await windowManager.show().timeout(const Duration(seconds: 5));
    await windowManager.focus().timeout(const Duration(seconds: 5));
    final success = await suite.run();
    stdout.writeln('BOVA_BENCHMARK_RESULT=${output.path}/suite.json');
    stdout.writeln('BOVA_BENCHMARK_STATUS=${success ? "passed" : "failed"}');
    await stdout.flush();
    await stderr.flush();
    exit(success ? 0 : 1);
  } catch (error, stack) {
    stderr.writeln('BOVA BENCHMARK FAILED: $error\n$stack');
    try {
      await suite?.recordFatal(error, stack);
    } catch (writeError) {
      stderr.writeln('Could not persist failure report: $writeError');
    }
    await stderr.flush();
    exit(1);
  }
}

class _FixtureSpec {
  final String id;
  final String filename;
  final int round;
  final int? width;
  final int? height;
  final String? codec;
  final bool screenshot;
  const _FixtureSpec(this.id, this.filename, this.round,
      {this.width, this.height, this.codec, this.screenshot = false});
  bool get native => codec != null;
  PlaybackProfile get profile => PlaybackProfile(
        container: native ? MediaContainer.mp4 : MediaContainer.mkv,
        protocol: 'local',
        videoCodec: codec,
        audioCodec: native ? 'aac' : null,
        width: width,
        height: height,
      );
}

/// Observes the real production metric sink without replacing channel handling.
/// Only NativeAvPlayerController's real event dispatcher calls addSample.
class _RecordingMetrics extends PlaybackMetrics {
  final Stopwatch clock;
  final List<Map<String, Object?>> samples = [];
  _RecordingMetrics(this.clock);

  @override
  void addSample(
      {required int frames,
      required int dropped,
      required double cpuPercent,
      required double gpuPercent,
      required double elapsedMs}) {
    final previousCount = sampleCount;
    super.addSample(
        frames: frames,
        dropped: dropped,
        cpuPercent: cpuPercent,
        gpuPercent: gpuPercent,
        elapsedMs: elapsedMs);
    if (sampleCount == previousCount)
      return; // Production rejected an invalid sample.
    samples.add({
      'index': samples.length,
      'receivedAtCaseElapsedMs': clock.elapsedMicroseconds / 1000,
      'frames': frames,
      'dropped': dropped,
      'cpuPercent': cpuPercent,
      'gpuPercent': gpuPercent,
      'elapsedMs': elapsedMs,
      'productionWarmup': previousCount < 2,
      'source':
          'NativeAvPlayerController.metrics.addSample / native onEvent.sample',
    });
  }
}

class _BenchmarkHost extends StatefulWidget {
  const _BenchmarkHost({super.key});
  @override
  State<_BenchmarkHost> createState() => _BenchmarkHostState();
}

class _BenchmarkHostState extends State<_BenchmarkHost> {
  PlaybackCoordinator? _coordinator;
  Future<void> show(PlaybackCoordinator? coordinator) async {
    _require(mounted, 'Benchmark Flutter host was unmounted.');
    setState(() => _coordinator = coordinator);
    await WidgetsBinding.instance.endOfFrame
        .timeout(const Duration(seconds: 10));
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = _coordinator;
    return RepaintBoundary(
      key: _captureKey,
      child: coordinator == null
          ? const ColoredBox(
              color: Colors.black,
              child: Center(child: Text('BovaPlayer · Release benchmark')))
          : UnifiedPlayerPage(
              key: ObjectKey(coordinator),
              coordinator: coordinator,
              url: coordinator.originalRequest.url,
              title: coordinator.originalRequest.title,
              startPosition: Duration.zero,
              profile: coordinator.originalRequest.profile,
              autoplay: true,
              volume: 0,
              showMetrics: false,
            ),
    );
  }
}

class _BenchmarkSuite {
  final Directory output;
  final Stopwatch clock = Stopwatch()..start();
  final List<Map<String, Object?>> asyncErrors = [];
  final List<Map<String, Object?>> reports = [];
  final Map<String, Object?> metadata = {
    'mode': 'release',
    'kReleaseMode': kReleaseMode,
    'dartVersion': Platform.version,
    'osVersion': Platform.operatingSystemVersion,
    'logicalProcessorCount': Platform.numberOfProcessors,
    'executable': Platform.resolvedExecutable,
    'fixturesDirectory': _fixtureDirectory,
    'fixtureContract':
        '12 second SDR 8-bit H.264/AAC 1080p and HEVC/AAC 4K files',
    'codecAndSourceBitDepthIndependentlyProbedHere': false,
    'nativeOutputContract':
        'IOSurface-backed BGRA8; live ioSurfaceBacked marker checked',
    'hdrTest': false,
    'hardwareDecodingProven': false,
    'zeroCopyProven': false,
    'physicalDisplayPresentationProven': false,
    'textureConsumptionDefinition':
        'Distinct captured buffers requested through FlutterTexture.copyPixelBuffer; not notifications or repeat copies',
    'cpuDefinition':
        'Native getrusage(RUSAGE_SELF) user+system delta / native monotonic elapsed; process-wide; 100% = one logical core',
    'gpuAndDropUnavailableValue': null,
    'nativeRawUnavailableSentinel': -1,
    'sampling':
        '8 real samples after first observed consumption; discard first 2 of that window, retain 6 steady samples',
    'snapshotPollIntervalMs': _pollInterval.inMilliseconds,
    'screenshotTiming':
        'After the selected native metric window; readback/PNG CPU is excluded from that window',
    'budgetPolicy':
        'CPU/GPU/drop are targets only, not achievement claims; FPS keeps the production minimum target as a nonzero-exit gate; unavailable GPU/drop prevent all-budget claims',
    'normalMainImported': false,
    'supabaseInitialized': false,
    'historyIsolation':
        'Explicit startPosition zero, no server/item/auth fields, in-memory SharedPreferences',
    'metricsHudEnabled': false,
    'audioPolicy':
        'Volume zero only; no audio-track disabling or decoder bypass. AAC decoding is not independently measured.',
    'screenshotFixtureContract':
        'ffmpeg testsrc2 plus time/frame drawtext; center video pixels must be non-black and multicolor, not HUD text.',
  };
  PlaybackCoordinator? _current;
  String? _currentCase;
  Object? _fatal;

  _BenchmarkSuite(this.output);

  void recordAsyncError(Object error, StackTrace stack, String source) {
    asyncErrors.add({
      'source': source,
      'caseId': _currentCase,
      'elapsedMs': clock.elapsedMicroseconds / 1000,
      'type': error.runtimeType.toString(),
      'message': error.toString(),
      'stack': stack.toString()
    });
  }

  void _checkAsync() => _require(asyncErrors.isEmpty,
      'An asynchronous Flutter/platform error was recorded.');

  Future<bool> run() async {
    final hasMdk = await File('$_fixtureDirectory/fallback.mkv').exists();
    final specs = <_FixtureSpec>[
      _FixtureSpec('h264-1080p-r1', 'h264-1080p.mp4', 1,
          width: 1920, height: 1080, codec: 'h264', screenshot: !hasMdk),
      const _FixtureSpec('h264-1080p-r2', 'h264-1080p.mp4', 2,
          width: 1920, height: 1080, codec: 'h264'),
      const _FixtureSpec('hevc-4k-r1', 'hevc-4k.mp4', 1,
          width: 3840, height: 2160, codec: 'hevc', screenshot: true),
      const _FixtureSpec('hevc-4k-r2', 'hevc-4k.mp4', 2,
          width: 3840, height: 2160, codec: 'hevc'),
      if (hasMdk)
        const _FixtureSpec('mdk-fallback', 'fallback.mkv', 1, screenshot: true),
    ];
    metadata['optionalMdkCase'] = hasMdk
        ? 'included'
        : 'not requested: fallback.mkv absent; no MDK success claim';
    for (final spec in specs) {
      final report = <String, Object?>{
        'mode': 'release',
        'id': spec.id,
        'fixture': spec.filename,
        'round': spec.round,
        'expectedEngine': spec.native ? 'AVPlayer' : 'MDK',
        'status': 'not_started',
        'providedProfile': spec.profile.toJson(),
        'requestedStartPositionMs': 0,
        'failures': <Map<String, Object?>>[],
      };
      reports.add(report);
      await _writeCase(report);
    }
    await _writeSuite('running');
    _require(_fixtureDirectory.startsWith('/'),
        'BOVA_FIXTURE_DIR must be absolute.');
    _require(await Directory(_fixtureDirectory).exists(),
        'Fixture directory is missing.');
    _require(
        await windowManager.isVisible(), 'Benchmark window is not visible.');
    metadata['ffiOverridePresent'] =
        Platform.environment.containsKey('BOVA_FFI_LIBRARY');
    _require(metadata['ffiOverridePresent'] == false,
        'Unset BOVA_FFI_LIBRARY to verify the bundled Rust library.');
    final executable = File(Platform.resolvedExecutable);
    final library =
        File('${executable.parent.path}/../Frameworks/libbova_ffi.dylib');
    metadata['bundledRustLibraryExists'] = await library.exists();
    _require(metadata['bundledRustLibraryExists'] == true,
        'Bundled libbova_ffi.dylib is missing.');
    metadata['bundledRustLibrary'] = await library.resolveSymbolicLinks();
    metadata['bundledRustSha256'] =
        (await sha256.bind(library.openRead()).first).toString();
    metadata['rustBridgeAvailable'] = RustPlaybackBridge.isAvailable;
    _require(metadata['rustBridgeAvailable'] == true,
        'RustPlaybackBridge.isAvailable returned false.');
    metadata['nativeChannelAvailable'] =
        await NativeAvPlayerController.isAvailable();
    _require(metadata['nativeChannelAvailable'] == true,
        'Real bova/avplayer channel is unavailable.');
    metadata['initialDebugState'] = await _waitForZero();

    var safeToContinue = true;
    for (var index = 0; index < specs.length; index++) {
      final report = reports[index];
      if (!safeToContinue) {
        report['status'] = 'not_run';
        _failure(
            report,
            StateError(
                'Previous case did not cleanly release, or asynchronous errors occurred.'),
            StackTrace.current);
        await _writeCase(report);
        continue;
      }
      safeToContinue = await _runCase(specs[index], report);
      await _writeSuite('running');
    }
    metadata['finalDebugState'] = await _waitForZero();
    final passed = reports.length >= 4 &&
        reports.every((r) => r['status'] == 'passed') &&
        asyncErrors.isEmpty;
    await _writeSuite(passed ? 'passed' : 'failed');
    return passed;
  }

  Future<bool> _runCase(_FixtureSpec spec, Map<String, Object?> report) async {
    _currentCase = spec.id;
    final caseClock = Stopwatch()..start();
    final metrics = _RecordingMetrics(caseClock);
    report['startedUtc'] = DateTime.now().toUtc().toIso8601String();
    report['status'] = 'running';
    report['samples'] = metrics.samples;
    await _writeCase(report);
    var clean = false;
    try {
      _checkAsync();
      report['debugBefore'] = await _waitForZero();
      final file = File('$_fixtureDirectory/${spec.filename}');
      _require(await file.exists(), 'Missing fixture ${spec.filename}.');
      final size = await file.length();
      _require(size > 0, 'Fixture ${spec.filename} is empty.');
      report['fixtureBytes'] = size;
      report['fixtureSha256'] =
          (await sha256.bind(file.openRead()).first).toString();
      final request = PlaybackRequest(
          url: file.uri.toString(),
          title: '${spec.filename} · ${spec.id}',
          startPosition: Duration.zero,
          autoplay: true,
          volume: 0,
          profile: spec.profile);
      final coordinator = PlaybackCoordinator(
          request: request,
          nativeControllerFactory: () =>
              NativeAvPlayerController(metrics: metrics));
      _current = coordinator;
      await _hostKey.currentState!.show(coordinator);
      if (spec.native) {
        await _runNative(spec, coordinator, metrics, caseClock, report);
      } else {
        await _runMdk(coordinator, caseClock, report);
      }
      _checkAsync();
    } catch (error, stack) {
      _failure(report, error, stack);
    } finally {
      // Preserve the measured values even when a zero-frame interval, wrong
      // route, low FPS, early EOS, or another check failed. Never replace them
      // with a synthetic zero, a successful budget verdict, or a fresh window.
      if (spec.native) {
        final begin = report['selectedSampleStartIndex'] as int?;
        final selected = begin == null
            ? <Map<String, Object?>>[]
            : metrics.samples.skip(begin).take(8).toList(growable: false);
        final steady = selected.skip(2).toList(growable: false);
        report['completeEightSampleWindow'] = selected.length == 8;
        report['observedSelectedSampleCount'] = selected.length;
        report['productionMetricsSampleCount'] = metrics.sampleCount;
        report['benchmarkWarmupSampleIndices'] =
            selected.take(2).map((s) => s['index']).toList();
        report['steadySampleIndices'] = steady.map((s) => s['index']).toList();
        report['measurement'] ??= steady.isEmpty
            ? {
                'steadySampleCount': 0,
                'textureConsumptionFps': null,
                'averageProcessCpuPercent': null,
                'averageGpuPercent': null,
                'droppedFrames': null,
                'reason': 'No complete steady samples.'
              }
            : _summarize(
                steady,
                PerformanceBudget.forResolution(
                    width: spec.width, height: spec.height));
        report['productionReportSummary'] = metrics
            .report(
                budget: PerformanceBudget.forResolution(
                    width: spec.width, height: spec.height))
            .summary();
        final snapshots =
            (report['snapshots'] as List?)?.cast<Map<String, Object?>>() ?? [];
        for (final sample in metrics.samples) {
          final after = snapshots.indexWhere((snap) =>
              _number(snap['requestedAtCaseElapsedMs']) >=
              _number(sample['receivedAtCaseElapsedMs']));
          if (after >= 0) {
            final snap = snapshots[after];
            sample['followingNativeSnapshot'] = {
              'index': after,
              'position': snap['position'],
              'isPlaying': snap['isPlaying'],
              'rate': snap['rate'],
              'timeControlStatus': snap['timeControlStatus'],
              'renderedFramesTotal': snap['renderedFramesTotal'],
              'requestedAtCaseElapsedMs': snap['requestedAtCaseElapsedMs'],
              'receivedAtCaseElapsedMs': snap['receivedAtCaseElapsedMs'],
              'note':
                  'Independent real snapshot after event receipt, not an atomic part of the CPU/frame interval.',
            };
          }
        }
        // Freeze pre-screenshot observations; subsequent PNG/readback work must
        // not silently become part of the measured CPU/FPS window.
        report['samples'] = metrics.samples
            .map((sample) => Map<String, Object?>.of(sample))
            .toList();
      }
      // Capture the designated cases even on a measurement failure, if a real
      // Texture exists. A screenshot of a failed case is diagnostic, not success.
      if (spec.screenshot && _current != null && _textureIds().isNotEmpty) {
        try {
          final screenshot = await _capture(spec.id);
          report['screenshot'] = screenshot;
          final sampled = screenshot['centerSamplePixels'] as int;
          _require(
              sampled > 0 &&
                  (screenshot['centerNonBlackPixels'] as int) > sampled * 0.1 &&
                  (screenshot['centerColorfulPixels'] as int) >
                      sampled * 0.02 &&
                  (screenshot['centerDistinctRgbValues'] as int) > 8,
              'The real testsrc2 center video region is black/flat, not multicolor; PNG retained for diagnosis.');
        } catch (error, stack) {
          _failure(report, error, stack);
        }
      } else if (spec.screenshot && (report['failures'] as List).isEmpty) {
        _failure(report, StateError('Required screenshot has no live Texture.'),
            StackTrace.current);
      }
      final cleanupWatch = Stopwatch()..start();
      final cleanup = <String, Object?>{};
      report['cleanup'] = cleanup;
      try {
        final mdk = _findMdk();
        cleanup['mdkShutdownRequested'] = mdk != null;
        if (mdk != null)
          await mdk.shutdown().timeout(const Duration(seconds: 8));
      } catch (error, stack) {
        cleanup['mdkShutdownFailed'] = true;
        _failure(report, error, stack);
      }
      try {
        await _current?.close().timeout(const Duration(seconds: 8));
        cleanup['coordinatorCloseCompleted'] = true;
      } catch (error, stack) {
        cleanup['coordinatorCloseCompleted'] = false;
        _failure(report, error, stack);
      }
      try {
        await _hostKey.currentState!.show(null);
        cleanup['debugAfter'] = await _waitForZero();
        clean = cleanup['mdkShutdownFailed'] != true &&
            cleanup['coordinatorCloseCompleted'] == true;
      } catch (error, stack) {
        _failure(report, error, stack);
      }
      cleanup['elapsedMs'] = cleanupWatch.elapsedMicroseconds / 1000;
      report['elapsedMs'] = caseClock.elapsedMicroseconds / 1000;
      report['endedUtc'] = DateTime.now().toUtc().toIso8601String();
      report['status'] =
          (report['failures'] as List).isEmpty && clean ? 'passed' : 'failed';
      _current = null;
      await _writeCase(report);
      stdout.writeln('${spec.id}: ${report['status']}');
      _currentCase = null;
    }
    return clean && asyncErrors.isEmpty;
  }

  void _verifyNativeRoute(
      PlaybackCoordinator coordinator, Map<String, Object?> report) {
    final value = coordinator.value;
    report['route'] = _route(value);
    if (value.phase == CoordinatedPlaybackPhase.routing) return;
    _require(
        value.phase == CoordinatedPlaybackPhase.native &&
            value.decision?.route == PlaybackRoute.native,
        'Native fixture was misrouted or fell back: ${value.phase.name}.');
    _require(value.decision?.fromRust == true,
        'Native route did not come from the real Rust bridge.');
    _require(value.fallbackCount == 0,
        'Native fixture unexpectedly triggered fallback.');
    _require(coordinator.nativeController?.value.failure == null,
        'Native controller reported a failure.');
  }

  Future<void> _runNative(
      _FixtureSpec spec,
      PlaybackCoordinator coordinator,
      _RecordingMetrics metrics,
      Stopwatch caseClock,
      Map<String, Object?> report) async {
    final snapshots = <Map<String, Object?>>[];
    report['snapshots'] = snapshots;
    Map<String, Object?>? first;
    NativeAvPlayerController? controller;
    final firstFrameWait = Stopwatch()..start();
    while (first == null) {
      _checkAsync();
      _verifyNativeRoute(coordinator, report);
      controller = coordinator.nativeController;
      if (controller != null &&
          controller.value.isInitialized &&
          controller.playerId != null) {
        final snap = await _snapshot(controller.playerId!, caseClock);
        snapshots.add(snap);
        // Also retain pre-consumption snapshots to diagnose captured-but-never-
        // consumed frames. Ready/notifications alone cannot satisfy this gate.
        if (controller.value.hasFirstFrame &&
            snap['isPlaying'] == true &&
            _counter(snap, 'renderedFramesTotal') > 0 &&
            _counter(snap, 'consumedFramesTotal') > 0) {
          final ids = _textureIds();
          _require(
              controller.value.textureId != null &&
                  ids.contains(controller.value.textureId),
              'No mounted real Texture matches the native controller textureId.');
          report['textureIdsAtFirstConsumption'] = ids;
          first = snap;
        }
      }
      _require(firstFrameWait.elapsed < const Duration(seconds: 70),
          'Timed out waiting for actual Flutter texture consumption.');
      if (first == null) await Future<void>.delayed(_pollInterval);
    }
    final native = controller!;
    report['firstConsumedSnapshot'] = first;
    report['startupMs'] = first['firstConsumedFrameMs'];
    report['startupSource'] =
        'Native monotonic prepare-start to first successful Flutter copyPixelBuffer';
    report['controllerMetricsStartupMs'] = metrics.startupMs;
    report['playerId'] = native.playerId;
    report['textureId'] = native.value.textureId;
    _validateSnapshot(first, spec);
    _require((_number(first['duration']) - 12).abs() <= 0.5,
        'Native fixture duration is not approximately 12 seconds.');
    _require(_number(first['firstConsumedFrameMs']) >= 0,
        'Native consumption startup timestamp is unavailable.');
    final begin = metrics.samples.length;
    report['selectedSampleStartIndex'] = begin;
    final wait = Stopwatch()..start();
    var previous = first;
    while (metrics.samples.length < begin + 8) {
      _checkAsync();
      _verifyNativeRoute(coordinator, report);
      _require(identical(native, coordinator.nativeController),
          'Native controller changed during one case.');
      _require(native.value.phase != NativePlaybackPhase.ended,
          'Fixture reached EOS before eight real post-first-frame samples.');
      final snap = await _snapshot(native.playerId!, caseClock);
      snapshots.add(snap); // Retain an anomalous snapshot before any assertion.
      _validateSnapshot(snap, spec);
      _checkMonotonic(previous, snap);
      previous = snap;
      _require(wait.elapsed < const Duration(seconds: 16),
          'Timed out waiting for eight real native samples.');
      await Future<void>.delayed(_pollInterval);
    }
    final last = await _snapshot(native.playerId!, caseClock);
    snapshots.add(last);
    report['lastMeasuredSnapshot'] = last;
    _validateSnapshot(last, spec);
    _checkMonotonic(previous, last);
    final selected =
        metrics.samples.skip(begin).take(8).toList(growable: false);
    final steady = selected.skip(2).toList(growable: false);
    final budget =
        PerformanceBudget.forResolution(width: spec.width, height: spec.height);
    final measurement = _summarize(steady, budget);
    report['lastMeasuredSnapshot'] = last;
    report['selectedSampleEndExclusive'] = begin + 8;
    report['benchmarkWarmupSampleIndices'] =
        selected.take(2).map((s) => s['index']).toList();
    report['steadySampleIndices'] = steady.map((s) => s['index']).toList();
    report['measurement'] = measurement;
    report['positionAdvanceSeconds'] =
        _number(last['position']) - _number(first['position']);
    report['distinctConsumptionIncrease'] =
        _counter(last, 'renderedFramesTotal') -
            _counter(first, 'renderedFramesTotal');
    final firstSnapshotIndex = snapshots.indexOf(first);
    final nonPlaying = <int>[
      for (var i = firstSnapshotIndex; i < snapshots.length; i++)
        if (snapshots[i]['isPlaying'] != true) i,
    ];
    report['nonPlayingSnapshotIndicesAfterFirstConsumption'] = nonPlaying;
    report['continuouslyPlayingInObservedSnapshots'] = nonPlaying.isEmpty;
    report['endControllerState'] = {
      'phase': native.value.phase.name,
      'isPlaying': native.value.isPlaying,
      'wantsToPlay': native.value.wantsToPlay,
      'positionMs': native.value.position.inMilliseconds,
      'actionRevision': native.value.actionRevision
    };
    _require(
        steady.length >= 6 && steady.every((s) => _counter(s, 'frames') > 0),
        'At least six steady native samples must each contain real distinct consumed frames.');
    _require(
        _counter(last, 'renderedFramesTotal') >
            _counter(first, 'renderedFramesTotal'),
        'Distinct Flutter-consumed frame count did not increase.');
    _require(_number(last['position']) - _number(first['position']) >= 6,
        'Real native playback position did not advance by at least six seconds.');
    _require(last['isPlaying'] == true && nonPlaying.isEmpty,
        'Playback paused/stopped/buffered during the uninterrupted measurement; inspect snapshots, do not assume a texture bug.');
    _require(_number(measurement['textureConsumptionFps']) >= budget.minFps,
        'Measured texture-consumption FPS is below the unchanged production minimum target ${budget.minFps}; not smooth-playback success.');
    _verifyNativeRoute(coordinator, report);
    _require(_textureIds().contains(native.value.textureId),
        'Native Texture disappeared during measurement.');
    report['productionMetricsSampleCount'] = metrics.sampleCount;
    report['productionReportSummary'] = metrics
        .report(
            budget: PerformanceBudget.forResolution(
                width: spec.width, height: spec.height))
        .summary();
    report['productionReportNote'] =
        'Production skips session samples 0/1; selected benchmark window separately skips its first 2 post-first-consumption samples.';
    report['positionAdvanceSeconds'] =
        _number(last['position']) - _number(first['position']);
    report['distinctConsumptionIncrease'] =
        _counter(last, 'renderedFramesTotal') -
            _counter(first, 'renderedFramesTotal');
    report['gpuPercent'] = null;
    report['droppedFrames'] = null;
    report['unknownReason'] =
        'Native AVPlayer instrumentation does not measure GPU utilization or decoder/presentation drops.';
  }

  Future<void> _runMdk(PlaybackCoordinator coordinator, Stopwatch caseClock,
      Map<String, Object?> report) async {
    final observations = <Map<String, Object?>>[];
    report['observations'] = observations;
    final wait = Stopwatch()..start();
    MdkPlayerPageState? state;
    while (state?.controller?.value.isInitialized != true ||
        state?.controller?.value.isPlaying != true) {
      _checkAsync();
      report['route'] = _route(coordinator.value);
      _require(
          coordinator.value.phase == CoordinatedPlaybackPhase.routing ||
              coordinator.value.phase == CoordinatedPlaybackPhase.mdk,
          'MKV fixture was not routed directly to MDK.');
      state = _findMdk();
      _require(state?.controller?.value.hasError != true,
          'Actual MDK controller reported a playback error.');
      _require(wait.elapsed < const Duration(seconds: 40),
          'Timed out waiting for actual MDK initialization/playback.');
      await Future<void>.delayed(_pollInterval);
    }
    final mdk = state!;
    final controller = mdk.controller!;
    _require(
        coordinator.value.phase == CoordinatedPlaybackPhase.mdk &&
            coordinator.value.decision?.route == PlaybackRoute.fallback,
        'Actual MDK route does not match MKV expectation.');
    _require(
        coordinator.nativeController == null &&
            coordinator.value.fallbackCount == 0,
        'MKV should directly select MDK without creating/failing an AVPlayer.');
    _require(controller.getMediaInfo() != null,
        'FVP/MDK did not expose actual media information.');
    _require(
        _textureIds().isNotEmpty, 'MDK did not mount a real Flutter Texture.');
    report['fvpMdkMediaInfoAvailable'] = true;
    report['textureIds'] = _textureIds();
    final startedPosition = controller.value.position;
    var previousPosition = startedPosition;
    final playbackWait = Stopwatch()..start();
    while (true) {
      _checkAsync();
      final value = controller.value;
      _require(
          identical(mdk.controller, controller) &&
              value.isInitialized &&
              value.isPlaying &&
              !value.hasError,
          'MDK failed or stopped during the two-second playback check.');
      _require(value.size.width > 0 && value.size.height > 0,
          'MDK video dimensions are zero.');
      _require(value.position >= previousPosition,
          'MDK playback position moved backwards.');
      observations.add({
        'atCaseElapsedMs': caseClock.elapsedMicroseconds / 1000,
        'positionMs': value.position.inMilliseconds,
        'durationMs': value.duration.inMilliseconds,
        'width': value.size.width,
        'height': value.size.height,
        'isPlaying': value.isPlaying,
        'isBuffering': value.isBuffering
      });
      previousPosition = value.position;
      if (playbackWait.elapsed >= const Duration(seconds: 2) &&
          value.position - startedPosition >= const Duration(seconds: 2)) break;
      _require(playbackWait.elapsed < const Duration(seconds: 12),
          'MDK did not advance two seconds before timeout.');
      await Future<void>.delayed(_pollInterval);
    }
    report['route'] = _route(coordinator.value);
    report['playedPositionMs'] =
        (controller.value.position - startedPosition).inMilliseconds;
    report['observedWallMs'] = playbackWait.elapsedMicroseconds / 1000;
    report['nativeDebugDuringMdk'] = await _waitForZero();
    report['measurement'] = {
      'cpuPercent': null,
      'gpuPercent': null,
      'droppedFrames': null,
      'textureConsumptionFps': null,
      'startupMs': null,
      'unknownReason':
          'This MDK production API supplies position/size, not native CPU, copy-consumption counters, or first-consumed-frame timing.',
    };
  }

  Future<Map<String, Object?>> _capture(String id) async {
    await WidgetsBinding.instance.endOfFrame
        .timeout(const Duration(seconds: 5));
    final object = _captureKey.currentContext?.findRenderObject();
    _require(
        object is RenderRepaintBoundary &&
            object.hasSize &&
            !object.size.isEmpty,
        'No painted RepaintBoundary is available for a real screenshot.');
    final boundary = object as RenderRepaintBoundary;
    var abandoned = false;
    final pending = boundary.toImage(pixelRatio: 1);
    unawaited(pending.then<void>((image) {
      if (abandoned) image.dispose();
    }, onError: (Object _, StackTrace __) {}));
    ui.Image image;
    try {
      image = await pending.timeout(const Duration(seconds: 10));
    } catch (_) {
      abandoned = true;
      rethrow;
    }
    try {
      final png = await image
          .toByteData(format: ui.ImageByteFormat.png)
          .timeout(const Duration(seconds: 10));
      _require(
          png != null &&
              png.lengthInBytes > 0 &&
              image.width > 0 &&
              image.height > 0,
          'Actual screenshot capture returned no image data.');
      final bytes =
          png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      final file = File('${output.path}/$id.png');
      await file.writeAsBytes(bytes, flush: true);
      final rgba = await image
          .toByteData(format: ui.ImageByteFormat.rawRgba)
          .timeout(const Duration(seconds: 10));
      var sampled = 0;
      var nonBlack = 0;
      var colorful = 0;
      final colors = <int>{};
      if (rgba != null) {
        final pixels =
            rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes);
        // Center excludes all player control bars; raw diagnostics, not a claim
        // about source content or physical display presentation.
        for (var y = image.height ~/ 3; y < image.height * 2 ~/ 3; y += 8) {
          for (var x = image.width ~/ 3; x < image.width * 2 ~/ 3; x += 8) {
            final offset = (y * image.width + x) * 4;
            final r = pixels[offset],
                g = pixels[offset + 1],
                b = pixels[offset + 2];
            sampled++;
            if (r > 8 || g > 8 || b > 8) nonBlack++;
            if (math.max(r, math.max(g, b)) - math.min(r, math.min(g, b)) >= 24)
              colorful++;
            colors.add((r << 16) | (g << 8) | b);
          }
        }
      }
      return {
        'file': '$id.png',
        'width': image.width,
        'height': image.height,
        'bytes': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
        'source': 'Live RenderRepaintBoundary.toImage(pixelRatio: 1)',
        'centerSamplePixels': sampled,
        'centerNonBlackPixels': nonBlack,
        'centerColorfulPixels': colorful,
        'centerDistinctRgbValues': colors.length,
        'physicalDisplayProof': false
      };
    } finally {
      image.dispose();
    }
  }

  Future<Map<String, Object?>> _waitForZero() async {
    final wait = Stopwatch()..start();
    var consecutive = 0;
    Map<String, Object?> last = {};
    while (true) {
      last = await _callMap('debugState');
      final local = _counter(last, 'hostCount');
      final total = _counter(last, 'totalHostCount');
      consecutive = local == 0 && total == 0 ? consecutive + 1 : 0;
      if (consecutive >= 2) {
        return {
          ...last,
          'consecutiveZeroObservations': consecutive,
          'waitElapsedMs': wait.elapsedMicroseconds / 1000
        };
      }
      _require(wait.elapsed < const Duration(seconds: 12),
          'Native resources did not reach totalHostCount == 0: $last');
      await Future<void>.delayed(_pollInterval);
    }
  }

  void _failure(Map<String, Object?> report, Object error, StackTrace stack) {
    (report['failures'] as List).add({
      'type': error.runtimeType.toString(),
      'message': error.toString(),
      'stack': stack.toString()
    });
  }

  Future<void> recordFatal(Object error, StackTrace stack) async {
    _fatal = {
      'type': error.runtimeType.toString(),
      'message': error.toString(),
      'stack': stack.toString()
    };
    try {
      await _current?.close().timeout(const Duration(seconds: 8));
    } catch (_) {}
    for (final report in reports) {
      if (report['status'] == 'running' || report['status'] == 'not_started') {
        report['status'] = 'failed';
        _failure(report, error, stack);
        await _writeCase(report);
      }
    }
    await _writeSuite('failed');
    stderr.writeln('BOVA_BENCHMARK_RESULT=${output.path}/suite.json');
  }

  Future<void> _writeCase(Map<String, Object?> report) =>
      _writeJson(File('${output.path}/${report['id']}.json'), report);

  Future<void> _writeSuite(String status) =>
      _writeJson(File('${output.path}/suite.json'), {
        'schemaVersion': 1,
        'mode': 'release',
        'status': status,
        'exitCode': status == 'passed'
            ? 0
            : status == 'running'
                ? null
                : 1,
        'updatedUtc': DateTime.now().toUtc().toIso8601String(),
        'elapsedMs': clock.elapsedMicroseconds / 1000,
        'metadata': metadata,
        'fatal': _fatal,
        'asyncErrors': asyncErrors,
        'cases': reports
            .map((report) => {
                  'id': report['id'],
                  'fixture': report['fixture'],
                  'status': report['status'],
                  'json': '${report['id']}.json',
                  'expectedEngine': report['expectedEngine'],
                  'startupMs': report['startupMs'],
                  'measurement': report['measurement'],
                  'screenshot': report['screenshot'],
                  'failureCount': (report['failures'] as List).length,
                })
            .toList(),
      });
}

Map<String, Object?> _route(CoordinatedPlaybackValue value) => {
      'phase': value.phase.name,
      'route': value.decision?.route.name,
      'engine': value.decision?.engine,
      'fromRust': value.decision?.fromRust,
      'reason': value.decision?.reason,
      'fallbackCount': value.fallbackCount,
    };

Future<Map<String, Object?>> _callMap(String method,
    [Map<String, Object?>? arguments]) async {
  final response = await _channel
      .invokeMethod<Map>(method, arguments)
      .timeout(const Duration(seconds: 3));
  _require(response != null, '$method returned no native response.');
  return response!.map((key, value) => MapEntry(key.toString(), value));
}

Future<Map<String, Object?>> _snapshot(int playerId, Stopwatch clock) async {
  final requested = clock.elapsedMicroseconds / 1000;
  final result = await _callMap('snapshot', {'playerId': playerId});
  return {
    ...result,
    'requestedAtCaseElapsedMs': requested,
    'receivedAtCaseElapsedMs': clock.elapsedMicroseconds / 1000
  };
}

void _validateSnapshot(Map<String, Object?> snap, _FixtureSpec spec) {
  _require(
      _number(snap['width']) == spec.width &&
          _number(snap['height']) == spec.height,
      'Real native video dimensions do not match the fixture profile.');
  _require(snap['hasFrame'] == true && snap['ioSurfaceBacked'] == true,
      'A live IOSurface-backed video frame is missing.');
  final captured = _counter(snap, 'capturedFramesTotal');
  final rendered = _counter(snap, 'renderedFramesTotal');
  final consumed = _counter(snap, 'consumedFramesTotal');
  final calls = _counter(snap, 'copyPixelBufferCallsTotal');
  _require(
      rendered > 0 &&
          captured >= rendered &&
          consumed >= rendered &&
          calls >= consumed,
      'Native captured/distinct-consumed/repeated-copy counters violate their contract.');
  _require(
      _number(snap['position']) >= 0, 'Native playback position is invalid.');
  _require((_number(snap['requestedRate']) - 1).abs() < 0.001,
      'Playback rate changed from the fixed 1x benchmark rate.');
  _require(_number(snap['volume']).abs() < 0.001,
      'Muted benchmark volume was changed.');
  if (snap['isPlaying'] == true) {
    _require((_number(snap['rate']) - 1).abs() < 0.001,
        'Actual playing rate is not 1x.');
  }
}

void _checkMonotonic(
    Map<String, Object?> previous, Map<String, Object?> current) {
  for (final key in [
    'capturedFramesTotal',
    'renderedFramesTotal',
    'consumedFramesTotal',
    'copyPixelBufferCallsTotal'
  ]) {
    _require(_counter(current, key) >= _counter(previous, key),
        '$key unexpectedly decreased.');
  }
  _require(_number(current['position']) + 0.05 >= _number(previous['position']),
      'Playback position unexpectedly moved backwards.');
}

Map<String, Object?> _summarize(
    List<Map<String, Object?>> samples, PerformanceBudget budget) {
  final elapsed =
      samples.fold<double>(0, (sum, s) => sum + _number(s['elapsedMs']));
  final frames = samples.fold<int>(0, (sum, s) => sum + _counter(s, 'frames'));
  double? weighted(String key) {
    if (samples.any((s) =>
        s[key] is! num || !(s[key] as num).isFinite || (s[key] as num) < 0))
      return null;
    return samples.fold<double>(
            0, (sum, s) => sum + _number(s[key]) * _number(s['elapsedMs'])) /
        elapsed;
  }

  double? peak(String key) => weighted(key) == null
      ? null
      : samples.map((s) => _number(s[key])).reduce(math.max);
  final fps = frames * 1000 / elapsed;
  final cpu = weighted('cpuPercent');
  final gpu = weighted('gpuPercent');
  final dropsKnown = samples.every((s) => (s['dropped'] as num) >= 0);
  final dropped = dropsKnown
      ? samples.fold<int>(0, (sum, s) => sum + _counter(s, 'dropped'))
      : null;
  return {
    'steadySampleCount': samples.length,
    'nativeMeasuredElapsedMs': elapsed,
    'distinctTextureConsumedFrames': frames,
    'textureConsumptionFps': fps,
    'minSampleTextureConsumptionFps': samples
        .map((s) => _counter(s, 'frames') * 1000 / _number(s['elapsedMs']))
        .reduce(math.min),
    'averageProcessCpuPercent': cpu,
    'peakProcessCpuPercent': peak('cpuPercent'),
    'averageGpuPercent': gpu,
    'peakGpuPercent': peak('gpuPercent'),
    'droppedFrames': dropped,
    'dropRate': dropped == null || frames + dropped == 0
        ? null
        : dropped / (frames + dropped),
    'targetsOnly': {
      'minTextureConsumptionFps': budget.minFps,
      'maxProcessCpuPercent': budget.maxCpuPercent,
      'maxDropRate': budget.maxDropRate,
      'maxGpuPercent': budget.maxGpuPercent > 0 ? budget.maxGpuPercent : null
    },
    'fpsComparedToTarget':
        fps >= budget.minFps ? 'within_target' : 'below_target',
    'cpuComparedToTarget': cpu == null
        ? 'unknown'
        : cpu <= budget.maxCpuPercent
            ? 'within_target'
            : 'above_target',
    'performanceCertification':
        'not awarded; this is a short measured run, not an all-budget/HDR/hardware/zero-copy/display guarantee',
  };
}

List<int> _textureIds() {
  final ids = <int>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Texture) ids.add(widget.textureId);
    element.visitChildren(visit);
  }

  final context = _captureKey.currentContext;
  if (context is Element) visit(context);
  return ids;
}

MdkPlayerPageState? _findMdk() {
  MdkPlayerPageState? result;
  void visit(Element element) {
    if (element is StatefulElement && element.state is MdkPlayerPageState) {
      result = element.state as MdkPlayerPageState;
      return;
    }
    element.visitChildren(visit);
  }

  final context = _captureKey.currentContext;
  if (context is Element) visit(context);
  return result;
}

int _counter(Map<String, Object?> value, String key) {
  final number = value[key];
  _require(
      number is num &&
          number.isFinite &&
          number >= 0 &&
          number == number.roundToDouble(),
      'Missing/invalid $key counter.');
  return (number as num).toInt();
}

double _number(Object? value) {
  _require(
      value is num && value.isFinite, 'Missing/nonfinite native measurement.');
  return (value as num).toDouble();
}

void _require(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Object? _jsonSafe(Object? value) {
  if (value is num && !value.isFinite) return null;
  if (value is Map)
    return value.map((key, item) => MapEntry(key.toString(), _jsonSafe(item)));
  if (value is Iterable) return value.map(_jsonSafe).toList();
  return value;
}

Future<void> _writeJson(File file, Object? value) async {
  await file.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(_jsonSafe(value))}\n',
      flush: true);
}
