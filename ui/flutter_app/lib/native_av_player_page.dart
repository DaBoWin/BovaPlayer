import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'player/native_av_player_controller.dart';
import 'player/playback_metrics.dart';
import 'player/playback_request.dart';
import 'player/player_utils.dart';

/// 只负责原生播放 UI；host、会话和一次性回退由 PlaybackCoordinator 持有。
/// Texture 是视频像素而不是 AVPlayerLayer，不能在这里宣称支持字幕合成。
class NativeAvPlayerPage extends StatefulWidget {
  final PlaybackRequest request;
  final NativeAvPlayerController controller;
  final Future<void> Function() onFallbackRequested;
  final Future<void> Function() onExit;
  final ValueChanged<int>? onSelectPlaylistIndex;
  final String? routeReason;
  final bool showMetrics;

  const NativeAvPlayerPage({
    super.key,
    required this.request,
    required this.controller,
    required this.onFallbackRequested,
    required this.onExit,
    this.onSelectPlaylistIndex,
    this.routeReason,
    this.showMetrics = false,
  });

  bool get isSubWindow => request.isSubWindow;

  @override
  State<NativeAvPlayerPage> createState() => _NativeAvPlayerPageState();
}

class _NativeAvPlayerPageState extends State<NativeAvPlayerPage> {
  static const _networkSpeedChannel =
      MethodChannel('com.bovaplayer/network_speed');

  Timer? _hideTimer;
  Timer? _speedTimer;
  bool _showControls = true;
  Duration? _dragPosition;
  double? _hoverFraction;
  bool _switching = false;
  double _volumeBeforeMute = 1.0;
  String _aspectRatio = 'fit';
  bool _isFullScreen = false;
  bool _isAlwaysOnTop = false;
  late bool _showMetricsOverlay;
  bool _isTempBoostSpeed = false;
  double _rateBeforeBoost = 1.0;
  bool _didTriggerAutoNext = false;
  String _networkSpeed = '--';

  bool get _isMultiThreadProxied {
    final uri = Uri.tryParse(widget.request.url);
    if (uri == null) return false;
    if (uri.host != '127.0.0.1' && uri.host != 'localhost') return false;
    final seg = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
    return seg == 'quark' || seg == 'lazy';
  }

  @override
  void initState() {
    super.initState();
    _showMetricsOverlay = widget.showMetrics;
    widget.controller.addListener(_onPlayerChanged);
    if (!kIsWeb && (Platform.isMacOS || Platform.isWindows)) {
      _speedTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => unawaited(_updateNetworkSpeed()),
      );
      unawaited(_updateNetworkSpeed());
    }
  }

  Future<void> _updateNetworkSpeed() async {
    if (!mounted) return;
    final val = widget.controller.value;
    try {
      final bytesPerSecond =
          await _networkSpeedChannel.invokeMethod<double>('getNetworkSpeed');
      if (!mounted) return;
      if (bytesPerSecond != null &&
          bytesPerSecond.isFinite &&
          bytesPerSecond >= 0) {
        final label = val.isLoading && bytesPerSecond < 1024
            ? '缓冲中...'
            : _formatSpeed(bytesPerSecond);
        if (_networkSpeed != label) {
          setState(() => _networkSpeed = label);
        }
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    final fallbackLabel = val.isLoading ? '缓冲中...' : '--';
    if (_networkSpeed != fallbackLabel) {
      setState(() => _networkSpeed = fallbackLabel);
    }
  }

  static String _formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond < 0) return '0 B/s';
    if (bytesPerSecond < 1024) {
      return '${bytesPerSecond.toStringAsFixed(0)} B/s';
    }
    if (bytesPerSecond < 1024 * 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(2)} MB/s';
  }

  @override
  void didUpdateWidget(covariant NativeAvPlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onPlayerChanged);
      widget.controller.addListener(_onPlayerChanged);
      _didTriggerAutoNext = false;
    }
    if (oldWidget.showMetrics != widget.showMetrics) {
      _showMetricsOverlay = widget.showMetrics;
    }
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    final value = widget.controller.value;
    if ((!value.wantsToPlay || value.failure != null) && !_showControls) {
      setState(() => _showControls = true);
    }
    if (value.hasFirstFrame && value.wantsToPlay && _hideTimer == null) {
      _startHideTimer();
    }
    if (!_didTriggerAutoNext &&
        value.phase == NativePlaybackPhase.ended &&
        value.hasFirstFrame &&
        value.duration > const Duration(seconds: 3) &&
        value.position >= const Duration(seconds: 1) &&
        widget.request.hasNextEpisode &&
        widget.onSelectPlaylistIndex != null) {
      _didTriggerAutoNext = true;
      final nextIdx = widget.request.effectivePlaylistIndex + 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSelectPlaylistIndex!(nextIdx);
      });
    }
  }

  void _startHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      _hideTimer = null;
      if (mounted &&
          widget.controller.value.isPlaying &&
          !widget.controller.value.isLoading &&
          _dragPosition == null) {
        setState(() => _showControls = false);
      }
    });
  }

  void _showAndRestartControls() {
    if (!_showControls) setState(() => _showControls = true);
    _startHideTimer();
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _startHideTimer();
  }

  Future<void> _togglePlayPause() async {
    final controller = widget.controller;
    if (controller.value.wantsToPlay) {
      await controller.pause();
    } else {
      await controller.play();
    }
    if (mounted) _showAndRestartControls();
  }

  Future<void> _seekAbsolute(Duration position) =>
      widget.controller.seek(widget.request.streamPositionFor(position));

  Future<void> _seekRelative(Duration delta) async {
    final value = widget.controller.value;
    if (!value.isInitialized) return;
    var target = value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (value.duration > Duration.zero && target > value.duration) {
      target = value.duration;
    }
    await widget.controller.seek(target);
    if (mounted) _showAndRestartControls();
  }

  Future<void> _toggleMute() async {
    final current = widget.controller.value.volume;
    if (current > 0.001) {
      _volumeBeforeMute = current;
      await widget.controller.setVolume(0);
    } else {
      await widget.controller
          .setVolume(_volumeBeforeMute > 0.05 ? _volumeBeforeMute : 1.0);
    }
    if (mounted) _showAndRestartControls();
  }

  Future<void> _toggleFullScreen() async {
    if (kIsWeb || !(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
      return;
    }
    try {
      final current = await windowManager.isFullScreen();
      await windowManager.setFullScreen(!current);
      if (mounted) {
        setState(() => _isFullScreen = !current);
      }
    } catch (_) {}
  }

  Future<void> _toggleAlwaysOnTop() async {
    if (kIsWeb || !(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
      return;
    }
    try {
      final next = !_isAlwaysOnTop;
      await windowManager.setAlwaysOnTop(next);
      if (mounted) {
        setState(() => _isAlwaysOnTop = next);
      }
    } catch (_) {}
  }

  void _startTempSpeedBoost() {
    final value = widget.controller.value;
    if (!value.isInitialized || _isTempBoostSpeed) return;
    _rateBeforeBoost = value.rate;
    final boost = _rateBeforeBoost >= 2.0 ? 3.0 : 2.0;
    setState(() => _isTempBoostSpeed = true);
    unawaited(widget.controller.setRate(boost));
  }

  void _stopTempSpeedBoost() {
    if (!_isTempBoostSpeed) return;
    setState(() => _isTempBoostSpeed = false);
    unawaited(widget.controller.setRate(_rateBeforeBoost));
  }

  String _aspectLabel() {
    switch (_aspectRatio) {
      case 'fill':
        return '填充';
      case 'stretch':
        return '拉伸';
      case '16:9':
        return '16:9';
      case '4:3':
        return '4:3';
      case 'fit':
      default:
        return '适应';
    }
  }

  Future<void> _switchToMdk() async {
    if (_switching) return;
    setState(() => _switching = true);
    await widget.onFallbackRequested();
    if (mounted) setState(() => _switching = false);
  }

  void _showPlaylistDialog() {
    final items = widget.request.playlist;
    if (items == null ||
        items.isEmpty ||
        widget.onSelectPlaylistIndex == null) {
      return;
    }
    _hideTimer?.cancel();
    final activeIdx = widget.request.effectivePlaylistIndex;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xEB141418),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        final accent = Theme.of(context).colorScheme.primary;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    '选集 (${activeIdx + 1}/${items.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Divider(color: Colors.white12, height: 1),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (_, idx) {
                      final selected = idx == activeIdx;
                      return ListTile(
                        title: Text(
                          items[idx].title,
                          style: TextStyle(
                            color: selected ? accent : Colors.white,
                            fontWeight:
                                selected ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        trailing: selected
                            ? Icon(Icons.check_circle, color: accent, size: 20)
                            : null,
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          if (!selected) {
                            widget.onSelectPlaylistIndex!(idx);
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onPlayerChanged);
    _hideTimer?.cancel();
    _speedTimer?.cancel();
    // 不销毁共享 controller/session：协调器必须先释放 host，再挂载 MDK。
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight &&
            _isTempBoostSpeed) {
          _stopTempSpeedBoost();
          return KeyEventResult.handled;
        }
        if (event is KeyRepeatEvent &&
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _startTempSpeedBoost();
          return KeyEventResult.handled;
        }
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        switch (event.logicalKey) {
          case LogicalKeyboardKey.space:
            unawaited(_togglePlayPause());
            return KeyEventResult.handled;
          case LogicalKeyboardKey.arrowLeft:
            unawaited(_seekRelative(const Duration(seconds: -10)));
            return KeyEventResult.handled;
          case LogicalKeyboardKey.arrowRight:
            unawaited(_seekRelative(const Duration(seconds: 10)));
            return KeyEventResult.handled;
          case LogicalKeyboardKey.bracketLeft:
          case LogicalKeyboardKey.pageUp:
            if (widget.request.hasPreviousEpisode &&
                widget.onSelectPlaylistIndex != null) {
              widget.onSelectPlaylistIndex!(
                  widget.request.effectivePlaylistIndex - 1);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          case LogicalKeyboardKey.bracketRight:
          case LogicalKeyboardKey.pageDown:
            if (widget.request.hasNextEpisode &&
                widget.onSelectPlaylistIndex != null) {
              widget.onSelectPlaylistIndex!(
                  widget.request.effectivePlaylistIndex + 1);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          case LogicalKeyboardKey.arrowUp:
            final nextUp =
                (widget.controller.value.volume + 0.05).clamp(0.0, 1.0);
            unawaited(widget.controller.setVolume(nextUp));
            _showAndRestartControls();
            return KeyEventResult.handled;
          case LogicalKeyboardKey.arrowDown:
            final nextDown =
                (widget.controller.value.volume - 0.05).clamp(0.0, 1.0);
            unawaited(widget.controller.setVolume(nextDown));
            _showAndRestartControls();
            return KeyEventResult.handled;
          case LogicalKeyboardKey.keyM:
            unawaited(_toggleMute());
            return KeyEventResult.handled;
          case LogicalKeyboardKey.keyI:
            setState(() => _showMetricsOverlay = !_showMetricsOverlay);
            return KeyEventResult.handled;
          case LogicalKeyboardKey.keyF:
            if (isDesktop) {
              unawaited(_toggleFullScreen());
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          case LogicalKeyboardKey.escape:
            if (_isFullScreen) {
              unawaited(_toggleFullScreen());
            } else {
              unawaited(widget.onExit());
            }
            return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onHover: (_) => _showAndRestartControls(),
          child: ValueListenableBuilder<NativeAvPlayerValue>(
            valueListenable: widget.controller.state,
            builder: (context, value, _) => Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleControls,
                    onDoubleTap:
                        isDesktop ? () => unawaited(_togglePlayPause()) : null,
                    onLongPressStart: (_) => _startTempSpeedBoost(),
                    onLongPressEnd: (_) => _stopTempSpeedBoost(),
                    child: value.textureId != null
                        ? (_aspectRatio == 'fill'
                            ? SizedBox.expand(
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  child: SizedBox(
                                    width: value.aspectRatio * 1000,
                                    height: 1000,
                                    child: Texture(textureId: value.textureId!),
                                  ),
                                ),
                              )
                            : _aspectRatio == 'stretch'
                                ? SizedBox.expand(
                                    child: Texture(textureId: value.textureId!),
                                  )
                                : Center(
                                    child: AspectRatio(
                                      key:
                                          const ValueKey('native-video-aspect'),
                                      aspectRatio: _aspectRatio == '16:9'
                                          ? (16.0 / 9.0)
                                          : _aspectRatio == '4:3'
                                              ? (4.0 / 3.0)
                                              : value.aspectRatio,
                                      child:
                                          Texture(textureId: value.textureId!),
                                    ),
                                  ))
                        : const SizedBox.expand(),
                  ),
                ),
                if (_isTempBoostSpeed)
                  Positioned(
                    top: 56,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.fast_forward_rounded,
                                color: Colors.amberAccent,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${_rateBeforeBoost >= 2.0 ? "3.0" : "2.0"}x 倍速播放中',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_showControls || value.failure != null)
                  _buildControls(value),
                if (value.isLoading)
                  const IgnorePointer(
                    child: Center(
                        child: CircularProgressIndicator(
                            key: ValueKey('native-loading'),
                            color: Colors.white)),
                  ),
                if (value.failure != null)
                  Center(
                      child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: Text(value.failure!.message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent)),
                  )),
                if (_showMetricsOverlay)
                  Positioned(
                      top: 65,
                      right: 12,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text(
                              '分辨率: ${value.width.round()}x${value.height.round()}\n'
                              '网络速率: $_networkSpeed${_isMultiThreadProxied ? ' (多线程加速)' : ''}\n'
                              '${value.audioDiagnostics != null ? '音轨诊断: ${value.audioDiagnostics}\n' : ''}'
                              '${widget.controller.metrics.report(budget: PerformanceBudget.forResolution(
                                    width: value.width > 0
                                        ? value.width.round()
                                        : widget.request.profile.width,
                                    height: value.height > 0
                                        ? value.height.round()
                                        : widget.request.profile.height,
                                  )).summary()}',
                              style: const TextStyle(
                                  color: Colors.greenAccent,
                                  fontSize: 11,
                                  fontFamily: 'monospace')),
                        ),
                      )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControls(NativeAvPlayerValue value) {
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    final absolutePosition = widget.request.absolutePositionFor(value.position);
    final absoluteDuration = widget.request.absoluteDurationFor(value.duration);
    final minimum = widget.request.streamStartOffset.inMilliseconds.toDouble();
    final maximum = absoluteDuration.inMilliseconds > minimum
        ? absoluteDuration.inMilliseconds.toDouble()
        : minimum + 1;
    final sliderPosition = (_dragPosition ?? absolutePosition)
        .inMilliseconds
        .toDouble()
        .clamp(minimum, maximum);

    Widget topBar = SafeArea(
        child: Padding(
      padding: EdgeInsets.fromLTRB(widget.isSubWindow ? 76 : 8, 8, 8, 0),
      child: Row(children: [
        IconButton(
            key: const ValueKey('native-exit'),
            tooltip: '退出播放 (Esc)',
            onPressed: widget.onExit,
            icon: const Icon(Icons.arrow_back, color: Colors.white)),
        Tooltip(
            message: widget.routeReason ?? '原生硬件播放模式',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('原生硬解',
                  style: TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
            )),
        if (_isMultiThreadProxied) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: '已通过本地多线程分片代理引擎加速播放',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.cyanAccent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text('多线程',
                  style: TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
            ),
          ),
        ],
        const SizedBox(width: 12),
        Expanded(
            child: Text(widget.request.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16))),
        if (isDesktop) ...[
          Tooltip(
            message: _isMultiThreadProxied
                ? '多线程分片代理实时网速'
                : '实时下载网速',
            child: Container(
              key: const ValueKey('native-network-speed'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.speed, color: Colors.greenAccent, size: 14),
                  const SizedBox(width: 4),
                  Text(
                    _networkSpeed,
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
        IconButton(
          tooltip: '性能与媒体指标 (I)',
          onPressed: () =>
              setState(() => _showMetricsOverlay = !_showMetricsOverlay),
          icon: Icon(
            Icons.analytics_outlined,
            color: _showMetricsOverlay ? Colors.greenAccent : Colors.white70,
            size: 20,
          ),
        ),
        if (isDesktop)
          IconButton(
            tooltip: _isAlwaysOnTop ? '取消窗口置顶' : '窗口置顶',
            onPressed: () => unawaited(_toggleAlwaysOnTop()),
            icon: Icon(
              _isAlwaysOnTop
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              color: _isAlwaysOnTop ? Colors.amberAccent : Colors.white70,
              size: 19,
            ),
          ),
        Tooltip(
            message: '使用外挂字幕、弹幕或更多格式时可切换至兼容引擎，当前进度会保留。',
            child: TextButton.icon(
                key: const ValueKey('native-switch-mdk'),
                onPressed: _switching ? null : _switchToMdk,
                icon:
                    const Icon(Icons.swap_horiz, color: Colors.white, size: 20),
                label: const Text('切换兼容模式',
                    style: TextStyle(color: Colors.white)))),
      ]),
    ));
    if (widget.isSubWindow && isDesktop) {
      topBar = DragToMoveArea(child: topBar);
    }

    return Container(
      decoration: BoxDecoration(
          gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: 0.7),
          Colors.transparent,
          Colors.transparent,
          Colors.black.withValues(alpha: 0.8)
        ],
        stops: const [0, 0.2, 0.7, 1],
      )),
      child: Column(
        children: [
          topBar,
          const Spacer(),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
                tooltip: '后退 10 秒',
                iconSize: 32,
                color: Colors.white,
                onPressed: value.isInitialized
                    ? () => unawaited(_seekRelative(const Duration(seconds: -10)))
                    : null,
                icon: const Icon(Icons.replay_10)),
            const SizedBox(width: 36),
            IconButton(
                key: const ValueKey('native-play-pause'),
                tooltip: value.wantsToPlay ? '暂停 (Space)' : '播放 (Space)',
                iconSize: 54,
                color: Colors.white,
                disabledColor: Colors.white38,
                onPressed: value.isInitialized && value.failure == null
                    ? _togglePlayPause
                    : null,
                icon: Icon(value.wantsToPlay
                    ? Icons.pause_circle_filled
                    : Icons.play_circle_filled)),
            const SizedBox(width: 36),
            IconButton(
                tooltip: '前进 10 秒',
                iconSize: 32,
                color: Colors.white,
                onPressed: value.isInitialized
                    ? () => unawaited(_seekRelative(const Duration(seconds: 10)))
                    : null,
                icon: const Icon(Icons.forward_10)),
          ]),
          const Spacer(),
          SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Column(children: [
                  Row(children: [
                    Text(
                        PlayerUtils.formatDuration(
                            _dragPosition ?? absolutePosition),
                        key: const ValueKey('native-position'),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12)),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final hoverPos = _hoverFraction != null &&
                                  absoluteDuration > Duration.zero
                              ? Duration(
                                  milliseconds: (minimum +
                                          (maximum - minimum) * _hoverFraction!)
                                      .round(),
                                )
                              : null;
                          return MouseRegion(
                            onHover: isDesktop
                                ? (event) {
                                    final w = constraints.maxWidth;
                                    if (w > 0) {
                                      setState(() => _hoverFraction =
                                          (event.localPosition.dx / w)
                                              .clamp(0.0, 1.0));
                                    }
                                  }
                                : null,
                            onExit: isDesktop
                                ? (_) => setState(() => _hoverFraction = null)
                                : null,
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                if (hoverPos != null && _hoverFraction != null)
                                  Positioned(
                                    bottom: 34,
                                    left: ((constraints.maxWidth *
                                                _hoverFraction!) -
                                            28)
                                        .clamp(
                                            0.0,
                                            (constraints.maxWidth - 56)
                                                .clamp(0.0, double.infinity)),
                                    child: IgnorePointer(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black87,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          PlayerUtils.formatDuration(hoverPos),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                Slider(
                                  key: const ValueKey('native-seek'),
                                  min: minimum,
                                  max: maximum,
                                  value: sliderPosition,
                                  onChanged: value.isInitialized &&
                                          value.duration > Duration.zero
                                      ? (v) {
                                          _hideTimer?.cancel();
                                          setState(() => _dragPosition =
                                              Duration(
                                                  milliseconds: v.round()));
                                        }
                                      : null,
                                  onChangeEnd: (v) async {
                                    await _seekAbsolute(
                                        Duration(milliseconds: v.round()));
                                    if (mounted) {
                                      setState(() => _dragPosition = null);
                                      _startHideTimer();
                                    }
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    Text(
                        absoluteDuration > Duration.zero
                            ? PlayerUtils.formatDuration(absoluteDuration)
                            : '--:--',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12)),
                  ]),
                  Row(children: [
                    if (widget.request.hasPlaylist &&
                        widget.onSelectPlaylistIndex != null)
                      IconButton(
                        tooltip: '上一集 ([)',
                        onPressed: widget.request.hasPreviousEpisode
                            ? () => widget.onSelectPlaylistIndex!(
                                widget.request.effectivePlaylistIndex - 1)
                            : null,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          color: widget.request.hasPreviousEpisode
                              ? Colors.white
                              : Colors.white38,
                          size: 22,
                        ),
                      ),
                    IconButton(
                      key: const ValueKey('native-bottom-play-pause'),
                      tooltip: value.wantsToPlay ? '暂停 (Space)' : '播放 (Space)',
                      onPressed: value.isInitialized && value.failure == null
                          ? _togglePlayPause
                          : null,
                      icon: Icon(
                        value.wantsToPlay
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    if (widget.request.hasPlaylist &&
                        widget.onSelectPlaylistIndex != null)
                      IconButton(
                        tooltip: '下一集 (])',
                        onPressed: widget.request.hasNextEpisode
                            ? () => widget.onSelectPlaylistIndex!(
                                widget.request.effectivePlaylistIndex + 1)
                            : null,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: widget.request.hasNextEpisode
                              ? Colors.white
                              : Colors.white38,
                          size: 22,
                        ),
                      ),
                    IconButton(
                      tooltip: value.volume <= 0.001 ? '取消静音 (M)' : '静音 (M)',
                      onPressed: value.isInitialized
                          ? () => unawaited(_toggleMute())
                          : null,
                      icon: Icon(
                        value.volume <= 0.001
                            ? Icons.volume_off
                            : Icons.volume_up,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ),
                    SizedBox(
                        width: 100,
                        child: Slider(
                          key: const ValueKey('native-volume'),
                          value: value.volume.clamp(0, 1),
                          onChanged: value.isInitialized
                              ? (volume) {
                                  if (volume > 0) _volumeBeforeMute = volume;
                                  widget.controller.setVolume(volume);
                                }
                              : null,
                        )),
                    const Spacer(),
                    if (widget.request.hasPlaylist &&
                        widget.onSelectPlaylistIndex != null)
                      TextButton(
                        onPressed: _showPlaylistDialog,
                        child: Text(
                          '选集 (${widget.request.effectivePlaylistIndex + 1}/${widget.request.playlist!.length})',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    if (value.audioTracks.length > 1)
                      PopupMenuButton<int>(
                        tooltip: '音轨选择',
                        enabled: value.isInitialized,
                        onSelected: (idx) =>
                            unawaited(widget.controller.selectAudioTrack(idx)),
                        itemBuilder: (_) => [
                          for (var i = 0; i < value.audioTracks.length; i++)
                            PopupMenuItem<int>(
                              value: i,
                              child: Row(
                                children: [
                                  if (i == value.selectedAudioTrackIndex)
                                    const Icon(Icons.check, size: 16)
                                  else
                                    const SizedBox(width: 16),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      value.audioTracks[i]['title']
                                                  ?.isNotEmpty ==
                                              true
                                          ? value.audioTracks[i]['title']!
                                          : '音轨 ${i + 1}',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        child: const Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child:
                              Text('音轨', style: TextStyle(color: Colors.white)),
                        ),
                      ),
                    Tooltip(
                      message: '开启字幕或弹幕将自动切换至兼容播放引擎并保留当前进度',
                      child: TextButton(
                        onPressed: _switching ? null : _switchToMdk,
                        child: const Text(
                          '字幕/弹幕',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '画面比例',
                      enabled: value.isInitialized,
                      onSelected: (ratio) =>
                          setState(() => _aspectRatio = ratio),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'fit', child: Text('适应 (Fit)')),
                        PopupMenuItem(
                            value: 'fill', child: Text('填充裁剪 (Fill)')),
                        PopupMenuItem(
                            value: 'stretch', child: Text('拉伸满屏 (Stretch)')),
                        PopupMenuItem(value: '16:9', child: Text('强制 16:9')),
                        PopupMenuItem(value: '4:3', child: Text('强制 4:3')),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        child: Text(_aspectLabel(),
                            style: const TextStyle(color: Colors.white)),
                      ),
                    ),
                    PopupMenuButton<double>(
                      key: const ValueKey('native-rate'),
                      tooltip: '播放速度',
                      enabled: value.isInitialized,
                      onSelected: (rate) {
                        _rateBeforeBoost = rate;
                        _isTempBoostSpeed = false;
                        widget.controller.setRate(rate);
                      },
                      itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0]
                          .map((rate) => PopupMenuItem(
                              value: rate, child: Text('${rate}x')))
                          .toList(),
                      child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text('${value.rate}x',
                              style: const TextStyle(color: Colors.white))),
                    ),
                    if (isDesktop)
                      IconButton(
                        tooltip: _isFullScreen ? '退出全屏 (F)' : '全屏 (F)',
                        onPressed: () => unawaited(_toggleFullScreen()),
                        icon: Icon(
                          _isFullScreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                  ]),
                ]),
              )),
        ],
      ),
    );
  }
}
