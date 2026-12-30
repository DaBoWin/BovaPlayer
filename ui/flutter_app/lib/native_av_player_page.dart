import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'core/theme/design_system.dart';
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

  static const Color _hudSurface = Color(0xFF16161A);
  static const Color _hudRoseFill = DesignSystem.brandPrimary;
  static const Color _hudRoseAccent = Color(0xFFFF4766);
  static const Color _hudEmerald = Color(0xFF34D399);
  static const Color _hudEmeraldSoft = Color(0xFF6EE7B7);
  static const Color _hudCyan = Color(0xFF38BDF8);
  static const Color _hudCyanSoft = Color(0xFF7DD3FC);
  static const Color _hudError = Color(0xFFF87171);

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

  static String _formattedClockNow() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildBottomSheetContainer(
    BuildContext sheetContext, {
    required String title,
    String? badge,
    required Widget content,
  }) {
    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(20),
            ),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                decoration: BoxDecoration(
                  color: _hudSurface.withValues(alpha: 0.92),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(
                          DesignSystem.radiusFull,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 12, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                if (badge != null) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.white.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(
                                        DesignSystem.radiusFull,
                                      ),
                                      border: Border.all(
                                        color: Colors.white
                                            .withValues(alpha: 0.12),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      badge,
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.78),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: MaterialLocalizations.of(sheetContext)
                                .closeButtonTooltip,
                            onPressed: () => Navigator.pop(sheetContext),
                            style: IconButton.styleFrom(
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.08),
                              hoverColor: Colors.white.withValues(alpha: 0.16),
                              focusColor: Colors.white.withValues(alpha: 0.20),
                              minimumSize: const Size(32, 32),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              color: Colors.white.withValues(alpha: 0.78),
                              size: 17,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.8,
                      color: Colors.white.withValues(alpha: 0.10),
                    ),
                    Flexible(child: content),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheetOptionTile<T>({
    required String title,
    required T value,
    required T groupValue,
    required VoidCallback onTap,
    String? leadingIndex,
    bool tabularText = false,
  }) {
    final isSelected = value == groupValue;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          hoverColor: Colors.white.withValues(alpha: 0.06),
          focusColor: Colors.white.withValues(alpha: 0.10),
          child: AnimatedContainer(
            duration: DesignSystem.motion(context),
            curve: DesignSystem.easeOutQuart,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected
                  ? _hudRoseFill.withValues(alpha: 0.15)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected
                    ? _hudRoseAccent.withValues(alpha: 0.38)
                    : Colors.transparent,
                width: 0.8,
              ),
            ),
            child: Row(
              children: [
                if (leadingIndex != null) ...[
                  Container(
                    constraints: const BoxConstraints(minWidth: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? _hudRoseFill.withValues(alpha: 0.26)
                          : Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      leadingIndex,
                      style: TextStyle(
                        color: isSelected
                            ? _hudRoseAccent
                            : Colors.white.withValues(alpha: 0.62),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSelected
                          ? _hudRoseAccent
                          : Colors.white.withValues(alpha: 0.90),
                      fontSize: 14.5,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      fontFeatures: tabularText
                          ? const [FontFeature.tabularFigures()]
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (isSelected)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: _hudRoseAccent,
                    size: 20,
                  )
                else
                  Icon(
                    Icons.circle_outlined,
                    color: Colors.white.withValues(alpha: 0.18),
                    size: 18,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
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
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetCtx) {
        return _buildBottomSheetContainer(
          sheetCtx,
          title: '选集',
          badge: '${activeIdx + 1}/${items.length}',
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.58,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: items.length,
              itemBuilder: (_, idx) {
                return _buildSheetOptionTile<int>(
                  title: items[idx].title,
                  value: idx,
                  groupValue: activeIdx,
                  leadingIndex: '${idx + 1}',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    if (idx != activeIdx) {
                      widget.onSelectPlaylistIndex!(idx);
                    }
                  },
                );
              },
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  void _showAudioTrackDialog(NativeAvPlayerValue value) {
    if (value.audioTracks.length <= 1 || !value.isInitialized) return;
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetCtx) {
        return _buildBottomSheetContainer(
          sheetCtx,
          title: '音轨选择',
          badge: '${value.audioTracks.length}',
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.52,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: value.audioTracks.length,
              itemBuilder: (_, idx) {
                final title = value.audioTracks[idx]['title']?.isNotEmpty == true
                    ? value.audioTracks[idx]['title']!
                    : '音轨 ${idx + 1}';
                return _buildSheetOptionTile<int>(
                  title: title,
                  value: idx,
                  groupValue: value.selectedAudioTrackIndex,
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    if (idx != value.selectedAudioTrackIndex) {
                      unawaited(widget.controller.selectAudioTrack(idx));
                    }
                  },
                );
              },
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  void _showAspectRatioDialog() {
    _hideTimer?.cancel();
    const options = [
      ('fit', '适应 (Fit)'),
      ('fill', '填充裁剪 (Fill)'),
      ('stretch', '拉伸满屏 (Stretch)'),
      ('16:9', '强制 16:9'),
      ('4:3', '强制 4:3'),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetCtx) {
        return _buildBottomSheetContainer(
          sheetCtx,
          title: '画面比例',
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.65,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                for (final option in options)
                  _buildSheetOptionTile<String>(
                    title: option.$2,
                    value: option.$1,
                    groupValue: _aspectRatio,
                    onTap: () {
                      setState(() => _aspectRatio = option.$1);
                      Navigator.pop(sheetCtx);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  void _showSpeedDialog(double currentRate) {
    _hideTimer?.cancel();
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetCtx) {
        return _buildBottomSheetContainer(
          sheetCtx,
          title: '播放速度',
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.65,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                for (final rate in speeds)
                  _buildSheetOptionTile<double>(
                    title: rate == 1.0 ? '1.0x (正常)' : '${rate}x',
                    value: rate,
                    groupValue: currentRate,
                    tabularText: true,
                    onTap: () {
                      _rateBeforeBoost = rate;
                      _isTempBoostSpeed = false;
                      widget.controller.setRate(rate);
                      Navigator.pop(sheetCtx);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  Widget _buildHudIconButton({
    Key? key,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    Color? color,
    double iconSize = 20,
    bool active = false,
    Color? activeColor,
  }) {
    final resolvedActive = activeColor ?? _hudRoseAccent;
    final resolvedColor =
        active ? resolvedActive : (color ?? Colors.white.withValues(alpha: 0.88));
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: active
            ? resolvedActive.withValues(alpha: 0.16)
            : Colors.transparent,
        hoverColor: Colors.white.withValues(alpha: 0.14),
        focusColor: Colors.white.withValues(alpha: 0.20),
        highlightColor: Colors.white.withValues(alpha: 0.16),
        disabledForegroundColor: Colors.white30,
        minimumSize: const Size(36, 36),
        padding: const EdgeInsets.all(6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: active
              ? BorderSide(
                  color: resolvedActive.withValues(alpha: 0.36),
                  width: 0.8,
                )
              : BorderSide.none,
        ),
      ),
      icon: Icon(icon, color: onPressed != null ? resolvedColor : Colors.white30, size: iconSize),
    );
  }

  Widget _buildHudChipButton({
    Key? key,
    required String label,
    IconData? icon,
    VoidCallback? onPressed,
    bool active = false,
    bool tabular = false,
  }) {
    final textColor = active ? _hudRoseAccent : Colors.white.withValues(alpha: 0.92);
    return Material(
      key: key,
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
        hoverColor: Colors.white.withValues(alpha: 0.13),
        focusColor: Colors.white.withValues(alpha: 0.18),
        child: AnimatedContainer(
          duration: DesignSystem.motion(context),
          curve: DesignSystem.easeOutQuart,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? _hudRoseFill.withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
            border: active
                ? Border.all(
                    color: _hudRoseAccent.withValues(alpha: 0.42),
                    width: 0.8,
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: onPressed != null ? textColor : Colors.white38,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  color: onPressed != null ? textColor : Colors.white38,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures:
                      tabular ? const [FontFeature.tabularFigures()] : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCenterCircleButton({
    Key? key,
    required IconData icon,
    required VoidCallback? onPressed,
    String? tooltip,
    double size = 48,
    double iconSize = 26,
    bool primary = false,
  }) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip ?? '',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: _hudSurface.withValues(alpha: primary ? 0.76 : 0.56),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: primary ? 0.18 : 0.12),
            width: 0.8,
          ),
          boxShadow: primary
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.36),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: IconButton(
          key: key,
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            shape: const CircleBorder(),
            hoverColor: Colors.white.withValues(alpha: 0.14),
            focusColor: Colors.white.withValues(alpha: 0.22),
            highlightColor: Colors.white.withValues(alpha: 0.18),
            disabledForegroundColor: Colors.white30,
          ),
          icon: Icon(
            icon,
            color: enabled ? Colors.white : Colors.white30,
            size: iconSize,
          ),
        ),
      ),
    );
  }

  Widget _buildDiagnosticInfoRow(
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 68,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.56),
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: valueColor ?? Colors.white.withValues(alpha: 0.94),
                fontSize: 11.5,
                fontFamily: 'monospace',
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricsOverlay(NativeAvPlayerValue value) {
    final metricsSummary = widget.controller.metrics
        .report(
          budget: PerformanceBudget.forResolution(
            width: value.width > 0
                ? value.width.round()
                : widget.request.profile.width,
            height: value.height > 0
                ? value.height.round()
                : widget.request.profile.height,
          ),
        )
        .summary();

    final viewport = MediaQuery.sizeOf(context);
    final maxWidth = (viewport.width - 32).clamp(220.0, 360.0);
    final maxHeight = (viewport.height - 96).clamp(140.0, 420.0);

    return Positioned(
      top: 64,
      left: 16,
      child: SafeArea(
        child: IgnorePointer(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                constraints: BoxConstraints(
                  minWidth: maxWidth < 260 ? maxWidth : 260,
                  maxWidth: maxWidth,
                  maxHeight: maxHeight,
                ),
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
                decoration: BoxDecoration(
                  color: _hudSurface.withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: _hudEmerald,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          const Text(
                            '播放诊断',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _hudEmerald.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(
                                DesignSystem.radiusFull,
                              ),
                              border: Border.all(
                                color: _hudEmerald.withValues(alpha: 0.28),
                                width: 0.8,
                              ),
                            ),
                            child: const Text(
                              '原生硬解',
                              style: TextStyle(
                                color: _hudEmeraldSoft,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Divider(
                        height: 14,
                        thickness: 0.8,
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                      _buildDiagnosticInfoRow(
                        '分辨率',
                        '${value.width.round()}×${value.height.round()}',
                      ),
                      _buildDiagnosticInfoRow(
                        '网络速率',
                        '$_networkSpeed${_isMultiThreadProxied ? ' · 多线程加速' : ''}',
                        valueColor: _hudEmeraldSoft,
                      ),
                      if (value.audioDiagnostics != null)
                        _buildDiagnosticInfoRow(
                          '音轨诊断',
                          value.audioDiagnostics!,
                        ),
                      Divider(
                        height: 12,
                        thickness: 0.8,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                      Text(
                        metricsSummary,
                        style: const TextStyle(
                          color: _hudEmeraldSoft,
                          fontSize: 11,
                          fontFamily: 'monospace',
                          fontFeatures: [FontFeature.tabularFigures()],
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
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
                    top: 60,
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
                            color: _hudSurface.withValues(alpha: 0.86),
                            borderRadius: BorderRadius.circular(
                              DesignSystem.radiusFull,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                              width: 0.8,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.32),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.fast_forward_rounded,
                                color: DesignSystem.accent400,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${_rateBeforeBoost >= 2.0 ? "3.0" : "2.0"}x 倍速播放中',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: !(_showControls || value.failure != null),
                    child: AnimatedOpacity(
                      opacity: (_showControls || value.failure != null)
                          ? 1.0
                          : 0.0,
                      duration: DesignSystem.motion(
                        context,
                        DesignSystem.durationNormal,
                      ),
                      curve: DesignSystem.easeOutQuart,
                      child: _buildControls(value),
                    ),
                  ),
                ),
                if (value.isLoading)
                  IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 52,
                        height: 52,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _hudSurface.withValues(alpha: 0.72),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                            width: 0.8,
                          ),
                        ),
                        child: const CircularProgressIndicator(
                          key: ValueKey('native-loading'),
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      ),
                    ),
                  ),
                if (value.failure != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 18,
                          ),
                          decoration: BoxDecoration(
                            color: _hudSurface.withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _hudError.withValues(alpha: 0.30),
                              width: 0.8,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: _hudError.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.error_outline_rounded,
                                  color: _hudError,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                value.failure!.message,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: _hudError,
                                  fontSize: 13.5,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_showMetricsOverlay) _buildMetricsOverlay(value),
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
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final showTopSpeed = isDesktop && viewportWidth >= 560;
    final showTopClock = viewportWidth >= 660;
    final showVolumeSlider = viewportWidth >= 520;
    final compactCenter = viewportWidth < 480;
    final showPlaylistNav = widget.request.hasPlaylist &&
        widget.onSelectPlaylistIndex != null;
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
    final isScrubbingOrHovering =
        _hoverFraction != null || _dragPosition != null;

    final isMacOS = !kIsWeb && Platform.isMacOS;
    Widget topBar = SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.isSubWindow ? 78.0 : 12.0,
          isMacOS ? 6.0 : 8.0,
          12.0,
          0.0,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 42.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildHudIconButton(
                key: const ValueKey('native-exit'),
                tooltip: '退出播放 (Esc)',
                icon: CupertinoIcons.chevron_back,
                iconSize: 20,
                onPressed: widget.onExit,
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: widget.routeReason ?? '原生硬件播放模式',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _hudSurface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(
                      DesignSystem.radiusFull,
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: _hudEmerald,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        '原生硬解',
                        style: TextStyle(
                          color: _hudEmeraldSoft,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.15,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_isMultiThreadProxied) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: '已通过本地多线程分片代理引擎加速播放',
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(
                        _hudCyan.withValues(alpha: 0.14),
                        _hudSurface.withValues(alpha: 0.78),
                      ),
                      borderRadius: BorderRadius.circular(
                        DesignSystem.radiusFull,
                      ),
                      border: Border.all(
                        color: _hudCyan.withValues(alpha: 0.28),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          color: _hudCyan,
                          size: 12,
                        ),
                        SizedBox(width: 3),
                        Text(
                          '多线程',
                          style: TextStyle(
                            color: _hudCyanSoft,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.request.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    shadows: [
                      Shadow(
                        color: Colors.black54,
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (showTopSpeed) ...[
                Tooltip(
                  message: _isMultiThreadProxied
                      ? '多线程分片代理实时网速'
                      : '实时下载网速',
                  child: Container(
                    key: const ValueKey('native-network-speed'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _hudSurface.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(
                        DesignSystem.radiusFull,
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.speed_rounded,
                          color: _hudEmerald,
                          size: 13,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _networkSpeed,
                          style: const TextStyle(
                            color: _hudEmeraldSoft,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (showTopClock) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _hudSurface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(
                      DesignSystem.radiusFull,
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    _formattedClockNow(),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              _buildHudIconButton(
                tooltip: '性能与媒体指标 (I)',
                icon: Icons.info_outline_rounded,
                iconSize: 19,
                active: _showMetricsOverlay,
                activeColor: _hudEmerald,
                onPressed: () => setState(
                  () => _showMetricsOverlay = !_showMetricsOverlay,
                ),
              ),
              if (isDesktop)
                _buildHudIconButton(
                  tooltip: _isAlwaysOnTop ? '取消窗口置顶' : '窗口置顶',
                  icon: _isAlwaysOnTop
                      ? Icons.push_pin_rounded
                      : Icons.push_pin_outlined,
                  iconSize: 18,
                  active: _isAlwaysOnTop,
                  activeColor: DesignSystem.accent400,
                  onPressed: () => unawaited(_toggleAlwaysOnTop()),
                ),
              const SizedBox(width: 6),
              Tooltip(
                message: '使用外挂字幕、弹幕或更多格式时可切换至兼容引擎，当前进度会保留。',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const ValueKey('native-switch-mdk'),
                    onTap: _switching ? null : _switchToMdk,
                    borderRadius: BorderRadius.circular(
                      DesignSystem.radiusFull,
                    ),
                    hoverColor: Colors.white.withValues(alpha: 0.14),
                    focusColor: Colors.white.withValues(alpha: 0.20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _hudSurface.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(
                          DesignSystem.radiusFull,
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.swap_horiz_rounded,
                            color: _switching ? Colors.white38 : Colors.white,
                            size: 15,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            viewportWidth < 520 ? '兼容模式' : '切换兼容模式',
                            style: TextStyle(
                              color:
                                  _switching ? Colors.white38 : Colors.white,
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
            ],
          ),
        ),
      ),
    );
    if (widget.isSubWindow && isDesktop) {
      topBar = DragToMoveArea(child: topBar);
    }

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.78),
            Colors.black.withValues(alpha: 0.28),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.32),
            Colors.black.withValues(alpha: 0.86),
          ],
          stops: const [0.0, 0.14, 0.28, 0.68, 0.84, 1.0],
        ),
      ),
      child: Column(
        children: [
          topBar,
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showPlaylistNav) ...[
                _buildCenterCircleButton(
                  tooltip: '上一集 ([)',
                  icon: Icons.skip_previous_rounded,
                  size: 44,
                  iconSize: 24,
                  onPressed: widget.request.hasPreviousEpisode
                      ? () => widget.onSelectPlaylistIndex!(
                            widget.request.effectivePlaylistIndex - 1,
                          )
                      : null,
                ),
                SizedBox(width: compactCenter ? 14 : 24),
              ],
              _buildCenterCircleButton(
                tooltip: '后退 10 秒',
                icon: Icons.replay_10_rounded,
                size: 48,
                iconSize: 26,
                onPressed: value.isInitialized
                    ? () => unawaited(_seekRelative(const Duration(seconds: -10)))
                    : null,
              ),
              SizedBox(width: compactCenter ? 18 : 32),
              _buildCenterCircleButton(
                key: const ValueKey('native-play-pause'),
                tooltip: value.wantsToPlay ? '暂停 (Space)' : '播放 (Space)',
                icon: value.wantsToPlay
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: 64,
                iconSize: 38,
                primary: true,
                onPressed: value.isInitialized && value.failure == null
                    ? _togglePlayPause
                    : null,
              ),
              SizedBox(width: compactCenter ? 18 : 32),
              _buildCenterCircleButton(
                tooltip: '前进 10 秒',
                icon: Icons.forward_10_rounded,
                size: 48,
                iconSize: 26,
                onPressed: value.isInitialized
                    ? () => unawaited(_seekRelative(const Duration(seconds: 10)))
                    : null,
              ),
              if (showPlaylistNav) ...[
                SizedBox(width: compactCenter ? 14 : 24),
                _buildCenterCircleButton(
                  tooltip: '下一集 (])',
                  icon: Icons.skip_next_rounded,
                  size: 44,
                  iconSize: 24,
                  onPressed: widget.request.hasNextEpisode
                      ? () => widget.onSelectPlaylistIndex!(
                            widget.request.effectivePlaylistIndex + 1,
                          )
                      : null,
                ),
              ],
            ],
          ),
          const Spacer(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        PlayerUtils.formatDuration(
                          _dragPosition ?? absolutePosition,
                        ),
                        key: const ValueKey('native-position'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final hoverPos = _hoverFraction != null &&
                                    absoluteDuration > Duration.zero
                                ? Duration(
                                    milliseconds: (minimum +
                                            (maximum - minimum) *
                                                _hoverFraction!)
                                        .round(),
                                  )
                                : null;
                            return MouseRegion(
                              onHover: isDesktop
                                  ? (event) {
                                      final w = constraints.maxWidth;
                                      if (w > 0) {
                                        setState(
                                          () => _hoverFraction =
                                              (event.localPosition.dx / w)
                                                  .clamp(0.0, 1.0),
                                        );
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
                                  if (hoverPos != null &&
                                      _hoverFraction != null)
                                    Positioned(
                                      bottom: 34,
                                      left: ((constraints.maxWidth *
                                                  _hoverFraction!) -
                                              30)
                                          .clamp(
                                        0.0,
                                        (constraints.maxWidth - 60)
                                            .clamp(0.0, double.infinity),
                                      ),
                                      child: IgnorePointer(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _hudSurface.withValues(
                                              alpha: 0.92,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.14,
                                              ),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Text(
                                            PlayerUtils.formatDuration(
                                              hoverPos,
                                            ),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  SliderTheme(
                                    data: SliderThemeData(
                                      trackHeight:
                                          isScrubbingOrHovering ? 5.5 : 4.0,
                                      activeTrackColor: _hudRoseFill,
                                      inactiveTrackColor:
                                          Colors.white.withValues(alpha: 0.22),
                                      thumbColor: Colors.white,
                                      thumbShape: RoundSliderThumbShape(
                                        enabledThumbRadius:
                                            isScrubbingOrHovering ? 7.0 : 5.5,
                                      ),
                                      overlayColor: _hudRoseFill.withValues(
                                        alpha: 0.24,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                        overlayRadius: 15,
                                      ),
                                      trackShape:
                                          const RoundedRectSliderTrackShape(),
                                    ),
                                    child: Slider(
                                      key: const ValueKey('native-seek'),
                                      min: minimum,
                                      max: maximum,
                                      value: sliderPosition,
                                      onChanged: value.isInitialized &&
                                              value.duration > Duration.zero
                                          ? (v) {
                                              _hideTimer?.cancel();
                                              setState(
                                                () => _dragPosition = Duration(
                                                  milliseconds: v.round(),
                                                ),
                                              );
                                            }
                                          : null,
                                      onChangeEnd: (v) async {
                                        await _seekAbsolute(
                                          Duration(milliseconds: v.round()),
                                        );
                                        if (mounted) {
                                          setState(() => _dragPosition = null);
                                          _startHideTimer();
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        absoluteDuration > Duration.zero
                            ? PlayerUtils.formatDuration(absoluteDuration)
                            : '--:--',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.68),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (showPlaylistNav)
                        _buildHudIconButton(
                          tooltip: '上一集 ([)',
                          icon: Icons.skip_previous_rounded,
                          iconSize: 22,
                          onPressed: widget.request.hasPreviousEpisode
                              ? () => widget.onSelectPlaylistIndex!(
                                    widget.request.effectivePlaylistIndex - 1,
                                  )
                              : null,
                        ),
                      _buildHudIconButton(
                        key: const ValueKey('native-bottom-play-pause'),
                        tooltip: value.wantsToPlay
                            ? '暂停 (Space)'
                            : '播放 (Space)',
                        icon: value.wantsToPlay
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        iconSize: 24,
                        onPressed: value.isInitialized && value.failure == null
                            ? _togglePlayPause
                            : null,
                      ),
                      if (showPlaylistNav)
                        _buildHudIconButton(
                          tooltip: '下一集 (])',
                          icon: Icons.skip_next_rounded,
                          iconSize: 22,
                          onPressed: widget.request.hasNextEpisode
                              ? () => widget.onSelectPlaylistIndex!(
                                    widget.request.effectivePlaylistIndex + 1,
                                  )
                              : null,
                        ),
                      _buildHudIconButton(
                        tooltip: value.volume <= 0.001
                            ? '取消静音 (M)'
                            : '静音 (M)',
                        icon: value.volume <= 0.001
                            ? Icons.volume_off_rounded
                            : (value.volume < 0.5
                                ? Icons.volume_down_rounded
                                : Icons.volume_up_rounded),
                        iconSize: 20,
                        onPressed: value.isInitialized
                            ? () => unawaited(_toggleMute())
                            : null,
                      ),
                      if (showVolumeSlider)
                        SizedBox(
                          width: 92,
                          child: SliderTheme(
                            data: SliderThemeData(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                              activeTrackColor: _hudRoseFill,
                              inactiveTrackColor:
                                  Colors.white.withValues(alpha: 0.22),
                              thumbColor: Colors.white,
                              overlayColor:
                                  _hudRoseFill.withValues(alpha: 0.22),
                            ),
                            child: Slider(
                              key: const ValueKey('native-volume'),
                              value: value.volume.clamp(0, 1),
                              onChanged: value.isInitialized
                                  ? (volume) {
                                      if (volume > 0) {
                                        _volumeBeforeMute = volume;
                                      }
                                      widget.controller.setVolume(volume);
                                    }
                                  : null,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (showPlaylistNav) ...[
                                  _buildHudChipButton(
                                    label:
                                        '选集 (${widget.request.effectivePlaylistIndex + 1}/${widget.request.playlist!.length})',
                                    icon: Icons.playlist_play_rounded,
                                    tabular: true,
                                    onPressed: _showPlaylistDialog,
                                  ),
                                  const SizedBox(width: 2),
                                ],
                                if (value.audioTracks.length > 1) ...[
                                  _buildHudChipButton(
                                    label: '音轨',
                                    onPressed: value.isInitialized
                                        ? () => _showAudioTrackDialog(value)
                                        : null,
                                  ),
                                  const SizedBox(width: 2),
                                ],
                                Tooltip(
                                  message: '开启字幕或弹幕将自动切换至兼容播放引擎并保留当前进度',
                                  child: _buildHudChipButton(
                                    label: '字幕/弹幕',
                                    onPressed:
                                        _switching ? null : _switchToMdk,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                _buildHudChipButton(
                                  label: _aspectLabel(),
                                  onPressed: value.isInitialized
                                      ? _showAspectRatioDialog
                                      : null,
                                ),
                                const SizedBox(width: 2),
                                _buildHudChipButton(
                                  key: const ValueKey('native-rate'),
                                  label: '${value.rate}x',
                                  tabular: true,
                                  active: value.rate != 1.0,
                                  onPressed: value.isInitialized
                                      ? () => _showSpeedDialog(value.rate)
                                      : null,
                                ),
                                if (isDesktop) ...[
                                  const SizedBox(width: 4),
                                  _buildHudIconButton(
                                    tooltip: _isFullScreen
                                        ? '退出全屏 (F)'
                                        : '全屏 (F)',
                                    icon: _isFullScreen
                                        ? Icons.fullscreen_exit_rounded
                                        : Icons.fullscreen_rounded,
                                    iconSize: 21,
                                    onPressed: () =>
                                        unawaited(_toggleFullScreen()),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
