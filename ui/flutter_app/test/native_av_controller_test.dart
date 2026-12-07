import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bova_player_flutter/player/native_av_player_controller.dart';

import 'support/native_av_mock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockAvHost host;
  final controllers = <NativeAvPlayerController>[];
  setUp(() { host = MockAvHost()..install(); });
  tearDown(() async {
    for (final controller in controllers) { await controller.dispose(); }
    controllers.clear();
    host.uninstall();
  });

  NativeAvPlayerController make({Duration create = const Duration(seconds: 10), Duration prepare = const Duration(seconds: 35), Duration firstFrame = const Duration(seconds: 20)}) {
    final controller = NativeAvPlayerController(channel: host.channel, createTimeout: create, prepareTimeout: prepare,
      firstFrameTimeout: firstFrame, snapshotInterval: const Duration(hours: 1));
    controllers.add(controller);
    return controller;
  }

  test('isAvailable 检查真实通道返回值', () async {
    expect(await NativeAvPlayerController.isAvailable(channel: host.channel), isTrue);
    host.available = false;
    expect(await NativeAvPlayerController.isAvailable(channel: host.channel), isFalse);
  });

  test('prepare ready 不是首帧；startup/sample 才确认消费帧', () async {
    final controller = make();
    await controller.initialize(url: 'https://host/a.mp4', headers: {'Authorization': 'Bearer TOKEN'}, preferredBufferSeconds: 4,
      initialPosition: const Duration(seconds: 20), volume: 0.4, rate: 1.5);
    expect(controller.value.isInitialized, isTrue);
    expect(controller.value.hasFirstFrame, isFalse);
    expect(controller.value.isLoading, isTrue);
    expect(controller.value.aspectRatio, closeTo(16 / 9, 0.001));
    expect(controller.value.position, const Duration(seconds: 20));
    expect(host.arguments('prepare').single['headers'], {'Authorization': 'Bearer TOKEN'});
    expect(host.arguments('prepare').single['preferredBufferSeconds'], 4);
    expect(host.arguments('seek').single['seconds'], 20);
    await host.emit(controller.playerId!, 'startup', {'ms': 123.0});
    expect(controller.value.hasFirstFrame, isTrue);
    expect(controller.value.isLoading, isFalse);
    expect(controller.metrics.startupMs, 123);
    await host.emit(controller.playerId!, 'sample', {'frames': 24, 'elapsedMs': 1000});
    expect(controller.metrics.sampleCount, 1);
    expect(controller.metrics.report().dropVerdict.isPass, isFalse);
    await controller.pause();
    expect(controller.value.wantsToPlay, isFalse);
    await controller.setVolume(2);
    expect(host.arguments('setVolume').last['volume'], 1);
    await controller.setRate(2);
    expect(host.arguments('setRate').last['rate'], 2);
    expect(controller.value.wantsToPlay, isFalse);
    await controller.seek(const Duration(seconds: 900));
    expect(controller.value.position, const Duration(seconds: 600));
  });

  test('一个通道多个 playerId 各收自己的事件，释放一个不注销另一个', () async {
    final one = make();
    final two = make();
    await one.initialize(url: '/a.mp4');
    await two.initialize(url: '/b.mp4');
    await host.emit(one.playerId!, 'startup', {'ms': 10});
    expect(one.value.hasFirstFrame, isTrue);
    expect(two.value.hasFirstFrame, isFalse);
    await host.emit(99999, 'error', {'message': 'not ours'});
    expect(one.value.failure, isNull);
    expect(two.value.failure, isNull);
    final oldId = one.playerId!;
    await one.dispose();
    await host.emit(oldId, 'error', {'message': 'late old player'});
    expect(two.value.failure, isNull);
    await host.emit(two.playerId!, 'startup', {'ms': 20});
    expect(two.value.hasFirstFrame, isTrue);
    await host.emit(two.playerId!, 'stalled');
    expect(two.value.isLoading, isTrue);
    await host.emit(two.playerId!, 'state', {'isPlaying': true, 'isBuffering': false, 'position': 9.5});
    expect(two.value.isLoading, isFalse);
    expect(two.value.position, const Duration(milliseconds: 9500));
  });

  test('dispose 时 create 尚未返回，晚到 host 必须销毁且不会 prepare/play', () async {
    host.createGate = Completer<Map<String, dynamic>>();
    final controller = make();
    final initializing = controller.initialize(url: '/a.mp4');
    await Future<void>.delayed(Duration.zero);
    await controller.dispose();
    await controller.dispose();
    host.createGate!.complete({'playerId': 81, 'textureId': 181});
    await initializing;
    expect(host.count('prepare'), 0);
    expect(host.count('play'), 0);
    expect(host.count('pause', 81), 1);
    expect(host.count('dispose', 81), 1);
    expect(controller.value.phase, NativePlaybackPhase.disposed);
  });

  test('create timeout 后迟到结果也会释放', () async {
    host.createGate = Completer<Map<String, dynamic>>();
    final controller = make(create: const Duration(milliseconds: 15));
    await controller.initialize(url: '/a.mp4');
    expect(controller.value.failure!.kind, NativeFailureKind.create);
    host.createGate!.complete({'playerId': 82, 'textureId': 182});
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(host.count('dispose', 82), 1);
    expect(host.count('prepare'), 0);
  });

  test('prepare timeout 与首帧 timeout 分开计算', () async {
    host.prepareGate = Completer<Map<String, dynamic>>();
    final preparing = make(prepare: const Duration(milliseconds: 15), firstFrame: const Duration(milliseconds: 5));
    await preparing.initialize(url: '/a.mp4');
    expect(preparing.value.failure!.kind, NativeFailureKind.prepare);
    expect(host.count('play'), 0);
    await preparing.dispose();
    host.prepareGate!.complete({'ok': true, 'width': 1920, 'height': 1080, 'duration': 600});
    host.prepareGate = null;
    final noFrame = make(firstFrame: const Duration(milliseconds: 15));
    await noFrame.initialize(url: '/a.mp4');
    expect(noFrame.value.failure, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(noFrame.value.failure!.kind, NativeFailureKind.firstFrame);
  });

  test('暂停时不触发首帧超时，seek 等待completion后才更新位置', () async {
    final controller = make(firstFrame: const Duration(milliseconds: 15));
    await controller.initialize(url: '/a.mp4', autoplay: false);
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(controller.value.failure, isNull);
    host.seekGate = Completer<void>();
    final seeking = controller.seek(const Duration(seconds: 15));
    await Future<void>.delayed(Duration.zero);
    expect(controller.value.isSeeking, isTrue);
    expect(controller.value.position, Duration.zero);
    host.seekGate!.complete();
    await seeking;
    expect(controller.value.position, const Duration(seconds: 15));
    expect(controller.value.isSeeking, isFalse);
  });

  test('prepare早到的0秒状态/首帧不能覆盖显式续播目标', () async {
    host.prepareGate = Completer<Map<String, dynamic>>();
    final controller = make();
    final loading = controller.initialize(url: '/a.mp4', initialPosition: const Duration(seconds: 42));
    await Future<void>.delayed(Duration.zero);
    await host.emit(controller.playerId!, 'state', {'state': 'ready', 'position': 0});
    await host.emit(controller.playerId!, 'startup', {'ms': 8});
    expect(controller.value.position, const Duration(seconds: 42));
    expect(controller.value.hasFirstFrame, isFalse);
    host.prepareGate!.complete({'ok': true, 'width': 1920, 'height': 1080, 'duration': 600});
    await loading;
    await host.emit(controller.playerId!, 'sample', {'frames': 2, 'elapsedMs': 1000});
    expect(controller.value.hasFirstFrame, isTrue);
    expect(controller.value.position, const Duration(seconds: 42));
    await host.emit(controller.playerId!, 'state', {'state': 'buffering', 'isPlaying': false});
    expect(controller.value.isLoading, isTrue);
    await host.emit(controller.playerId!, 'state', {'state': 'playing', 'isPlaying': true});
    expect(controller.value.isLoading, isFalse);
  });

  test('dispose listener重入返回同一future且只释放一次', () async {
    final controller = make();
    await controller.initialize(url: '/a.mp4');
    Future<void>? nested;
    controller.addListener(() {
      if (controller.isDisposed) nested = controller.dispose();
    });
    final disposal = controller.dispose();
    await disposal;
    expect(identical(nested, disposal), isTrue);
    expect(host.count('dispose'), 1);
  });

  test('未知采样间隔不伪造成1秒；异常大时长不会溢出', () async {
    final controller = make();
    await controller.initialize(url: '/a.mp4');
    await host.emit(controller.playerId!, 'sample', {'frames': 3});
    expect(controller.metrics.sampleCount, 0);
    await host.emit(controller.playerId!, 'state', {'position': -3, 'duration': double.maxFinite});
    expect(controller.value.position, Duration.zero);
    expect(controller.value.duration.inMicroseconds, 9007199254740991);
  });

  test('prepare error 后异步 continuation 不会继续播放', () async {
    host.prepareError = PlatformException(code: 'load', message: 'unsupported asset');
    final controller = make();
    await controller.initialize(url: '/a.mp4');
    expect(controller.value.failure!.kind, NativeFailureKind.prepare);
    await controller.dispose();
    expect(host.count('play'), 0);
    expect(host.count('dispose'), 1);
  });

  test('snapshot 解析多音轨列表且 selectAudioTrack 更新当前选中音轨', () async {
    final controller = make();
    await controller.initialize(url: '/multi-audio.mp4');
    await host.emit(controller.playerId!, 'state', {
      'state': 'playing',
      'isPlaying': true,
      'audioTracks': [
        {'index': 0, 'title': '国语配音', 'language': 'zh'},
        {'index': 1, 'title': 'English Original', 'language': 'en'},
      ],
      'selectedAudioTrackIndex': 0,
    });
    expect(controller.value.audioTracks.length, 2);
    expect(controller.value.audioTracks[0]['title'], '国语配音');
    expect(controller.value.selectedAudioTrackIndex, 0);

    await controller.selectAudioTrack(1);
    expect(controller.value.selectedAudioTrackIndex, 1);
  });
}
