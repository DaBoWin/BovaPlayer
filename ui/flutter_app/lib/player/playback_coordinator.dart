import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'native_av_player_controller.dart';
import 'playback_metrics.dart';
import 'playback_request.dart';
import 'playback_router.dart';
import 'playback_session.dart';
import 'player_config.dart';

enum CoordinatedPlaybackPhase { routing, native, switchingToMdk, mdk, closed }

typedef NativeControllerFactory = NativeAvPlayerController Function();
typedef PlaybackRouteDecider = RouteDecision Function(PlaybackRequest request, bool nativeAvailable);
typedef ResumePlaybackPrompt = Future<bool> Function(Duration savedPosition);

class CoordinatedPlaybackValue {
  final CoordinatedPlaybackPhase phase;
  final PlaybackRequest request;
  final RouteDecision? decision;
  final int fallbackCount;

  const CoordinatedPlaybackValue({
    required this.phase, required this.request, this.decision, this.fallbackCount = 0,
  });
}

/// 普通页面与 detached 窗口共用的单向协调器：native → (释放) → MDK。
/// MDK 失败留在 MDK 显示错误，不重新选择 native，因此不可能引擎间无限循环。
class PlaybackCoordinator {
  final PlaybackRequest originalRequest;
  final PlaybackSession session;
  final String platform;
  final bool? nativeAvailable;
  final NativeControllerFactory _nativeControllerFactory;
  final PlaybackRouteDecider? _routeDecider;
  final ValueNotifier<CoordinatedPlaybackValue> state;
  NativeAvPlayerController? _nativeController;
  Future<void>? _startFuture;
  Future<void>? _closeFuture;
  Future<void>? _switchFuture;
  bool _closed = false;
  bool _didFallback = false;
  int _lastActionRevision = -1;

  PlaybackCoordinator({
    required PlaybackRequest request,
    PlaybackSession? session,
    String? platform,
    this.nativeAvailable,
    NativeControllerFactory? nativeControllerFactory,
    PlaybackRouteDecider? routeDecider,
  }) : originalRequest = request,
       session = session ?? PlaybackSession(request: request),
       platform = platform ?? Platform.operatingSystem,
       _nativeControllerFactory = nativeControllerFactory ?? NativeAvPlayerController.new,
       _routeDecider = routeDecider,
       state = ValueNotifier(CoordinatedPlaybackValue(phase: CoordinatedPlaybackPhase.routing, request: request));

  CoordinatedPlaybackValue get value => state.value;
  NativeAvPlayerController? get nativeController => _nativeController;

  Future<void> start({ResumePlaybackPrompt? confirmResume}) => _startFuture ??= _start(confirmResume);

  Future<void> _start(ResumePlaybackPrompt? confirmResume) async {
    var request = originalRequest;
    if (!request.hasExplicitStart && confirmResume != null) {
      final saved = await session.loadSavedPosition();
      if (_closed) return;
      if (saved != null && saved > const Duration(seconds: 5)) {
        final resume = await confirmResume(saved);
        if (_closed) return;
        // 明确“从头”也记为已解决的 resume，避免 MDK 再弹一次历史进度对话框。
        request = request.continueAt(resume ? saved : Duration.zero);
      }
    }
    if (_closed) return;
    final available = nativeAvailable ?? (platform == 'macos' && await NativeAvPlayerController.isAvailable());
    if (_closed) return;
    final decision = _routeDecider?.call(request, available) ??
        (PlayerConfig().preferMdk
            ? RouteDecision(
                route: PlaybackRoute.fallback,
                reason: '已开启优先使用 MDK 播放器',
                container: request.profile.container ??
                    MediaContainer.fromUrl(request.url),
              )
            : PlayerConfig().hasActiveAudioFilters
                ? RouteDecision(
                    route: PlaybackRoute.fallback,
                    reason: '已开启音频增强（响度归一化/均衡器/声道），使用 MDK 音频滤镜处理',
                    container: request.profile.container ??
                        MediaContainer.fromUrl(request.url),
                  )
                : PlaybackRouter.decide(
                    request.url,
                    profile: request.profile,
                    hasExternalSubtitles:
                        request.subtitles?.isNotEmpty == true,
                    platform: platform,
                    nativeAvailable: available,
                  ));
    if (decision.route == PlaybackRoute.fallback) {
      state.value = CoordinatedPlaybackValue(phase: CoordinatedPlaybackPhase.mdk, request: request, decision: decision);
      return;
    }

    final controller = _nativeControllerFactory();
    _nativeController = controller;
    controller.addListener(_onNativeValue);
    state.value = CoordinatedPlaybackValue(phase: CoordinatedPlaybackPhase.native, request: request, decision: decision);
    final buffer = const BufferPolicy().preferredDuration(
      request.bandwidthBps ?? 0,
      isLocal: PlaybackRouter.protocolForUrl(request.url) == 'local',
    );
    await controller.initialize(
      url: request.url, headers: request.effectiveHttpHeaders,
      preferredBufferSeconds: buffer, initialPosition: request.initialStreamPosition,
      autoplay: request.autoplay, volume: request.volume, rate: request.playbackRate,
    );
  }

  void _onNativeValue() {
    if (_closed || _didFallback || _nativeController == null) return;
    final native = _nativeController!.value;
    if (native.failure != null) {
      unawaited(switchToMdk(reason: '原生播放失败：${native.failure!.message}；已切换 MDK'));
      return;
    }
    if (native.phase == NativePlaybackPhase.disposed) return;
    final request = value.request;
    session.updateStream(request,
      position: native.isInitialized ? native.position : request.initialStreamPosition,
      duration: native.duration, isPaused: !native.wantsToPlay,
      volume: native.volume, playbackRate: native.rate,
    );
    if (native.hasFirstFrame) unawaited(session.start());
    if (_lastActionRevision != native.actionRevision) {
      _lastActionRevision = native.actionRevision;
      unawaited(session.reportProgress());
    }
    if (native.phase == NativePlaybackPhase.ended) unawaited(session.stop());
  }

  Future<void> switchToMdk({String reason = '手动切换 MDK（保留字幕与完整格式支持）'}) {
    if (_switchFuture != null) return _switchFuture!;
    if (_closed || _didFallback || value.phase != CoordinatedPlaybackPhase.native) return Future.value();
    _didFallback = true; // 在任何 await 之前锁定，一连串 error/timeout 只会回退一次。
    return _switchFuture = _switchToMdk(reason);
  }

  Future<void> _switchToMdk(String reason) async {
    final request = value.request;
    final controller = _nativeController!;
    final before = controller.value;
    final decision = RouteDecision(route: PlaybackRoute.fallback,
      reason: reason, container: value.decision?.container ?? MediaContainer.fromUrl(request.url));
    controller.removeListener(_onNativeValue);
    state.value = CoordinatedPlaybackValue(phase: CoordinatedPlaybackPhase.switchingToMdk,
      request: request, decision: decision, fallbackCount: 1);

    // 手动切换先停音，再尽力取最后快照；错误/未 prepare 的实例直接释放。
    if (before.failure == null && before.isInitialized) {
      unawaited(controller.pause());
      await controller.refreshSnapshot(timeout: const Duration(milliseconds: 400));
    }
    final last = controller.value;
    final position = before.hasFirstFrame ? request.absolutePositionFor(last.position) : request.initialAbsolutePosition;
    final continuation = request.continueAt(position,
      autoplay: before.wantsToPlay, volume: before.volume, playbackRate: before.rate);
    await controller.dispose();
    if (_closed) return;
    _nativeController = null;
    session.update(position: position, duration: request.absoluteDurationFor(last.duration),
      isPaused: !continuation.autoplay, volume: continuation.volume, playbackRate: continuation.playbackRate);
    state.value = CoordinatedPlaybackValue(phase: CoordinatedPlaybackPhase.mdk,
      request: continuation, decision: decision, fallbackCount: 1);
  }

  /// 关闭不等待 HTTP 上报；会话 stop 自己有序排队、超时并保存绝对进度。
  Future<void> close() {
    if (_closeFuture != null) return _closeFuture!;
    final completion = Completer<void>();
    _closeFuture = completion.future;
    _closed = true;
    final controller = _nativeController;
    controller?.removeListener(_onNativeValue);
    final release = controller?.dispose() ?? Future<void>.value();
    unawaited(session.stop());
    state.value = CoordinatedPlaybackValue(phase: CoordinatedPlaybackPhase.closed,
      request: value.request, decision: value.decision, fallbackCount: value.fallbackCount);
    release.then(completion.complete, onError: completion.completeError);
    return completion.future;
  }

  Future<void> dispose() => close();
}
