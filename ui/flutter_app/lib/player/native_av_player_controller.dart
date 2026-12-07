import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'playback_metrics.dart';

enum NativePlaybackPhase { idle, creating, preparing, ready, playing, paused, ended, failed, disposed }
enum NativeFailureKind { create, prepare, firstFrame, playback, command }

class NativePlaybackFailure {
  final NativeFailureKind kind;
  final String message;
  const NativePlaybackFailure(this.kind, this.message);
  @override
  String toString() => message;
}

class NativeAvPlayerValue {
  final NativePlaybackPhase phase;
  final int? playerId;
  final int? textureId;
  final bool isInitialized;
  final bool hasFirstFrame;
  final bool isPlaying;
  final bool wantsToPlay;
  final bool isBuffering;
  final bool isSeeking;
  final Duration position;
  final Duration duration;
  final double width;
  final double height;
  final double volume;
  final double rate;
  final int actionRevision;
  final List<Map<String, String>> audioTracks;
  final int selectedAudioTrackIndex;
  final String? audioDiagnostics;
  final NativePlaybackFailure? failure;

  const NativeAvPlayerValue({
    this.phase = NativePlaybackPhase.idle, this.playerId, this.textureId,
    this.isInitialized = false, this.hasFirstFrame = false,
    this.isPlaying = false, this.wantsToPlay = false, this.isBuffering = false,
    this.isSeeking = false, this.position = Duration.zero, this.duration = Duration.zero,
    this.width = 0, this.height = 0, this.volume = 1, this.rate = 1,
    this.actionRevision = 0,
    this.audioTracks = const [],
    this.selectedAudioTrackIndex = 0,
    this.audioDiagnostics,
    this.failure,
  });

  double get aspectRatio => width > 0 && height > 0 ? width / height : 16 / 9;
  bool get isLoading => phase == NativePlaybackPhase.creating || phase == NativePlaybackPhase.preparing ||
      (failure == null && wantsToPlay && (!hasFirstFrame || isBuffering || isSeeking));

  NativeAvPlayerValue copyWith({
    NativePlaybackPhase? phase, int? playerId, int? textureId, bool clearHost = false,
    bool? isInitialized, bool? hasFirstFrame, bool? isPlaying, bool? wantsToPlay,
    bool? isBuffering, bool? isSeeking, Duration? position, Duration? duration,
    double? width, double? height, double? volume, double? rate, int? actionRevision,
    List<Map<String, String>>? audioTracks, int? selectedAudioTrackIndex,
    String? audioDiagnostics,
    NativePlaybackFailure? failure,
  }) => NativeAvPlayerValue(
    phase: phase ?? this.phase, playerId: clearHost ? null : playerId ?? this.playerId,
    textureId: clearHost ? null : textureId ?? this.textureId,
    isInitialized: isInitialized ?? this.isInitialized, hasFirstFrame: hasFirstFrame ?? this.hasFirstFrame,
    isPlaying: isPlaying ?? this.isPlaying, wantsToPlay: wantsToPlay ?? this.wantsToPlay,
    isBuffering: isBuffering ?? this.isBuffering, isSeeking: isSeeking ?? this.isSeeking,
    position: position ?? this.position, duration: duration ?? this.duration,
    width: width ?? this.width, height: height ?? this.height,
    volume: volume ?? this.volume, rate: rate ?? this.rate,
    actionRevision: actionRevision ?? this.actionRevision,
    audioTracks: audioTracks ?? this.audioTracks,
    selectedAudioTrackIndex: selectedAudioTrackIndex ?? this.selectedAudioTrackIndex,
    audioDiagnostics: audioDiagnostics ?? this.audioDiagnostics,
    failure: failure ?? this.failure,
  );
}

/// bova/avplayer 的唯一事件入口按 playerId 分发，不让页面覆盖其他播放器的 handler。
/// dispose 立即失效所有异步 continuation；晚到的 create 仍会成对 pause/dispose。
class NativeAvPlayerController {
  static const defaultChannel = MethodChannel('bova/avplayer');
  final MethodChannel channel;
  final Duration createTimeout;
  final Duration prepareTimeout;
  final Duration firstFrameTimeout;
  final Duration commandTimeout;
  final Duration releaseTimeout;
  final Duration snapshotInterval;
  final PlaybackMetrics metrics;
  final ValueNotifier<NativeAvPlayerValue> state = ValueNotifier(const NativeAvPlayerValue());
  late final _NativeAvEventDispatcher _dispatcher;
  final Set<int> _releasedHosts = {};
  Timer? _snapshotTimer;
  Timer? _firstFrameTimer;
  Future<void>? _initializeFuture;
  Future<void>? _disposeFuture;
  bool _disposed = false;
  bool _snapshotInFlight = false;
  bool _hasAppliedInitialPosition = false;
  int _seekGeneration = 0;
  int? _hostId;

  NativeAvPlayerController({
    this.channel = defaultChannel,
    this.createTimeout = const Duration(seconds: 10),
    this.prepareTimeout = const Duration(seconds: 35),
    this.firstFrameTimeout = const Duration(seconds: 20),
    this.commandTimeout = const Duration(seconds: 15),
    this.releaseTimeout = const Duration(seconds: 2),
    this.snapshotInterval = const Duration(milliseconds: 500),
    PlaybackMetrics? metrics,
  }) : metrics = metrics ?? PlaybackMetrics() {
    _dispatcher = _NativeAvEventDispatcher.attach(channel, this);
  }

  NativeAvPlayerValue get value => state.value;
  int? get playerId => _hostId;
  bool get isDisposed => _disposed;
  bool get _active => !_disposed && value.failure == null;

  void addListener(VoidCallback listener) => state.addListener(listener);
  void removeListener(VoidCallback listener) => state.removeListener(listener);

  static Future<bool> isAvailable({MethodChannel channel = defaultChannel, Duration timeout = const Duration(seconds: 3)}) async {
    try {
      final response = await channel.invokeMethod<Map>('isAvailable').timeout(timeout);
      return response?['available'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 返回时 prepare/play 命令已完成；首帧仍需观察 state.hasFirstFrame，不能把 ready 当首帧。
  Future<void> initialize({
    required String url, Map<String, String>? headers, double preferredBufferSeconds = 0,
    Duration initialPosition = Duration.zero, bool autoplay = true, double volume = 1, double rate = 1,
  }) => _initializeFuture ??= _initialize(
    url: url, headers: headers, preferredBufferSeconds: preferredBufferSeconds,
    initialPosition: initialPosition, autoplay: autoplay, volume: volume, rate: rate,
  );

  Future<void> _initialize({
    required String url, Map<String, String>? headers, required double preferredBufferSeconds,
    required Duration initialPosition, required bool autoplay, required double volume, required double rate,
  }) async {
    if (!_active) return;
    _hasAppliedInitialPosition = initialPosition <= Duration.zero;
    state.value = NativeAvPlayerValue(
      phase: NativePlaybackPhase.creating, position: initialPosition,
      wantsToPlay: autoplay, volume: volume.clamp(0, 1).toDouble(), rate: rate,
    );
    var failureKind = NativeFailureKind.create;
    try {
      // _createHost 自身继续存活，timeout/dispose 后的返回值也必须销毁。
      await _createHost().timeout(createTimeout);
      if (!_active || _hostId == null) return;
      failureKind = NativeFailureKind.prepare;
      state.value = value.copyWith(phase: NativePlaybackPhase.preparing, isBuffering: true);
      metrics.markStartup();
      final prepared = await channel.invokeMethod<Map>('prepare', {
        'playerId': _hostId, 'url': url, 'headers': headers ?? <String, String>{},
        'preferredBufferSeconds': preferredBufferSeconds,
      }).timeout(prepareTimeout);
      if (!_active) return;
      if (prepared == null || prepared['ok'] != true) {
        throw StateError(prepared?['error']?.toString() ?? '原生播放器准备失败');
      }
      state.value = value.copyWith(
        phase: NativePlaybackPhase.ready, isInitialized: true,
        width: _number(prepared['width']) ?? 0, height: _number(prepared['height']) ?? 0,
        duration: _duration(prepared['duration']) ?? Duration.zero,
        audioTracks: _parseAudioTracks(prepared['audioTracks']),
        selectedAudioTrackIndex: (prepared['selectedAudioTrackIndex'] as num?)?.toInt(),
        audioDiagnostics: prepared['audioDiagnostics']?.toString(),
      );
      if (initialPosition > Duration.zero) await seek(initialPosition);
      if (!_active) return;
      _hasAppliedInitialPosition = true;
      await setVolume(volume);
      if (!_active) return;
      if (rate != 1) await setRate(rate);
      if (!_active) return;
      _snapshotTimer = Timer.periodic(snapshotInterval, (_) => unawaited(refreshSnapshot()));
      if (autoplay) {
        await play();
      } else {
        state.value = value.copyWith(phase: NativePlaybackPhase.paused, wantsToPlay: false, isBuffering: false);
      }
    } catch (error) {
      if (_active) _fail(NativePlaybackFailure(failureKind, error is TimeoutException ? '${failureKind == NativeFailureKind.create ? "创建" : "准备"}原生播放器超时' : error.toString()));
    }
  }

  Future<void> _createHost() async {
    final created = await channel.invokeMethod<Map>('create');
    final id = (created?['playerId'] as num?)?.toInt();
    final texture = (created?['textureId'] as num?)?.toInt();
    if (id == null) throw StateError('create 未返回 playerId');
    if (!_active || texture == null) {
      await _releaseHost(id);
      if (_active) throw StateError('create 未返回 textureId');
      return;
    }
    _hostId = id;
    _dispatcher.bind(id, this);
    state.value = value.copyWith(playerId: id, textureId: texture);
  }

  Future<bool> _command(String method, [Map<String, dynamic> arguments = const {}]) async {
    if (!_active || _hostId == null) return false;
    try {
      await channel.invokeMethod<void>(method, {'playerId': _hostId, ...arguments}).timeout(commandTimeout);
      return _active;
    } catch (error) {
      if (_active) _fail(NativePlaybackFailure(NativeFailureKind.command, '$method 失败：$error'));
      return false;
    }
  }

  Future<void> play() async {
    if (!_active || !value.isInitialized) return;
    state.value = value.copyWith(wantsToPlay: true, actionRevision: value.actionRevision + 1);
    _armFirstFrameTimeout();
    if (await _command('play')) {
      state.value = value.copyWith(
        phase: value.hasFirstFrame ? NativePlaybackPhase.playing : NativePlaybackPhase.ready,
        isPlaying: true, isBuffering: !value.hasFirstFrame || value.isBuffering,
      );
    }
  }

  Future<void> pause() async {
    if (!_active || !value.isInitialized) return;
    _firstFrameTimer?.cancel();
    if (await _command('pause')) {
      state.value = value.copyWith(phase: NativePlaybackPhase.paused, isPlaying: false,
        wantsToPlay: false, isBuffering: false, actionRevision: value.actionRevision + 1);
    }
  }

  Future<void> seek(Duration position) async {
    if (!_active || !value.isInitialized || _hostId == null) return;
    final generation = ++_seekGeneration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (value.duration > Duration.zero && target > value.duration) target = value.duration;
    state.value = value.copyWith(isSeeking: true);
    try {
      await channel.invokeMethod<void>('seek', {'playerId': _hostId, 'seconds': target.inMicroseconds / 1000000}).timeout(commandTimeout);
      if (!_active || generation != _seekGeneration) return;
      state.value = value.copyWith(position: target, isSeeking: false, actionRevision: value.actionRevision + 1);
    } catch (error) {
      if (_active && generation == _seekGeneration) _fail(NativePlaybackFailure(NativeFailureKind.command, 'seek 失败：$error'));
    }
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0, 1).toDouble();
    if (await _command('setVolume', {'volume': clamped})) {
      state.value = value.copyWith(volume: clamped, actionRevision: value.actionRevision + 1);
    }
  }

  Future<void> setRate(double rate) async {
    if (!rate.isFinite || rate <= 0) return;
    if (await _command('setRate', {'rate': rate})) {
      state.value = value.copyWith(rate: rate, actionRevision: value.actionRevision + 1);
    }
  }

  Future<void> selectAudioTrack(int index) async {
    if (!_active || _hostId == null || !value.isInitialized || index < 0) return;
    try {
      await channel
          .invokeMethod<void>(
              'selectAudioTrack', {'playerId': _hostId, 'index': index})
          .timeout(commandTimeout);
      if (_active) {
        state.value = value.copyWith(
          selectedAudioTrackIndex: index,
          actionRevision: value.actionRevision + 1,
        );
      }
    } catch (_) {
      // 切换可选音轨失败时不销毁原生播放会话
    }
  }

  Future<void> refreshSnapshot({Duration timeout = const Duration(seconds: 2)}) async {
    if (!_active || _hostId == null || !value.isInitialized || _snapshotInFlight) return;
    _snapshotInFlight = true;
    final seekGeneration = _seekGeneration;
    try {
      final snap = await channel.invokeMethod<Map>('snapshot', {'playerId': _hostId}).timeout(timeout);
      if (_active && snap != null && !value.isSeeking && seekGeneration == _seekGeneration) _applySnapshot(snap);
    } catch (_) {
      // 采样失败不等于播放失败；真实 error 事件及首帧 watchdog 负责回退。
    } finally {
      _snapshotInFlight = false;
    }
  }

  void _armFirstFrameTimeout() {
    _firstFrameTimer?.cancel();
    if (value.hasFirstFrame || !value.wantsToPlay) return;
    _firstFrameTimer = Timer(firstFrameTimeout, () {
      if (_active && value.wantsToPlay && !value.hasFirstFrame) {
        _fail(const NativePlaybackFailure(NativeFailureKind.firstFrame, '原生播放器已准备但首帧渲染超时'));
      }
    });
  }

  void _firstFrame() {
    if (!_active || !_hasAppliedInitialPosition) return;
    _firstFrameTimer?.cancel();
    state.value = value.copyWith(hasFirstFrame: true, isBuffering: false,
      phase: value.wantsToPlay ? NativePlaybackPhase.playing : NativePlaybackPhase.paused);
  }

  void _onEvent(Map<dynamic, dynamic> event) {
    if (!_active) return;
    switch (event['type']) {
      case 'startup':
        final ms = _number(event['ms']);
        if (ms != null) metrics.recordStartup(ms);
        _firstFrame();
        break;
      case 'sample':
        final frames = (event['frames'] as num?)?.toInt() ?? 0;
        metrics.addSample(
          frames: frames,
          dropped: (event['dropped'] as num?)?.toInt() ?? -1,
          cpuPercent: _number(event['cpuPercent']) ?? -1,
          gpuPercent: _number(event['gpuPercent']) ?? -1,
          elapsedMs: _number(event['elapsedMs']) ?? 0,
        );
        if (frames > 0 && !value.hasFirstFrame) {
          _firstFrame();
        } else {
          state.value = value.copyWith(); // 指标 UI 也能订阅刷新。
        }
        break;
      case 'error':
        _fail(NativePlaybackFailure(NativeFailureKind.playback, event['message']?.toString() ?? '原生播放错误'));
        break;
      case 'eos':
        _firstFrameTimer?.cancel();
        state.value = value.copyWith(phase: NativePlaybackPhase.ended, isPlaying: false, wantsToPlay: false, isBuffering: false);
        break;
      case 'stalled':
        state.value = value.copyWith(isBuffering: value.wantsToPlay);
        break;
      case 'state':
        _applySnapshot(event);
        break;
    }
  }

  void _applySnapshot(Map<dynamic, dynamic> snapshot) {
    final status = snapshot['state'] ?? snapshot['timeControlStatus'];
    final playing = snapshot['isPlaying'] as bool? ?? (status == 'playing' ? true : status == 'paused' ? false : value.isPlaying);
    final buffering = snapshot['isBuffering'] as bool? ?? (status == 'waiting' || status == 'buffering' || status == 'waitingToPlayAtSpecifiedRate' || status == 'stalled' ? true : status == 'playing' || status == 'paused' ? false : value.isBuffering);
    final parsedAudioTracks = _parseAudioTracks(snapshot['audioTracks']);
    state.value = value.copyWith(
      // AVFoundation 的 ready/state 可能先给出 0；显式起点 seek 完成前
      // 不允许这个临时位置覆盖续播时间或 Sessions/Playing 的起始 ticks。
      position: !_hasAppliedInitialPosition || value.isSeeking ? null : _duration(snapshot['position']),
      duration: _duration(snapshot['duration']), width: _number(snapshot['width']), height: _number(snapshot['height']),
      isPlaying: playing, isBuffering: value.wantsToPlay && buffering,
      audioTracks: parsedAudioTracks,
      selectedAudioTrackIndex: (snapshot['selectedAudioTrackIndex'] as num?)?.toInt(),
      audioDiagnostics: snapshot['audioDiagnostics']?.toString(),
      phase: value.phase == NativePlaybackPhase.ended ? null : playing && value.hasFirstFrame ? NativePlaybackPhase.playing : !value.wantsToPlay && value.isInitialized ? NativePlaybackPhase.paused : null,
    );
  }

  static List<Map<String, String>>? _parseAudioTracks(dynamic raw) {
    if (raw is! List) return null;
    return raw.whereType<Map>().map((entry) {
      return entry.map((k, v) => MapEntry(k.toString(), v.toString()));
    }).toList();
  }

  void _fail(NativePlaybackFailure failure) {
    if (!_active) return;
    _firstFrameTimer?.cancel();
    _snapshotTimer?.cancel();
    state.value = value.copyWith(phase: NativePlaybackPhase.failed, failure: failure,
      isPlaying: false, isBuffering: false, isSeeking: false);
  }

  /// 同步禁止新命令、撤销事件分发，并立即发送 pause + dispose；不等网络会话上报。
  /// 不 await 未完成的 create，但其 continuation 保证返回的 host 会被销毁。
  Future<void> dispose() {
    if (_disposeFuture != null) return _disposeFuture!;
    final completion = Completer<void>();
    _disposeFuture = completion.future; // 先发布 future，允许 disposed listener 重入。
    _disposed = true;
    _firstFrameTimer?.cancel();
    _snapshotTimer?.cancel();
    _dispatcher.detach(this);
    final id = _hostId;
    _hostId = null;
    state.value = value.copyWith(phase: NativePlaybackPhase.disposed, clearHost: true,
      isPlaying: false, wantsToPlay: false, isBuffering: false, isSeeking: false);
    final release = id == null ? Future<void>.value() : _releaseHost(id);
    release.then(completion.complete, onError: completion.completeError);
    return completion.future;
  }

  Future<void> _releaseHost(int id) async {
    if (!_releasedHosts.add(id)) return;
    Future<void> send(String method) async {
      try {
        await channel.invokeMethod<void>(method, {'playerId': id}).timeout(releaseTimeout);
      } catch (_) {
        // dispose 可能取消尚未完成的 prepare/seek；释放仍然幂等。
      }
    }
    // pause 若卡住，仍须把 dispose 立即发给 Swift。
    await Future.wait([send('pause'), send('dispose')]);
  }

  static double? _number(dynamic value) => value is num && value.isFinite ? value.toDouble() : null;
  static Duration? _duration(dynamic seconds) {
    final number = _number(seconds);
    return number == null ? null : Duration(microseconds: (number * Duration.microsecondsPerSecond).clamp(0, 9007199254740991).round());
  }
}

class _NativeAvEventDispatcher {
  static final Map<(BinaryMessenger, String), _NativeAvEventDispatcher> _instances = {};
  final MethodChannel channel;
  final Set<NativeAvPlayerController> _controllers = {};
  final Map<int, NativeAvPlayerController> _players = {};
  _NativeAvEventDispatcher(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'onEvent' || call.arguments is! Map) return null;
      final event = call.arguments as Map;
      final id = (event['playerId'] as num?)?.toInt();
      if (id != null) _players[id]?._onEvent(event);
      return null;
    });
  }

  static _NativeAvEventDispatcher attach(MethodChannel channel, NativeAvPlayerController controller) {
    final key = (channel.binaryMessenger, channel.name);
    final dispatcher = _instances.putIfAbsent(key, () => _NativeAvEventDispatcher(channel));
    dispatcher._controllers.add(controller);
    return dispatcher;
  }

  void bind(int id, NativeAvPlayerController controller) => _players[id] = controller;

  void detach(NativeAvPlayerController controller) {
    _controllers.remove(controller);
    _players.removeWhere((_, value) => identical(value, controller));
    if (_controllers.isEmpty) {
      channel.setMethodCallHandler(null);
      _instances.remove((channel.binaryMessenger, channel.name));
    }
  }
}
