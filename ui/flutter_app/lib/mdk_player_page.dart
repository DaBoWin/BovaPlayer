import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:fvp/fvp.dart'; // MDK plugin
import 'package:fvp/mdk.dart' as mdk;
import 'package:video_player/video_player.dart';
import 'dart:io' show Directory, File, Platform;
import 'core/theme/design_system.dart';
import 'player/playback_request.dart';
import 'player/playback_session.dart';
import 'player/player_config.dart';
import 'player/player_utils.dart';
import 'player/subtitle_utils.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

// 弹幕功能
import 'features/danmaku/controllers/danmaku_controller.dart';
import 'features/danmaku/widgets/danmaku_view.dart';
import 'features/danmaku/widgets/danmaku_settings_panel.dart';
import 'package:provider/provider.dart';
import 'features/auth/presentation/providers/auth_provider.dart';

enum _GestureAxis { none, horizontal, vertical }

class MdkPlayerPage extends StatefulWidget {
  final String url;
  final String title;
  final Map<String, String>? httpHeaders;
  final List<Map<String, String>>? subtitles;
  final String? itemId;
  final String? serverUrl;
  final String? accessToken;
  final String? userId;
  final bool isSubWindow;
  final Duration? startPosition;
  final int? startTimeTicks;
  final PlaybackRequest? playbackRequest;
  final PlaybackSession? playbackSession;
  final bool manageWindowLifecycle;
  final Future<void> Function()? onExit;
  final ValueChanged<int>? onSelectPlaylistIndex;
  final String? routeReason;
  final VideoPlayerController Function(PlaybackRequest request)? controllerFactory;

  const MdkPlayerPage({
    super.key,
    required this.url,
    required this.title,
    this.httpHeaders,
    this.subtitles,
    this.itemId,
    this.serverUrl,
    this.accessToken,
    this.userId,
    this.isSubWindow = false,
    this.startPosition,
    this.startTimeTicks,
    this.playbackRequest,
    this.playbackSession,
    this.manageWindowLifecycle = true,
    this.onExit,
    this.onSelectPlaylistIndex,
    this.routeReason,
    this.controllerFactory,
  });

  @override
  MdkPlayerPageState createState() => MdkPlayerPageState();
}

class MdkPlayerPageState extends State<MdkPlayerPage> with WindowListener {
  VideoPlayerController? _controller;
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

  bool get _isMultiThreadProxied {
    final uri = Uri.tryParse(_request.url);
    if (uri == null) return false;
    if (uri.host != '127.0.0.1' && uri.host != 'localhost') return false;
    final seg = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
    return seg == 'quark' || seg == 'lazy';
  }
  static bool _mdkInitialized = false; // 全局标记，避免重复初始化
  static bool? _lastRegisteredHwDecode;

  // 弹幕控制器
  late DanmakuController _danmakuController;

  bool _isInitializing = true;
  String? _errorMessage;
  bool _showControls = true;
  bool _isLocked = false;
  double _playbackSpeed = 1.0;
  Timer? _hideTimer;
  Timer? _clockTimer;
  Timer? _speedTimer;
  String _currentTime = '';
  String _networkSpeed = '--';
  String _aspectRatio = 'fit';
  bool _isDragging = false;
  double _dragPosition = 0;
  bool _showProgressHover = false;
  double _hoverProgressPosition = 0;
  int _selectedTextTrack = -1;
  List<Map<String, dynamic>> _textTracks = [];
  List<Map<String, String>> _dynamicEmbySubtitles = const [];
  int _selectedAudioTrack = 0;
  List<Map<String, dynamic>> _audioTracks = [];
  int _subtitleDelayMs = 0;
  bool _isAlwaysOnTop = false;
  bool _showMediaInfo = false;
  bool _isTempBoostSpeed = false;
  double _speedBeforeBoost = 1.0;
  bool _didTriggerAutoNext = false;
  List<Caption> _externalCaptions = const [];
  String _activeSubtitleText = '';
  int _subtitleLoadGeneration = 0;
  http.Client? _subtitleHttpClient;
  Timer? _subtitleSyncTimer;
  final List<Timer> _subtitleProbeTimers = [];
  bool _hasMdkExternalSubtitle = false;
  bool _hasActiveMdkInternalSubtitle = false;

  // 手势控制相关
  double _brightness = 1.0;
  double _volume = 1.0;
  double _volumeBeforeMute = 1.0;
  bool _showLockButton = false;
  Timer? _lockHideTimer;
  bool _isFullScreen = false;
  bool _showBrightnessIndicator = false;
  bool _showVolumeIndicator = false;
  bool _showSeekIndicator = false;
  String _seekIndicatorText = '';
  DateTime? _lastSeekIndicatorUpdateAt;
  bool _gestureControlsBrightness = true;
  double _gestureStartBrightness = 1.0;
  double _gestureStartVolume = 1.0;
  double _sideDragStartLocalDy = 0;
  Duration? _seekStartPosition;
  double _seekDragAccumulatedDx = 0;
  static const Duration _seekIndicatorUpdateInterval =
      Duration(milliseconds: 120);
  static const double _gestureSideWidthFactor = 0.22;
  static const double _gestureCenterWidthFactor = 0.56;
  static const double _gestureRegionHeightFactor = 0.72;
  Timer? _indicatorTimer;

  // 缓冲指示器相关
  bool _forceShowBuffering = false; // 强制显示缓冲指示器（确保用户能看到）
  Timer? _bufferingTimer;

  Duration? _savedPosition;
  Duration? _seekTargetPosition;
  bool _isWindowClosing = false;
  bool _isWindowMaximized = false;
  bool _hasShutdownPlayer = false;
  late final PlaybackRequest _request;
  late final PlaybackSession _session;
  Future<void>? _shutdownFuture;
  int _seekGeneration = 0;
  bool _hasAppliedInitialPosition = false;

  /// 宿主关闭窗口和实播验证使用的实际 MDK controller，不提供测试成功捷径。
  VideoPlayerController? get controller => _controller;
  PlaybackRequest get playbackRequest => _request;
  Future<void> shutdown() => _shutdownPlayer();
  bool _ownsController(VideoPlayerController controller) => mounted && !_hasShutdownPlayer && identical(_controller, controller);

  @override
  void initState() {
    super.initState();
    _request = widget.playbackRequest ?? PlaybackRequest(
      url: widget.url, title: widget.title, httpHeaders: widget.httpHeaders,
      subtitles: widget.subtitles, itemId: widget.itemId, serverUrl: widget.serverUrl,
      accessToken: widget.accessToken, userId: widget.userId,
      isSubWindow: widget.isSubWindow, startPosition: widget.startPosition,
      startTimeTicks: widget.startTimeTicks, volume: _volume,
    );
    _session = widget.playbackSession ?? PlaybackSession(request: _request);
    _volume = _request.volume;
    _playbackSpeed = _request.playbackRate;
    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }

    // 初始化弹幕控制器
    _danmakuController = DanmakuController();

    // 初始化 MDK 全局配置（切集时绝不可用局部字典覆盖 registerWith，否则会清空字幕字体导致下一集无字幕！）
    final hwEnabled = PlayerConfig().hardwareDecodeEnabled;
    final decoders = _videoDecodersForPlatform(hwEnabled);
    if (widget.controllerFactory == null &&
        (!_mdkInitialized || _lastRegisteredHwDecode != hwEnabled)) {
      final fontFile = _resolveSystemSubtitleFontFile();
      final fontFamily = _subtitleFontFamilyForPlatform();
      final globalOptions = <String, Object>{
        if (fontFile != null) 'subtitle.fonts.file': fontFile,
        'subtitle.fonts.family': fontFamily,
        'logLevel': 'Off',
      };
      final isDesktop = !kIsWeb &&
          (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
      registerWith(options: {
        if (decoders.isNotEmpty) 'video.decoders': decoders,
        // 限制 4K+ 中间 Metal/D3D 渲染纹理上限为 2560x1440，大幅降低 DoVi 着色器与逐帧拷贝开销
        if (isDesktop) 'maxWidth': 2560,
        if (isDesktop) 'maxHeight': 1440,
        if (isDesktop) 'fitMaxSize': true,
        'lowLatency': 0,
        'global': globalOptions,
        'player': {
          // 禁用 EIA-608/A53CC 隐藏字幕提取，避免与 PGS 图形字幕切换时触发 libmdk SubtitleImageProducer 死循环
          'cc': '0',
          'avio.reconnect': '1',
          'avio.reconnect_streamed': '1',
          'avio.reconnect_delay_max': '1',
        },
      });
      if (fontFile != null) {
        mdk.setGlobalOption('subtitle.fonts.file', fontFile);
      }
      mdk.setGlobalOption('subtitle.fonts.family', fontFamily);
      _mdkInitialized = true;
      _lastRegisteredHwDecode = hwEnabled;
      print('[播放器] MDK 初始化完成（字幕字体=$fontFile, fontFamily=$fontFamily, hw=$hwEnabled）');
    }

    if (!kIsWeb &&
        (Platform.isMacOS || Platform.isWindows) &&
        widget.isSubWindow &&
        widget.manageWindowLifecycle) {
      windowManager.setPreventClose(true);
      windowManager.addListener(this);
    }

    unawaited(_initializePlayer());
    _updateClock();
    _clockTimer =
        Timer.periodic(const Duration(seconds: 1), (_) => _updateClock());
    _speedTimer = Timer.periodic(
        const Duration(seconds: 1), (_) => _updateNetworkSpeed()); // 1秒高频实时采样，完整捕捉多线程爆发峰值
  }

  Future<void> _initializePlayer() async {
    try {
      await _loadSavedPosition();
      if (!mounted || _hasShutdownPlayer) return;
      final options = VideoPlayerOptions(allowBackgroundPlayback: false, mixWithOthers: false);
      final uri = Uri.parse(_request.url);
      final controller = widget.controllerFactory?.call(_request) ??
          (uri.scheme.isEmpty || uri.scheme == 'file'
              ? VideoPlayerController.file(uri.scheme == 'file' ? File.fromUri(uri) : File(_request.url), videoPlayerOptions: options)
              : VideoPlayerController.networkUrl(uri, httpHeaders: _request.effectiveHttpHeaders, videoPlayerOptions: options));
      _controller = controller;
      controller.addListener(_onControllerValue);
      await controller.initialize();
      if (!_ownsController(controller)) return;

      // 默认 4s 缓冲对于 4K 高码率过小，容易每几秒触发缓冲菊花；扩大到 30s 预缓冲窗口
      if (widget.controllerFactory == null) {
        try {
          final fontFile = _resolveSystemSubtitleFontFile();
          if (fontFile != null) {
            mdk.setGlobalOption('subtitle.fonts.file', fontFile);
            controller.setProperty('subtitle.fonts.file', fontFile);
          }
          controller.setProperty(
            'subtitle.fonts.family',
            _subtitleFontFamilyForPlatform(),
          );
          controller.setProperty('cc', '0');
          final audioFilter = PlayerConfig().buildMdkAudioFilter();
          if (audioFilter.isNotEmpty) {
            controller.setProperty('audio.avfilter', audioFilter);
          }
          controller.setBufferRange(min: 1500, max: 30000);
        } catch (_) {}
      }

      // 显式起点直接执行；有 StartTimeTicks 的流只 seek 相对偏移，绝不二次 seek 整片时间。
      if (_request.hasExplicitStart && _request.initialStreamPosition > Duration.zero) {
        await controller.seekTo(_request.initialStreamPosition);
        if (!_ownsController(controller)) return;
      }
      await controller.setVolume(_volume);
      if (!_ownsController(controller)) return;
      if (_playbackSpeed != 1) {
        await controller.setPlaybackSpeed(_playbackSpeed);
        if (!_ownsController(controller)) return;
      }
      setState(() => _isInitializing = false);
      if (!_request.hasExplicitStart && _savedPosition != null && _savedPosition! > const Duration(seconds: 5)) {
        await _showResumeDialog();
        if (!_ownsController(controller)) return;
      }
      if (_request.autoplay) {
        await controller.play();
        if (!_ownsController(controller)) return;
      }
      // 不再硬等 2.5 秒或以整数秒不变判断卡顿；直接使用插件的真实 buffering 状态。
      _hasAppliedInitialPosition = true;
      _onControllerValue();
      if (widget.controllerFactory == null) {
        await _fetchDynamicEmbySubtitlesIfNeeded();
        if (!_ownsController(controller)) return;
      }
      _loadAudioTracks();
      _loadTextTracks();
      // 懒解析网络流（如切下一集网盘 MKV）在 play() 初期字幕流信息可能延迟就绪，补充可取消的二次探测激活
      if (widget.controllerFactory == null) {
        for (final delayMs in const [700, 2000]) {
          _subtitleProbeTimers.add(
            Timer(Duration(milliseconds: delayMs), () {
              if (!mounted ||
                  _hasShutdownPlayer ||
                  !_ownsController(controller) ||
                  _selectedTextTrack != -1) {
                return;
              }
              if (_audioTracks.isEmpty) _loadAudioTracks();
              _loadTextTracks();
              if (mounted) setState(() {});
            }),
          );
        }
      }
      unawaited(_loadDanmaku());
      _startHideTimer();
      unawaited(_reportPlaybackStart());
    } catch (error) {
      if (mounted && !_hasShutdownPlayer) {
        final baseMessage = '播放失败: $error';
        setState(() {
          _isInitializing = false;
          _forceShowBuffering = false;
          _errorMessage = baseMessage;
        });
        if (widget.controllerFactory == null) {
          unawaited(_diagnoseMediaOpenFailure(baseMessage));
        }
      }
    }
  }

  Future<void> _diagnoseMediaOpenFailure(String fallbackMessage) async {
    final uri = Uri.tryParse(_request.url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return;
    }
    final client = http.Client();
    try {
      final resp = await client
          .get(
            uri,
            headers: {
              ..._request.effectiveHttpHeaders,
              'Range': 'bytes=0-1023',
            },
          )
          .timeout(const Duration(seconds: 5));
      if (!mounted || _hasShutdownPlayer) return;
      final status = resp.statusCode;
      final snippet = utf8
          .decode(
            resp.bodyBytes.take(1024).toList(),
            allowMalformed: true,
          )
          .toLowerCase();
      String? diagnosed;
      if (status == 403) {
        if (snippet.contains('region') || snippet.contains('denied')) {
          diagnosed =
              '视频源拒绝访问 (HTTP 403)：当前网络地区受限（The region has been denied），请切换其他内容源或调整代理/直连节点。';
        } else {
          diagnosed =
              '视频源拒绝访问 (HTTP 403)：可能需要特定 Referer/Cookie 或更换播放线路。';
        }
      } else if (status == 404) {
        diagnosed = '视频地址失效 (HTTP 404)，请切换其他播放线路或数据源。';
      } else if (status >= 400) {
        diagnosed = '视频源返回 HTTP $status，无法打开媒体流。';
      } else if (snippet.contains('<!doctype html') ||
          snippet.contains('<html')) {
        diagnosed =
            '视频地址返回了网页而非流媒体 (HTTP $status)，请尝试切换其他线路（如 m3u8 线路）。';
      }
      if (diagnosed != null && mounted && !_hasShutdownPlayer) {
        setState(() => _errorMessage = diagnosed);
      }
    } catch (_) {
      // Keep original fallbackMessage
    } finally {
      client.close();
    }
  }

  void _onControllerValue() {
    final controller = _controller;
    if (controller == null || !_ownsController(controller)) return;
    final current = controller.value;
    if (current.isInitialized && _hasAppliedInitialPosition) {
      _session.updateStream(_request, position: current.position, duration: current.duration,
        isPaused: !current.isPlaying, volume: _volume, playbackRate: _playbackSpeed);
      if (!_didTriggerAutoNext &&
          current.duration > const Duration(seconds: 3) &&
          current.position >= const Duration(seconds: 1) &&
          current.isCompleted &&
          _request.hasNextEpisode &&
          widget.onSelectPlaylistIndex != null) {
        _didTriggerAutoNext = true;
        final nextIdx = _request.effectivePlaylistIndex + 1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_hasShutdownPlayer) {
            widget.onSelectPlaylistIndex!(nextIdx);
          }
        });
      }
    }
    final nextSubtitleText = current.isInitialized
        ? _resolveExternalSubtitleText(current.position)
        : '';
    setState(() {
      _forceShowBuffering = !current.hasError && current.isBuffering;
      if (current.hasError) {
        _errorMessage = current.errorDescription ?? 'MDK 播放失败';
        if (widget.controllerFactory == null &&
            (_errorMessage?.contains('invalid or unsupported media') ?? false)) {
          unawaited(_diagnoseMediaOpenFailure(_errorMessage!));
        }
      }
      _activeSubtitleText = nextSubtitleText;
    });
  }

  Future<void> _seekToStreamPosition(Duration position) async {
    final controller = _controller;
    if (controller == null || !_ownsController(controller) || !controller.value.isInitialized) return;
    final generation = ++_seekGeneration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (controller.value.duration > Duration.zero && target > controller.value.duration) target = controller.value.duration;
    try {
      await controller.seekTo(target);
      if (!_ownsController(controller) || generation != _seekGeneration) return;
      _onControllerValue();
      unawaited(_reportPlaybackProgress());
    } catch (error) {
      if (_ownsController(controller) && generation == _seekGeneration) {
        setState(() => _errorMessage = '跳转失败: $error');
      }
    }
  }

  static List<String> _videoDecodersForPlatform(bool hwEnabled) {
    if (kIsWeb) return const [];
    if (!hwEnabled) return const ['FFmpeg', 'dav1d'];
    if (Platform.isMacOS || Platform.isIOS) {
      return const ['VT', 'hap', 'FFmpeg', 'dav1d'];
    }
    if (Platform.isWindows) {
      return const ['MFT:d3d=11', 'D3D11', 'DXVA', 'CUDA', 'FFmpeg', 'dav1d'];
    }
    if (Platform.isLinux) {
      return const ['VAAPI', 'VDPAU', 'CUDA', 'FFmpeg', 'dav1d'];
    }
    return const ['AMediaCodec', 'FFmpeg', 'dav1d'];
  }

  void _loadAudioTracks() {
    _audioTracks.clear();
    if (_controller == null || !_controller!.value.isInitialized) return;
    try {
      final mediaInfo = _controller?.getMediaInfo();
      final audioList = mediaInfo?.audio;
      if (audioList != null && audioList.isNotEmpty) {
        for (int i = 0; i < audioList.length; i++) {
          final stream = audioList[i];
          final title = stream.metadata['title']?.trim() ?? '';
          final lang = stream.metadata['language']?.trim() ?? '';
          final codec = stream.codec.codec.toUpperCase();
          final ch = stream.codec.channels;
          final chLabel = ch == 6
              ? '5.1ch'
              : ch == 8
                  ? '7.1ch'
                  : ch > 0
                      ? '${ch}ch'
                      : '';
          final baseName = title.isNotEmpty
              ? title
              : (lang.isNotEmpty ? lang : '音轨 ${i + 1}');
          final suffix = [
            if (lang.isNotEmpty && title.isNotEmpty) lang,
            if (codec.isNotEmpty) codec,
            if (chLabel.isNotEmpty) chLabel,
          ].join(' · ');
          _audioTracks.add({
            'index': i,
            'title': suffix.isNotEmpty ? '$baseName ($suffix)' : baseName,
            'language': lang.isEmpty ? 'und' : lang,
            'codec': codec,
          });
        }
      }
    } catch (_) {}
  }

  void _selectAudioTrack(int index) {
    if (_controller == null || !_controller!.value.isInitialized) return;
    try {
      _controller!.setAudioTracks([index]);
      setState(() => _selectedAudioTrack = index);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换音轨失败: $e')),
        );
      }
    }
  }

  void _adjustSubtitleDelay(int deltaMs, {bool reset = false}) {
    final nextMs = reset ? 0 : (_subtitleDelayMs + deltaMs).clamp(-30000, 30000);
    setState(() {
      _subtitleDelayMs = nextMs;
      if (_controller != null && _controller!.value.isInitialized) {
        _activeSubtitleText =
            _resolveExternalSubtitleText(_controller!.value.position);
      }
    });
    try {
      _controller?.setProperty(
        'subtitle.delay',
        (nextMs / 1000.0).toStringAsFixed(2),
      );
    } catch (_) {}
  }

  static String _subtitleFontFamilyForPlatform() {
    if (kIsWeb) return 'sans-serif';
    if (Platform.isMacOS || Platform.isIOS) return 'Arial Unicode MS';
    if (Platform.isWindows) return 'Microsoft YaHei';
    return 'sans-serif';
  }

  static String? _resolveSystemSubtitleFontFile() {
    if (kIsWeb) return null;
    final candidates = Platform.isMacOS
        ? const [
            '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
            '/System/Library/Fonts/STHeiti Medium.ttc',
            '/System/Library/Fonts/Hiragino Sans GB.ttc',
            '/System/Library/Fonts/Helvetica.ttc',
          ]
        : Platform.isWindows
            ? const [
                r'C:\Windows\Fonts\msyh.ttc',
                r'C:\Windows\Fonts\simhei.ttf',
                r'C:\Windows\Fonts\arial.ttf',
              ]
            : Platform.isLinux
                ? const [
                    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
                    '/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc',
                    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
                  ]
                : const <String>[];
    for (final path in candidates) {
      if (File(path).existsSync()) {
        return path;
      }
    }
    return null;
  }

  /// 播放器内切换到下一集 Emby 剧集时，若请求未预带外挂字幕列表，自动拉取该集的字幕流元数据。
  Future<void> _fetchDynamicEmbySubtitlesIfNeeded() async {
    if ((_request.subtitles != null && _request.subtitles!.isNotEmpty) ||
        _dynamicEmbySubtitles.isNotEmpty) {
      return;
    }
    final serverUrl = _request.serverUrl?.trim();
    final itemId = _request.itemId?.trim();
    final token = _request.accessToken?.trim();
    final userId = _request.userId?.trim();
    if (serverUrl == null ||
        serverUrl.isEmpty ||
        itemId == null ||
        itemId.isEmpty ||
        token == null ||
        token.isEmpty) {
      return;
    }
    try {
      final cleanServer = serverUrl.replaceFirst(RegExp(r'/+$'), '');
      final embyApi =
          cleanServer.toLowerCase().endsWith('/emby') ? cleanServer : '$cleanServer/emby';
      final uri = Uri.parse(
        '$embyApi/Items/$itemId/PlaybackInfo?${userId != null && userId.isNotEmpty ? "UserId=$userId&" : ""}api_key=$token',
      );
      final resp = await http.post(
        uri,
        headers: {
          'X-Emby-Token': token,
          'Content-Type': 'application/json',
        },
        body: '{}',
      ).timeout(const Duration(seconds: 5));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return;
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      final sources = data is Map ? data['MediaSources'] : null;
      if (sources is! List || sources.isEmpty || sources.first is! Map) return;
      final mediaSource = sources.first as Map;
      final mediaSourceId = mediaSource['Id']?.toString() ?? itemId;
      final streams = mediaSource['MediaStreams'];
      if (streams is! List) return;
      final fetched = <Map<String, String>>[];
      for (final raw in streams) {
        if (raw is! Map || raw['Type'] != 'Subtitle') continue;
        final subIdx = raw['Index'];
        if (subIdx == null) continue;
        final codec = (raw['Codec']?.toString() ?? 'srt').toLowerCase();
        if (codec == 'pgssub' || codec == 'dvdsub' || codec == 'dvbsub') {
          continue;
        }
        final ext = (codec == 'ass' || codec == 'ssa')
            ? codec
            : (codec == 'vtt' || codec == 'webvtt' ? 'vtt' : 'srt');
        final subUrl =
            '$embyApi/Videos/$itemId/$mediaSourceId/Subtitles/$subIdx/0/Stream.$ext?api_key=$token';
        fetched.add({
          'title': raw['DisplayTitle']?.toString() ??
              raw['Title']?.toString() ??
              '外挂字幕 $subIdx',
          'language': raw['Language']?.toString() ?? 'und',
          'url': subUrl,
        });
      }
      _dynamicEmbySubtitles = fetched;
    } catch (_) {}
  }

  void _loadTextTracks() {
    _textTracks.clear();

    // 确保已初始化再调用 ext API
    if (_controller == null || !_controller!.value.isInitialized) return;

    // 1. 获取内嵌字幕
    try {
      final mediaInfo = _controller?.getMediaInfo();
      if (mediaInfo?.subtitle != null) {
        if (mediaInfo!.subtitle!.isNotEmpty) {
          _hasActiveMdkInternalSubtitle = true;
        }
        for (int i = 0; i < mediaInfo.subtitle!.length; i++) {
          final stream = mediaInfo.subtitle![i];
          _textTracks.add({
            'index': _textTracks.length,
            'title': stream.metadata['title'] ??
                stream.metadata['language'] ??
                '内置字幕 ${i + 1}',
            'language': stream.metadata['language'] ?? 'und',
            'codec': stream.codec.codec,
            'is_internal': true,
            'mdk_id': i,
          });
        }
      }
    } catch (e) {
      // 静默失败
    }

    // 2. 获取外挂字幕（含切集动态拉取的 Emby 字幕）
    final externalSubs = <Map<String, String>>[
      if (_request.subtitles != null) ..._request.subtitles!,
      ..._dynamicEmbySubtitles,
    ];
    if (externalSubs.isNotEmpty) {
      for (int i = 0; i < externalSubs.length; i++) {
        final subtitle = externalSubs[i];

        // 查重：防止重复加载
        bool exists = _textTracks.any((t) => t['url'] == subtitle['url']);
        if (!exists) {
          _textTracks.add({
            'index': _textTracks.length,
            'title': subtitle['title'] ?? '外挂字幕 ${i + 1}',
            'language': subtitle['language'] ?? 'und',
            'url': subtitle['url'],
            'is_internal': false,
          });
        }
      }
    }

    // 真实播放时默认尝试激活最佳中文轨（优先外挂 SRT/VTT 保证可用，其次内置）
    if (widget.controllerFactory == null &&
        _textTracks.isNotEmpty &&
        _selectedTextTrack == -1) {
      final preferred = _pickPreferredSubtitleTrack();
      if (preferred != null) {
        unawaited(_selectTextTrack(preferred, showErrorOnFailure: false));
      }
    }
  }

  Map<String, dynamic>? _pickPreferredSubtitleTrack() {
    bool isChineseTrack(Map<String, dynamic> track) {
      final combined =
          '${track['language'] ?? ''} ${track['title'] ?? ''}'.toLowerCase();
      return combined.contains('zh') ||
          combined.contains('chi') ||
          combined.contains('zho') ||
          combined.contains('chs') ||
          combined.contains('cht') ||
          combined.contains('简') ||
          combined.contains('繁') ||
          combined.contains('中') ||
          combined.contains('chinese');
    }

    bool isBitmapTrack(Map<String, dynamic> track) {
      final t = '${track['title'] ?? ''} ${track['codec'] ?? ''}'.toLowerCase();
      return t.contains('sup') ||
          t.contains('pgs') ||
          t.contains('vobsub') ||
          t.contains('dvd_subtitle') ||
          t.contains('dvb_subtitle') ||
          t.contains('xsub');
    }

    // 1. 优先文本矢量中文内置轨（ASS/SRT），避开高开销 4K PGS/SUP 图形字幕
    for (final track in _textTracks) {
      if (track['is_internal'] == true &&
          isChineseTrack(track) &&
          !isBitmapTrack(track)) {
        return track;
      }
    }
    for (final track in _textTracks) {
      if (track['is_internal'] == true && isChineseTrack(track)) {
        return track;
      }
    }
    for (final track in _textTracks) {
      if (track['is_internal'] == false && isChineseTrack(track)) {
        return track;
      }
    }
    return _textTracks.first;
  }

  Future<Duration> _safeReadControllerPosition(
    VideoPlayerController? controller,
  ) async {
    if (controller == null) return Duration.zero;
    try {
      final pos = await controller.position;
      if (pos != null) return pos;
    } catch (_) {}
    return controller.value.position;
  }

  void _startSubtitleSyncTimer() {
    _subtitleSyncTimer?.cancel();
    if (_externalCaptions.isEmpty) return;
    _subtitleSyncTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) async {
        final controller = _controller;
        if (!mounted ||
            _hasShutdownPlayer ||
            controller == null ||
            !controller.value.isInitialized ||
            _externalCaptions.isEmpty) {
          return;
        }
        final pos = await _safeReadControllerPosition(controller);
        if (!mounted || _hasShutdownPlayer || _externalCaptions.isEmpty) return;
        final next = _resolveExternalSubtitleText(pos);
        if (next != _activeSubtitleText) {
          setState(() => _activeSubtitleText = next);
        }
      },
    );
  }

  void _safeSetMdkExternalSubtitle(String uri) {
    try {
      _controller?.setExternalSubtitle(uri);
      _hasMdkExternalSubtitle = uri.isNotEmpty;
    } catch (_) {}
  }

  void _clearMdkExternalSubtitleIfNeeded() {
    if (!_hasMdkExternalSubtitle) return;
    _hasMdkExternalSubtitle = false;
    try {
      _controller?.setExternalSubtitle('');
    } catch (_) {}
  }

  void _safeSetMdkSubtitleTracks(List<int> tracks) {
    if (tracks.isEmpty && !_hasActiveMdkInternalSubtitle) {
      return;
    }
    try {
      _controller?.setSubtitleTracks(tracks);
      _hasActiveMdkInternalSubtitle = tracks.isNotEmpty;
    } catch (_) {}
  }

  Future<void> _selectTextTrack(
    Map<String, dynamic>? track, {
    bool showErrorOnFailure = true,
  }) async {
    if (_hasShutdownPlayer) return;
    ++_subtitleLoadGeneration;
    _subtitleHttpClient?.close();
    _subtitleHttpClient = null;
    _subtitleSyncTimer?.cancel();
    _subtitleSyncTimer = null;

    if (track == null) {
      if (_selectedTextTrack == -1 &&
          _externalCaptions.isEmpty &&
          !_hasMdkExternalSubtitle &&
          !_hasActiveMdkInternalSubtitle) {
        return;
      }
      if (mounted) {
        setState(() {
          _selectedTextTrack = -1;
          _externalCaptions = const [];
          _activeSubtitleText = '';
        });
      }
      _clearMdkExternalSubtitleIfNeeded();
      _safeSetMdkSubtitleTracks([]);
      return;
    }

    final index = track['index'] as int;
    final isInternal = track['is_internal'] == true;
    if (_selectedTextTrack == index &&
        (!isInternal || !_hasMdkExternalSubtitle)) {
      return;
    }
    if (mounted) {
      setState(() {
        _selectedTextTrack = index;
        if (isInternal) {
          _externalCaptions = const [];
          _activeSubtitleText = '';
        }
      });
    }

    if (isInternal) {
      _clearMdkExternalSubtitleIfNeeded();
      _safeSetMdkSubtitleTracks([track['mdk_id'] as int]);
      return;
    }

    final url = track['url']?.toString();
    if (url == null || url.isEmpty) return;

    // 使用内置渲染器直接加载外挂文本字幕时，仅清理已加载的 MDK 字幕，避免冗余重开与 seek
    _clearMdkExternalSubtitleIfNeeded();
    _safeSetMdkSubtitleTracks([]);
    await _loadExternalSubtitle(url, showErrorOnFailure: showErrorOnFailure);
  }

  Future<void> _loadExternalSubtitle(
    String url, {
    bool showErrorOnFailure = true,
  }) async {
    final generation = ++_subtitleLoadGeneration;
    final client = http.Client();
    _subtitleHttpClient = client;

    try {
      final parsedInput = Uri.tryParse(url);
      final isLocalFile = url.startsWith('file://') ||
          url.startsWith('/') ||
          RegExp(r'^[A-Za-z]:[\\/]').hasMatch(url) ||
          (parsedInput != null && parsedInput.scheme == 'file');

      List<int>? subtitleBytes;
      String resolvedSource = url;

      if (isLocalFile) {
        final localPath = parsedInput != null && parsedInput.scheme == 'file'
            ? parsedInput.toFilePath()
            : url;
        final file = File(localPath);
        if (await file.exists()) {
          subtitleBytes = await file.readAsBytes();
          resolvedSource = localPath;
        }
      } else {
        final candidateUrls = <String>[];
        void addCandidate(String value) {
          if (!candidateUrls.contains(value)) {
            candidateUrls.add(value);
          }
        }

        addCandidate(url);
        if (parsedInput != null) {
          if (parsedInput.path.startsWith('/Videos/') &&
              !parsedInput.path.startsWith('/emby/Videos/')) {
            addCandidate(
                parsedInput.replace(path: '/emby${parsedInput.path}').toString());
          } else if (parsedInput.path.startsWith('/emby/Videos/')) {
            addCandidate(
              parsedInput
                  .replace(path: parsedInput.path.substring('/emby'.length))
                  .toString(),
            );
          }
          if (parsedInput.path.endsWith('/Stream.srt')) {
            final vttPath =
                '${parsedInput.path.substring(0, parsedInput.path.length - '.srt'.length)}.vtt';
            addCandidate(parsedInput.replace(path: vttPath).toString());
          }
        }

        for (final candidate in candidateUrls) {
          final uri = Uri.tryParse(candidate);
          if (uri == null) continue;
          try {
            final resp = await client
                .get(uri, headers: _request.effectiveHttpHeaders)
                .timeout(const Duration(seconds: 12));
            if (resp.statusCode >= 200 &&
                resp.statusCode < 300 &&
                resp.bodyBytes.isNotEmpty) {
              subtitleBytes = resp.bodyBytes;
              resolvedSource = candidate;
              break;
            }
          } catch (_) {}
        }
      }

      if (!mounted || _hasShutdownPlayer || generation != _subtitleLoadGeneration) {
        return;
      }

      if (subtitleBytes == null || subtitleBytes.isEmpty) {
        if (!isLocalFile) {
          _safeSetMdkExternalSubtitle(url);
        }
        if (showErrorOnFailure && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('外挂字幕加载失败或服务端响应超时')),
          );
        }
        return;
      }

      final content = _decodeSubtitleBytes(subtitleBytes);
      final lowerUrl = resolvedSource.toLowerCase();
      final trimmedLeft = content.trimLeft();
      final isAss = lowerUrl.contains('.ass') ||
          lowerUrl.contains('.ssa') ||
          trimmedLeft.startsWith('[Script Info]');

      if (isAss) {
        final String assFileUri;
        if (isLocalFile) {
          assFileUri = Uri.file(resolvedSource).toString();
        } else {
          final tempFile = File(
            '${Directory.systemTemp.path}/bova_sub_${DateTime.now().microsecondsSinceEpoch}.ass',
          );
          await tempFile.writeAsBytes(subtitleBytes, flush: true);
          if (!mounted ||
              _hasShutdownPlayer ||
              generation != _subtitleLoadGeneration) {
            return;
          }
          assFileUri = Uri.file(tempFile.path).toString();
        }
        _safeSetMdkExternalSubtitle(assFileUri);
        return;
      }

      final captions = _parseFlexibleSubtitles(content);
      debugPrint(
        '[字幕] 外挂字幕加载成功: cues=${captions.length}, source=$resolvedSource',
      );

      if (captions.isEmpty) {
        _safeSetMdkExternalSubtitle(
          isLocalFile ? Uri.file(resolvedSource).toString() : resolvedSource,
        );
        if (showErrorOnFailure && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('未解析到可显示的文本字幕条目，已尝试交由播放器直接加载')),
          );
        }
        return;
      }

      final currentPos = await _safeReadControllerPosition(_controller);
      if (!mounted || _hasShutdownPlayer || generation != _subtitleLoadGeneration) {
        return;
      }
      setState(() {
        _externalCaptions = captions;
        _activeSubtitleText = _resolveExternalSubtitleText(
          currentPos,
          captions: captions,
        );
      });
      _startSubtitleSyncTimer();
    } catch (e) {
      debugPrint('[字幕] 加载外挂字幕异常: $e');
      if (mounted &&
          !_hasShutdownPlayer &&
          generation == _subtitleLoadGeneration &&
          showErrorOnFailure) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('字幕加载失败，请检查网络连接或字幕格式')),
        );
      }
    } finally {
      client.close();
      if (identical(_subtitleHttpClient, client)) {
        _subtitleHttpClient = null;
      }
    }
  }

  static String _decodeSubtitleBytes(List<int> bytes) {
    return SubtitleUtils.decodeSubtitleBytes(bytes);
  }

  static Duration? _parseSubtitleTimestamp(String raw) {
    final match = RegExp(
      r'^(?:(\d{1,3}):)?(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
    final msRaw = match.group(4) ?? '0';
    final ms = int.tryParse(msRaw.padRight(3, '0')) ?? 0;
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: ms,
    );
  }

  static List<Caption> _parseFlexibleSubtitles(String raw) {
    final normalized =
        raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceFirst(RegExp(r'^\uFEFF'), '');
    final lines = normalized.split('\n');
    final cues = <Caption>[];
    final arrowRegex = RegExp(
      r'((?:\d{1,3}:)?\d{1,2}:\d{1,2}(?:[.,]\d{1,3})?)\s*-->\s*((?:\d{1,3}:)?\d{1,2}:\d{1,2}(?:[.,]\d{1,3})?)',
    );

    var i = 0;
    while (i < lines.length) {
      final line = lines[i].trim();
      final match = arrowRegex.firstMatch(line);
      if (match == null) {
        i++;
        continue;
      }

      final start = _parseSubtitleTimestamp(match.group(1)!);
      final end = _parseSubtitleTimestamp(match.group(2)!);
      i++;

      final textLines = <String>[];
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        textLines.add(lines[i].trimRight());
        i++;
      }

      if (start != null && end != null && end > start && textLines.isNotEmpty) {
        cues.add(
          Caption(
            number: cues.length + 1,
            start: start,
            end: end,
            text: textLines.join('\n'),
          ),
        );
      }
    }

    return cues;
  }

  String _resolveExternalSubtitleText(
    Duration streamPosition, {
    List<Caption>? captions,
  }) {
    final activeFile = captions ?? _externalCaptions;
    if (activeFile.isEmpty) return '';

    final absolutePos = _request.absolutePositionFor(streamPosition) -
        Duration(milliseconds: _subtitleDelayMs);
    final matches = <String>[];
    for (final caption in activeFile) {
      if (caption.start <= absolutePos && absolutePos <= caption.end) {
        final cleaned = caption.text
            .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
            .replaceAll(RegExp(r'<[^>]+>'), '')
            .trim();
        if (cleaned.isNotEmpty) {
          matches.add(cleaned);
        }
      }
    }
    return matches.join('\n');
  }

  /// 加载弹幕
  Future<void> _loadDanmaku() async {
    try {
      // 检查用户是否为 Pro 用户
      if (!mounted) return;
      final authProvider = Provider.of<AuthProvider?>(context, listen: false);
      final isPro = authProvider?.user?.isPro ?? false;
      print('[播放器] isPro: $isPro');

      if (!isPro) {
        print('[播放器] 弹幕功能仅限 Pro 用户使用');
        // 禁用弹幕
        _danmakuController
            .updateConfig(_danmakuController.config.copyWith(enabled: false));
        return;
      }

      print('[播放器] 开始加载弹幕: ${widget.title}');
      final success =
          await _danmakuController.loadDanmakuByFileName(widget.title);
      print('[播放器] 弹幕加载结果: $success');
      if (!success && mounted) {
        // 如果加载失败，可以选择显示提示（可选）
        // ScaffoldMessenger.of(context).showSnackBar(
        //   const SnackBar(content: Text('未找到弹幕')),
        // );
      }
    } catch (e) {
      print('[播放器] 加载弹幕异常: $e');
    }
  }

  Future<void> _loadSavedPosition() async {
    if (_request.hasExplicitStart) return;
    _savedPosition = await _session.loadSavedPosition();
  }

  void _captureSessionPosition() {
    final current = _controller?.value;
    if (current == null || !current.isInitialized || !_hasAppliedInitialPosition) return;
    _session.updateStream(_request, position: current.position, duration: current.duration,
      isPaused: !current.isPlaying, volume: _volume, playbackRate: _playbackSpeed);
  }

  Future<void> _savePlayPosition() {
    _captureSessionPosition();
    return _session.savePosition();
  }

  Future<void> _showResumeDialog() async {
    if (!mounted || _hasShutdownPlayer || _controller == null || _savedPosition == null) return;
    final resume = await PlayerUtils.showResumeDialog(context, _savedPosition!);
    if (mounted && !_hasShutdownPlayer && resume == true && _savedPosition != null) {
      await _seekToStreamPosition(_request.streamPositionFor(_savedPosition!));
    }
  }

  void _handleVerticalDragUpdate(double totalDy) {
    if (_isLocked) return;
    final screenHeight = MediaQuery.of(context).size.height;
    final valueDelta =
        (-totalDy / (screenHeight * _gestureRegionHeightFactor) * 0.9)
            .clamp(-1.0, 1.0);

    if (_gestureControlsBrightness) {
      setState(() {
        _brightness = (_gestureStartBrightness + valueDelta).clamp(0.0, 1.0);
        _showBrightnessIndicator = true;
        _showVolumeIndicator = false;
        _showSeekIndicator = false;
      });
      SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
        statusBarBrightness:
            _brightness > 0.5 ? Brightness.light : Brightness.dark,
      ));
    } else {
      setState(() {
        _volume = (_gestureStartVolume + valueDelta).clamp(0.0, 1.0);
        _showVolumeIndicator = true;
        _showBrightnessIndicator = false;
        _showSeekIndicator = false;
      });
      _controller?.setVolume(_volume);
    }

    _startIndicatorTimer();
  }

  void _handleSideGestureStart(DragStartDetails details, bool controlsBrightness) {
    if (_isLocked || _controller == null) return;
    _gestureControlsBrightness = controlsBrightness;
    _gestureStartBrightness = _brightness;
    _gestureStartVolume = _volume;
    _sideDragStartLocalDy = details.localPosition.dy;
  }

  void _handleCenterSeekStart(DragStartDetails details) {
    if (_isLocked || _controller == null) return;
    _seekStartPosition = _controller!.value.position;
    _seekTargetPosition = _seekStartPosition;
    _seekDragAccumulatedDx = 0;
    _lastSeekIndicatorUpdateAt = null;
  }

  void _handleCenterSeekUpdate(DragUpdateDetails details) {
    if (_isLocked || _controller == null) return;
    if (_seekStartPosition == null) return;

    final duration = _controller!.value.duration;
    if (duration.inSeconds <= 0) return;

    _seekDragAccumulatedDx += details.delta.dx;

    final gestureWidth =
        MediaQuery.of(context).size.width * _gestureCenterWidthFactor;
    final offsetSeconds =
        ((_seekDragAccumulatedDx / gestureWidth).clamp(-1.0, 1.0) * 600).round();
    final newSeconds =
        (_seekStartPosition!.inSeconds + offsetSeconds).clamp(0, duration.inSeconds);
    _seekTargetPosition = Duration(seconds: newSeconds);

    final absoluteSeconds = _request.absolutePositionFor(Duration(seconds: newSeconds)).inSeconds;
    final minutes = absoluteSeconds ~/ 60;
    final seconds = absoluteSeconds % 60;
    final timeStr =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    final shouldRefreshUi = _seekIndicatorText != timeStr &&
        (_lastSeekIndicatorUpdateAt == null ||
            now.difference(_lastSeekIndicatorUpdateAt!) >=
                _seekIndicatorUpdateInterval);

    if (shouldRefreshUi || !_showSeekIndicator) {
      _lastSeekIndicatorUpdateAt = now;
      setState(() {
        _showSeekIndicator = true;
        _showBrightnessIndicator = false;
        _showVolumeIndicator = false;
        _seekIndicatorText = timeStr;
      });
    }

    _startIndicatorTimer();
  }

  void _handleCenterSeekEnd(DragEndDetails details) {
    if (!_isLocked && _seekTargetPosition != null && _controller != null) {
      unawaited(_seekToStreamPosition(_seekTargetPosition!));
      setState(() => _showSeekIndicator = false);
    }
    _resetGestureTracking();
  }

  void _resetGestureTracking() {
    _seekStartPosition = null;
    _seekTargetPosition = null;
    _seekDragAccumulatedDx = 0;
    _lastSeekIndicatorUpdateAt = null;
  }

  void _startIndicatorTimer() {
    _indicatorTimer?.cancel();
    _indicatorTimer = Timer(const Duration(seconds: 2), () {
      if (mounted)
        setState(() {
          _showBrightnessIndicator = false;
          _showVolumeIndicator = false;
          _showSeekIndicator = false;
        });
    });
  }

  Future<void> _reportPlaybackStart() {
    _captureSessionPosition();
    return _session.start();
  }

  Future<void> _reportPlaybackProgress() {
    _captureSessionPosition();
    return _session.reportProgress();
  }

  Future<void> _reportPlaybackStopped() {
    _captureSessionPosition();
    return _session.stop();
  }

  void _cancelPlayerTimers() {
    _hideTimer?.cancel();
    _lockHideTimer?.cancel();
    _clockTimer?.cancel();
    _speedTimer?.cancel();
    _indicatorTimer?.cancel();
    _bufferingTimer?.cancel();
    _subtitleSyncTimer?.cancel();
    for (final t in _subtitleProbeTimers) {
      t.cancel();
    }
    _subtitleProbeTimers.clear();
    _subtitleSyncTimer?.cancel();
  }

  Future<void> _shutdownPlayer() => _shutdownFuture ??= _releasePlayer();

  Future<void> _releasePlayer() async {
    if (_hasShutdownPlayer) return;
    _hasShutdownPlayer = true;
    ++_subtitleLoadGeneration;
    _subtitleHttpClient?.close();
    _subtitleHttpClient = null;
    _cancelPlayerTimers();
    // 在清空 controller 之前捕获位置，但不让 HTTP/磁盘阻挡停音。
    unawaited(_savePlayPosition());
    unawaited(_reportPlaybackStopped());
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_onControllerValue);
    _danmakuController.dispose();
    if (!kIsWeb && Platform.isMacOS) unawaited(_setMacWindowButtonsVisible(true));
    Future<void> ignoreReleaseError(Future<void> Function() operation) async {
      try { await operation().timeout(const Duration(seconds: 3)); } catch (_) {}
    }
    if (controller != null) {
      // dispose 可能等待尚未完成的 initialize；后续 continuation 已被 _ownsController 撤销。
      await Future.wait([
        ignoreReleaseError(controller.pause),
        ignoreReleaseError(controller.dispose),
      ]);
    }
  }

  @override
  void onWindowClose() async {
    if (_isWindowClosing) {
      return;
    }
    _isWindowClosing = true;

    await _shutdownPlayer();
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  @override
  void dispose() {
    if (!kIsWeb &&
        (Platform.isMacOS || Platform.isWindows) &&
        widget.isSubWindow &&
        widget.manageWindowLifecycle) {
      windowManager.removeListener(this);
      windowManager.setPreventClose(false);
    }

    unawaited(_shutdownPlayer());
    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    super.dispose();
  }

  void _updateClock() {
    if (mounted) {
      setState(() {
        _currentTime = DateFormat('HH:mm').format(DateTime.now());
      });
    }
  }

  void _updateNetworkSpeed() async {
    if (!mounted || _controller == null || !_controller!.value.isInitialized) {
      return;
    }

    try {
      if (!kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isAndroid)) {
        final bytesPerSecond =
            await _networkSpeedChannel.invokeMethod<double>('getNetworkSpeed');
        if (bytesPerSecond != null && bytesPerSecond.isFinite && bytesPerSecond >= 0 && mounted) {
          final isBuffering = _controller!.value.isBuffering;
          final label = isBuffering && bytesPerSecond < 1024
              ? '缓冲中...'
              : _formatSpeed(bytesPerSecond);
          setState(() => _networkSpeed = label);
          return;
        }
      }

      if (!mounted || _hasShutdownPlayer || _controller == null) return;
      setState(() {
        _networkSpeed = _controller!.value.isBuffering ? '缓冲中...' : '--';
      });
    } catch (_) {
      if (!mounted || _hasShutdownPlayer || _controller == null) return;
      setState(() {
        _networkSpeed = _controller!.value.isBuffering ? '缓冲中...' : '--';
      });
    }
  }

  String _formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond < 0) return '0 B/s';
    if (bytesPerSecond < 1024)
      return '${bytesPerSecond.toStringAsFixed(0)} B/s';
    if (bytesPerSecond < 1024 * 1024)
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(2)} MB/s';
  }

  Future<void> _setMacWindowButtonsVisible(bool visible) async {
    if (kIsWeb || !Platform.isMacOS) return;

    if (widget.isSubWindow) {
      try {
        await windowManager.setTitleBarStyle(
          TitleBarStyle.hidden,
          windowButtonVisibility: visible,
        );
      } catch (_) {}
    }
  }

  void _startHideTimer() {
    if (!mounted || _hasShutdownPlayer || _isDragging) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _controller?.value.isPlaying == true && !_isDragging) {
        setState(() => _showControls = false);
        if (Platform.isAndroid || Platform.isIOS) {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        }
        if (Platform.isMacOS) {
          _setMacWindowButtonsVisible(false);
        }
      }
    });
  }

  void _showAndRestartControls() {
    if (_hasShutdownPlayer || _isLocked) return;
    if (!_showControls) {
      setState(() => _showControls = true);
      if (Platform.isMacOS) {
        unawaited(_setMacWindowButtonsVisible(true));
      }
    }
    _startHideTimer();
  }

  void _revealLockButtonTemporarily() {
    _lockHideTimer?.cancel();
    if (!_showLockButton) {
      setState(() => _showLockButton = true);
    }
    _lockHideTimer = Timer(const Duration(seconds: 2, milliseconds: 500), () {
      if (mounted && _isLocked) {
        setState(() => _showLockButton = false);
      }
    });
  }

  void _toggleControls() {
    if (_isLocked) {
      _revealLockButtonTemporarily();
      return;
    }
    setState(() => _showControls = !_showControls);

    if (_showControls) {
      if (Platform.isAndroid || Platform.isIOS) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
      if (Platform.isMacOS) {
        _setMacWindowButtonsVisible(true);
      }
      _startHideTimer();
    } else {
      if (Platform.isAndroid || Platform.isIOS) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      }
      if (Platform.isMacOS) {
        _setMacWindowButtonsVisible(false);
      }
      _hideTimer?.cancel();
    }
  }

  void _setVolumeLevel(double nextVolume, {bool showIndicator = true}) {
    final clamped = nextVolume.clamp(0.0, 1.0);
    if (clamped > 0) {
      _volumeBeforeMute = clamped;
    }
    setState(() {
      _volume = clamped;
      if (showIndicator) {
        _showVolumeIndicator = true;
        _showBrightnessIndicator = false;
        _showSeekIndicator = false;
      }
    });
    _controller?.setVolume(clamped);
    if (showIndicator) {
      _startIndicatorTimer();
    }
  }

  void _toggleMute() {
    if (_volume > 0.001) {
      _volumeBeforeMute = _volume;
      _setVolumeLevel(0.0);
    } else {
      _setVolumeLevel(_volumeBeforeMute > 0.05 ? _volumeBeforeMute : 1.0);
    }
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

  void _openDanmakuSettingsDialog() {
    _hideTimer?.cancel();
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.56),
      builder: (dialogContext) {
        final screen = MediaQuery.sizeOf(dialogContext);
        final maxWidth = (screen.width - 32).clamp(260.0, 440.0);
        final maxHeight = (screen.height - 32).clamp(220.0, 640.0);
        return GestureDetector(
          onTap: () => Navigator.pop(dialogContext),
          child: Material(
            color: Colors.transparent,
            child: SafeArea(
              child: Center(
                child: GestureDetector(
                  onTap: () {},
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: maxWidth,
                      maxHeight: maxHeight,
                    ),
                    child: SingleChildScrollView(
                      child: DanmakuSettingsPanel(
                        controller: _danmakuController,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  Future<void> _closePlayerWindow() async {
    await _shutdownPlayer();
    if (widget.onExit != null) {
      await widget.onExit!();
      return;
    }
    if (!kIsWeb &&
        (Platform.isMacOS || Platform.isWindows) &&
        widget.isSubWindow &&
        widget.manageWindowLifecycle) {
      await windowManager.close();
      return;
    }
    if (mounted) await Navigator.maybePop(context);
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  void _seek(Duration offset) {
    if (_controller == null) return;
    final currentPos = _controller!.value.position;
    final newPos = currentPos + offset;
    final duration = _controller!.value.duration;
    final clampedPos = Duration(
        milliseconds: newPos.inMilliseconds.clamp(0, duration.inMilliseconds));

    unawaited(_seekToStreamPosition(clampedPos));
    _startHideTimer();
  }

  void _togglePlayPause() {
    if (_controller == null) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
    } else {
      _controller!.play();
    }
    _startHideTimer();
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
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _isTempBoostSpeed) {
      return;
    }
    _speedBeforeBoost = _playbackSpeed;
    final boostSpeed = _playbackSpeed >= 2.0 ? 3.0 : 2.0;
    setState(() => _isTempBoostSpeed = true);
    _controller?.setPlaybackSpeed(boostSpeed);
  }

  void _stopTempSpeedBoost() {
    if (!_isTempBoostSpeed) return;
    setState(() => _isTempBoostSpeed = false);
    _controller?.setPlaybackSpeed(_speedBeforeBoost);
  }

  void _changeSpeed(double speed) {
    setState(() {
      _playbackSpeed = speed;
      _speedBeforeBoost = speed;
      _isTempBoostSpeed = false;
    });
    _controller?.setPlaybackSpeed(speed);
    Navigator.pop(context);
  }

  void _changeAspectRatio(String ratio) {
    setState(() => _aspectRatio = ratio);
    Navigator.pop(context);
  }

  String _getAspectRatioLabel() {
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

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    final dimAlpha = isDesktop ? 0.0 : ((1.0 - _brightness) * 0.65).clamp(0.0, 0.65);

    return PopScope(
      canPop: !(!kIsWeb &&
          (Platform.isMacOS || Platform.isWindows) &&
          widget.isSubWindow &&
          widget.manageWindowLifecycle),
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _closePlayerWindow();
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent &&
              event.logicalKey == LogicalKeyboardKey.arrowRight &&
              _isTempBoostSpeed) {
            _stopTempSpeedBoost();
            return KeyEventResult.handled;
          }
          if (event is KeyRepeatEvent &&
              event.logicalKey == LogicalKeyboardKey.arrowRight &&
              !_isLocked) {
            _startTempSpeedBoost();
            return KeyEventResult.handled;
          }
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (_isLocked) {
            if (event.logicalKey == LogicalKeyboardKey.escape) {
              setState(() {
                _isLocked = false;
                _showControls = true;
              });
              _startHideTimer();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }
          switch (event.logicalKey) {
            case LogicalKeyboardKey.space:
              _togglePlayPause();
              _showAndRestartControls();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.arrowLeft:
              _seek(const Duration(seconds: -10));
              _showAndRestartControls();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.arrowRight:
              _seek(const Duration(seconds: 10));
              _showAndRestartControls();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.bracketLeft:
            case LogicalKeyboardKey.pageUp:
              if (_request.hasPreviousEpisode &&
                  widget.onSelectPlaylistIndex != null) {
                widget.onSelectPlaylistIndex!(
                    _request.effectivePlaylistIndex - 1);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            case LogicalKeyboardKey.bracketRight:
            case LogicalKeyboardKey.pageDown:
              if (_request.hasNextEpisode &&
                  widget.onSelectPlaylistIndex != null) {
                widget.onSelectPlaylistIndex!(
                    _request.effectivePlaylistIndex + 1);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            case LogicalKeyboardKey.arrowUp:
              _setVolumeLevel(_volume + 0.05);
              return KeyEventResult.handled;
            case LogicalKeyboardKey.arrowDown:
              _setVolumeLevel(_volume - 0.05);
              return KeyEventResult.handled;
            case LogicalKeyboardKey.keyM:
              _toggleMute();
              return KeyEventResult.handled;
            case LogicalKeyboardKey.keyI:
              setState(() => _showMediaInfo = !_showMediaInfo);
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
                unawaited(_closePlayerWindow());
              }
              return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: MouseRegion(
            onHover: isDesktop ? (_) => _showAndRestartControls() : null,
            child: GestureDetector(
              onTap: _toggleControls,
              child: Stack(
                children: [
                  if (_errorMessage == null && _controller != null && _controller!.value.isInitialized)
                    RepaintBoundary(
                      child: Center(
                        child: _aspectRatio == 'fill'
                            ? SizedBox.expand(
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  child: SizedBox(
                                    width: _controller!.value.size.width,
                                    height: _controller!.value.size.height,
                                    child: VideoPlayer(_controller!),
                                  ),
                                ),
                              )
                            : _aspectRatio == 'stretch'
                                ? SizedBox.expand(child: VideoPlayer(_controller!))
                                : AspectRatio(
                                    aspectRatio: _aspectRatio == '16:9'
                                        ? (16.0 / 9.0)
                                        : _aspectRatio == '4:3'
                                            ? (4.0 / 3.0)
                                            : _controller!.value.aspectRatio,
                                    child: VideoPlayer(_controller!),
                                  ),
                      ),
                    )
                  else if (_isInitializing && _errorMessage == null)
                    _buildBufferingIndicator()
                  else if (_errorMessage != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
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
                                  _errorMessage!,
                                  style: const TextStyle(
                                    color: _hudError,
                                    fontSize: 13.5,
                                    height: 1.45,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (dimAlpha > 0.005)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: dimAlpha),
                        ),
                      ),
                    ),

                  if (_showBrightnessIndicator) _buildBrightnessIndicator(),
                  if (_showVolumeIndicator) _buildVolumeIndicator(),
                  if (_showSeekIndicator) _buildSeekIndicator(),

                  if (isDesktop)
                    Positioned.fill(
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: 1,
                          heightFactor: _gestureRegionHeightFactor,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: !_isLocked ? _togglePlayPause : null,
                            onLongPressStart: !_isLocked
                                ? (_) => _startTempSpeedBoost()
                                : null,
                            onLongPressEnd: (_) => _stopTempSpeedBoost(),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    )
                  else
                    Positioned.fill(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 22,
                            child: Center(
                              child: FractionallySizedBox(
                                widthFactor: 1,
                                heightFactor: _gestureRegionHeightFactor,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onLongPressStart: !_isLocked
                                      ? (_) => _startTempSpeedBoost()
                                      : null,
                                  onLongPressEnd: (_) => _stopTempSpeedBoost(),
                                  onVerticalDragStart: (details) =>
                                      _handleSideGestureStart(details, true),
                                  onVerticalDragUpdate: (details) =>
                                      _handleVerticalDragUpdate(
                                          details.localPosition.dy -
                                              _sideDragStartLocalDy),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 56,
                            child: Center(
                              child: FractionallySizedBox(
                                widthFactor: 1,
                                heightFactor: _gestureRegionHeightFactor,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onDoubleTap:
                                      !_isLocked ? _togglePlayPause : null,
                                  onLongPressStart: !_isLocked
                                      ? (_) => _startTempSpeedBoost()
                                      : null,
                                  onLongPressEnd: (_) => _stopTempSpeedBoost(),
                                  onHorizontalDragStart: _handleCenterSeekStart,
                                  onHorizontalDragUpdate:
                                      _handleCenterSeekUpdate,
                                  onHorizontalDragEnd: _handleCenterSeekEnd,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 22,
                            child: Center(
                              child: FractionallySizedBox(
                                widthFactor: 1,
                                heightFactor: _gestureRegionHeightFactor,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onLongPressStart: !_isLocked
                                      ? (_) => _startTempSpeedBoost()
                                      : null,
                                  onLongPressEnd: (_) => _stopTempSpeedBoost(),
                                  onVerticalDragStart: (details) =>
                                      _handleSideGestureStart(details, false),
                                  onVerticalDragUpdate: (details) =>
                                      _handleVerticalDragUpdate(
                                          details.localPosition.dy -
                                              _sideDragStartLocalDy),
                                  child: const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                        ],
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
                                  '${_speedBeforeBoost >= 2.0 ? "3.0" : "2.0"}x 倍速播放中',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (_showMediaInfo && _controller != null)
                    _buildMediaInfoOverlay(),

                  // 弹幕层（未开启或无弹幕时不挂载 Ticker，避免 60/120Hz 空刷新拖慢 4K 渲染）
                  if (_controller != null && _controller!.value.isInitialized)
                    ListenableBuilder(
                      listenable: _danmakuController,
                      builder: (context, _) {
                        if (!_danmakuController.config.enabled ||
                            _danmakuController.danmakuList.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return RepaintBoundary(
                          child: DanmakuView(
                            danmakuList: _danmakuController.danmakuList,
                            currentPosition: _request.absolutePositionFor(_controller!.value.position),
                            isPlaying: _controller!.value.isPlaying,
                            playbackRate: _isTempBoostSpeed
                                ? (_speedBeforeBoost >= 2.0 ? 3.0 : 2.0)
                                : _playbackSpeed,
                            config: _danmakuController.config,
                          ),
                        );
                      },
                    ),

                  if (_activeSubtitleText.isNotEmpty)
                    AnimatedPositioned(
                      duration: DesignSystem.motion(
                        context,
                        DesignSystem.durationNormal,
                      ),
                      curve: DesignSystem.easeOutQuart,
                      left: 32,
                      right: 32,
                      bottom: _showControls && !_isLocked ? 128 : 34,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.62),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _activeSubtitleText,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                height: 1.35,
                                fontWeight: FontWeight.w500,
                                shadows: [
                                  Shadow(
                                    color: Colors.black,
                                    blurRadius: 6,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (_errorMessage == null &&
                      !_isInitializing &&
                      _controller != null)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: !(_showControls && !_isLocked),
                        child: AnimatedOpacity(
                          opacity: (_showControls && !_isLocked) ? 1.0 : 0.0,
                          duration: DesignSystem.motion(
                            context,
                            DesignSystem.durationNormal,
                          ),
                          curve: DesignSystem.easeOutQuart,
                          child: _buildControls(),
                        ),
                      ),
                    ),

                  // 缓冲加载动画（放在最上层，确保不被遮挡）
                  if (_errorMessage == null &&
                      (_forceShowBuffering ||
                          (_controller != null &&
                              _controller!.value.isInitialized &&
                              _controller!.value.isBuffering)))
                    _buildBufferingIndicator(),

                  // 初始化/解码失败时也保留可用退出，错误不被旧画面/无限spinner遮住。
                  if (_isInitializing || _errorMessage != null)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: SafeArea(
                        child: Container(
                          decoration: BoxDecoration(
                            color: _hudSurface.withValues(alpha: 0.72),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                              width: 0.8,
                            ),
                          ),
                          child: IconButton(
                            key: const ValueKey('mdk-status-exit'),
                            tooltip: '退出播放',
                            onPressed: () => unawaited(_closePlayerWindow()),
                            style: IconButton.styleFrom(
                              shape: const CircleBorder(),
                              hoverColor: Colors.white.withValues(alpha: 0.14),
                              focusColor: Colors.white.withValues(alpha: 0.20),
                            ),
                            icon: const Icon(
                              CupertinoIcons.chevron_back,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ),

                  if (!isDesktop && (_isLocked ? _showLockButton : _showControls))
                    Positioned(
                      left: 16,
                      top: MediaQuery.sizeOf(context).height / 2 - 22,
                      child: Container(
                        decoration: BoxDecoration(
                          color: _hudSurface.withValues(alpha: 0.74),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _isLocked
                                ? _hudRoseAccent.withValues(alpha: 0.45)
                                : Colors.white.withValues(alpha: 0.14),
                            width: 0.8,
                          ),
                        ),
                        child: IconButton(
                          tooltip: _isLocked ? '解锁屏幕' : '锁定屏幕',
                          style: IconButton.styleFrom(
                            shape: const CircleBorder(),
                            hoverColor: Colors.white.withValues(alpha: 0.14),
                            focusColor: Colors.white.withValues(alpha: 0.20),
                          ),
                          icon: Icon(
                            _isLocked
                                ? Icons.lock_rounded
                                : Icons.lock_open_rounded,
                            color: _isLocked ? _hudRoseAccent : Colors.white,
                            size: 21,
                          ),
                          onPressed: () {
                            setState(() {
                              _isLocked = !_isLocked;
                              if (_isLocked) {
                                _showControls = false;
                                _revealLockButtonTemporarily();
                              } else {
                                _lockHideTimer?.cancel();
                                _showLockButton = false;
                                _showControls = true;
                                _startHideTimer();
                              }
                            });
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
    Color? hoverColor,
  }) {
    final resolvedActive = activeColor ?? _hudRoseAccent;
    final resolvedColor = active
        ? resolvedActive
        : (color ?? Colors.white.withValues(alpha: 0.88));
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: active
            ? resolvedActive.withValues(alpha: 0.16)
            : Colors.transparent,
        hoverColor: hoverColor ?? Colors.white.withValues(alpha: 0.14),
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
      icon: Icon(
        icon,
        color: onPressed != null ? resolvedColor : Colors.white30,
        size: iconSize,
      ),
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
    final textColor =
        active ? _hudRoseAccent : Colors.white.withValues(alpha: 0.92);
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

  Widget _buildControls() {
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
          _buildTopBar(),
          const Spacer(),
          _buildCenterControls(),
          const Spacer(),
          _buildInteractiveProgressBar(),
          _buildBottomBar(),
        ],
      ),
    );
  }

  Future<void> _toggleMaximizeWindow() async {
    if (kIsWeb || !(Platform.isWindows || Platform.isLinux)) return;
    try {
      final maximized = await windowManager.isMaximized();
      if (maximized) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
      if (mounted) {
        setState(() => _isWindowMaximized = !maximized);
      }
    } catch (_) {}
  }

  Widget _buildTopBar() {
    final bool isMacOS = !kIsWeb && Platform.isMacOS;
    final bool isDesktop = !kIsWeb &&
        (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    final bool showDesktopWindowControls =
        !kIsWeb && (Platform.isWindows || Platform.isLinux) && widget.isSubWindow;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final showTopSpeed = viewportWidth >= 440;
    final showTopClock = viewportWidth >= 540;

    return SafeArea(
      bottom: false,
      child: DragToMoveArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            isMacOS ? 78.0 : 12.0,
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
                  tooltip: '退出播放 (Esc)',
                  icon: CupertinoIcons.chevron_back,
                  iconSize: 20,
                  onPressed: _closePlayerWindow,
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: widget.routeReason ?? 'MDK / FFmpeg',
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                DesignSystem.radiusLg,
                              ),
                            ),
                            content: Text(
                              widget.routeReason ?? 'MDK：保留外挂与内嵌字幕支持',
                            ),
                          ),
                        ),
                      borderRadius: BorderRadius.circular(
                        DesignSystem.radiusFull,
                      ),
                      hoverColor: Colors.white.withValues(alpha: 0.14),
                      focusColor: Colors.white.withValues(alpha: 0.20),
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
                              'MDK',
                              style: TextStyle(
                                color: _hudEmeraldSoft,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.info_outline_rounded,
                              color: Colors.white.withValues(alpha: 0.56),
                              size: 12,
                            ),
                          ],
                        ),
                      ),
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
                    widget.title,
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
                      _currentTime,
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
                  tooltip: '媒体信息 (I)',
                  icon: Icons.info_outline_rounded,
                  iconSize: 19,
                  active: _showMediaInfo,
                  activeColor: _hudEmerald,
                  onPressed: () =>
                      setState(() => _showMediaInfo = !_showMediaInfo),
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
                if (showDesktopWindowControls) ...[
                  const SizedBox(width: 2),
                  _buildHudIconButton(
                    tooltip: '最小化',
                    icon: Icons.remove_rounded,
                    iconSize: 18,
                    color: Colors.white70,
                    onPressed: () => unawaited(windowManager.minimize()),
                  ),
                  _buildHudIconButton(
                    tooltip: _isWindowMaximized ? '还原' : '最大化',
                    icon: _isWindowMaximized
                        ? Icons.filter_none_rounded
                        : Icons.crop_square_rounded,
                    iconSize: 15,
                    color: Colors.white70,
                    onPressed: () => unawaited(_toggleMaximizeWindow()),
                  ),
                  _buildHudIconButton(
                    tooltip: '关闭窗口',
                    icon: Icons.close_rounded,
                    iconSize: 18,
                    color: Colors.white,
                    hoverColor: DesignSystem.error.withValues(alpha: 0.72),
                    onPressed: _closePlayerWindow,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCenterControls() {
    final showPlaylistNav =
        _request.hasPlaylist && widget.onSelectPlaylistIndex != null;
    final compactCenter = MediaQuery.sizeOf(context).width < 480;
    final isPlaying = _controller?.value.isPlaying == true;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (showPlaylistNav) ...[
          _buildCircleButton(
            tooltip: '上一集 ([)',
            icon: Icons.skip_previous_rounded,
            size: 44,
            iconSize: 24,
            onPressed: _request.hasPreviousEpisode
                ? () => widget.onSelectPlaylistIndex!(
                      _request.effectivePlaylistIndex - 1,
                    )
                : null,
          ),
          SizedBox(width: compactCenter ? 14 : 24),
        ],
        _buildCircleButton(
          tooltip: '后退 10 秒',
          icon: Icons.replay_10_rounded,
          size: 48,
          iconSize: 26,
          onPressed: () => _seek(const Duration(seconds: -10)),
        ),
        SizedBox(width: compactCenter ? 18 : 32),
        _buildCircleButton(
          tooltip: isPlaying ? '暂停 (Space)' : '播放 (Space)',
          icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: 64,
          iconSize: 38,
          primary: true,
          onPressed: _togglePlayPause,
        ),
        SizedBox(width: compactCenter ? 18 : 32),
        _buildCircleButton(
          tooltip: '前进 10 秒',
          icon: Icons.forward_10_rounded,
          size: 48,
          iconSize: 26,
          onPressed: () => _seek(const Duration(seconds: 10)),
        ),
        if (showPlaylistNav) ...[
          SizedBox(width: compactCenter ? 14 : 24),
          _buildCircleButton(
            tooltip: '下一集 (])',
            icon: Icons.skip_next_rounded,
            size: 44,
            iconSize: 24,
            onPressed: _request.hasNextEpisode
                ? () => widget.onSelectPlaylistIndex!(
                      _request.effectivePlaylistIndex + 1,
                    )
                : null,
          ),
        ],
      ],
    );
  }

  Widget _buildCircleButton({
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

  Widget _buildInteractiveProgressBar() {
    final position = _controller?.value.position ?? Duration.zero;
    final duration = _controller?.value.duration ?? Duration.zero;
    final streamOffsetMs = _request.streamStartOffset.inMilliseconds.toDouble();
    final maxMs = duration.inMilliseconds.toDouble();
    final absMaxMs =
        _request.absoluteDurationFor(duration).inMilliseconds.toDouble();
    final isActive = _showProgressHover || _isDragging;

    double progressBarStreamPositionFromDx(
      double localDx,
      double totalWidth,
    ) {
      if (totalWidth <= 0 || maxMs <= 0 || absMaxMs <= 0) return 0;
      final absTarget = ((localDx / totalWidth) * absMaxMs).clamp(0.0, absMaxMs);
      return (absTarget - streamOffsetMs).clamp(0.0, maxMs).toDouble();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      child: Row(
        children: [
          Text(
            _isDragging
                ? _formatDuration(_request.absolutePositionFor(Duration(milliseconds: _dragPosition.toInt())))
                : _formatDuration(_request.absolutePositionFor(position)),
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
                final totalWidth = constraints.maxWidth;
                final absCurrentMs = _isDragging
                    ? (_dragPosition + streamOffsetMs)
                    : _request
                        .absolutePositionFor(position)
                        .inMilliseconds
                        .toDouble();
                final progress = absMaxMs > 0
                    ? (absCurrentMs / absMaxMs).clamp(0.0, 1.0)
                    : 0.0;
                final previewMs =
                    _isDragging ? _dragPosition : _hoverProgressPosition;
                final absPreviewMs = previewMs + streamOffsetMs;
                final thumbSize = isActive ? 14.0 : 11.0;

                return MouseRegion(
                  onHover: (event) {
                    if (_isDragging || maxMs <= 0) return;
                    setState(() {
                      _showProgressHover = true;
                      _hoverProgressPosition = progressBarStreamPositionFromDx(
                        event.localPosition.dx,
                        totalWidth,
                      );
                    });
                  },
                  onExit: (_) {
                    if (_isDragging) return;
                    setState(() => _showProgressHover = false);
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      if (maxMs <= 0) return;
                      final targetPosition = Duration(
                        milliseconds: progressBarStreamPositionFromDx(
                          details.localPosition.dx,
                          totalWidth,
                        ).toInt(),
                      );
                      unawaited(_seekToStreamPosition(targetPosition));
                      _startHideTimer();
                    },
                    onHorizontalDragStart: (details) {
                      _hideTimer?.cancel();
                      final dragPosition = progressBarStreamPositionFromDx(
                        details.localPosition.dx,
                        totalWidth,
                      );
                      setState(() {
                        _isDragging = true;
                        _showProgressHover = true;
                        _dragPosition = dragPosition;
                        _hoverProgressPosition = dragPosition;
                      });
                    },
                    onHorizontalDragUpdate: (details) {
                      if (maxMs <= 0) return;
                      final dragPosition = progressBarStreamPositionFromDx(
                        details.localPosition.dx,
                        totalWidth,
                      );
                      setState(() {
                        _dragPosition = dragPosition;
                        _hoverProgressPosition = dragPosition;
                      });
                    },
                    onHorizontalDragEnd: (details) {
                      final targetPosition =
                          Duration(milliseconds: _dragPosition.toInt());

                      setState(() {
                        _isDragging = false;
                        _showProgressHover = false;
                      });

                      unawaited(_seekToStreamPosition(targetPosition));
                      _startHideTimer();
                    },
                    child: SizedBox(
                      height: 36,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        clipBehavior: Clip.none,
                        children: [
                          if (_showProgressHover && absMaxMs > 0)
                            Positioned(
                              left: (((absPreviewMs / absMaxMs) * totalWidth) -
                                      30)
                                  .clamp(
                                0.0,
                                (totalWidth - 60).clamp(0.0, double.infinity),
                              ),
                              bottom: 28,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _hudSurface.withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.14),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    _formatDuration(
                                      _request.absolutePositionFor(
                                        Duration(
                                          milliseconds: previewMs.toInt(),
                                        ),
                                      ),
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
                          AnimatedContainer(
                            duration: DesignSystem.motion(context),
                            curve: DesignSystem.easeOutQuart,
                            height: isActive ? 5.5 : 4.0,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(
                                DesignSystem.radiusFull,
                              ),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: progress,
                            child: AnimatedContainer(
                              duration: DesignSystem.motion(context),
                              curve: DesignSystem.easeOutQuart,
                              height: isActive ? 5.5 : 4.0,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [_hudRoseFill, _hudRoseAccent],
                                ),
                                borderRadius: BorderRadius.circular(
                                  DesignSystem.radiusFull,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: ((progress * totalWidth) - (thumbSize / 2))
                                .clamp(
                              -(thumbSize / 2),
                              totalWidth - (thumbSize / 2),
                            ),
                            child: AnimatedContainer(
                              duration: DesignSystem.motion(context),
                              curve: DesignSystem.easeOutQuart,
                              width: thumbSize,
                              height: thumbSize,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: isActive
                                        ? _hudRoseFill.withValues(alpha: 0.45)
                                        : Colors.black.withValues(alpha: 0.35),
                                    blurRadius: isActive ? 8 : 4,
                                    spreadRadius: isActive ? 2 : 0,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 12),
          Text(
            _formatDuration(_request.absoluteDurationFor(duration)),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.68),
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final showVolumeSlider = isDesktop && viewportWidth >= 520;
    final isPlaying = _controller?.value.isPlaying == true;
    final showPlaylistNav =
        _request.hasPlaylist && widget.onSelectPlaylistIndex != null;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Row(
          children: [
            if (showPlaylistNav)
              _buildHudIconButton(
                tooltip: '上一集 ([)',
                icon: Icons.skip_previous_rounded,
                iconSize: 22,
                onPressed: _request.hasPreviousEpisode
                    ? () => widget.onSelectPlaylistIndex!(
                          _request.effectivePlaylistIndex - 1,
                        )
                    : null,
              ),
            _buildHudIconButton(
              key: const ValueKey('mdk-bottom-play-pause'),
              tooltip: isPlaying ? '暂停 (Space)' : '播放 (Space)',
              icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              iconSize: 24,
              onPressed: _togglePlayPause,
            ),
            if (showPlaylistNav)
              _buildHudIconButton(
                tooltip: '下一集 (])',
                icon: Icons.skip_next_rounded,
                iconSize: 22,
                onPressed: _request.hasNextEpisode
                    ? () => widget.onSelectPlaylistIndex!(
                          _request.effectivePlaylistIndex + 1,
                        )
                    : null,
              ),
            if (isDesktop) ...[
              _buildHudIconButton(
                tooltip: _volume <= 0.001 ? '取消静音 (M)' : '静音 (M)',
                icon: _volume <= 0.001
                    ? Icons.volume_off_rounded
                    : (_volume < 0.5
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded),
                iconSize: 20,
                onPressed: _toggleMute,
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
                      inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                      thumbColor: Colors.white,
                      overlayColor: _hudRoseFill.withValues(alpha: 0.22),
                    ),
                    child: Slider(
                      value: _volume.clamp(0.0, 1.0),
                      onChanged: (v) => _setVolumeLevel(v, showIndicator: false),
                    ),
                  ),
                ),
            ],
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
                              '选集 (${_request.effectivePlaylistIndex + 1}/${_request.playlist!.length})',
                          icon: Icons.playlist_play_rounded,
                          tabular: true,
                          onPressed: _showPlaylistMenu,
                        ),
                        const SizedBox(width: 2),
                      ],
                      if (_audioTracks.isNotEmpty) ...[
                        _buildHudChipButton(
                          label: '音轨',
                          onPressed: _showAudioTrackMenu,
                        ),
                        const SizedBox(width: 2),
                      ],
                      _buildHudChipButton(
                        label: '字幕',
                        active: _selectedTextTrack != -1,
                        onPressed: _showSubtitleMenu,
                      ),
                      const SizedBox(width: 2),
                      // 弹幕开关与设置按钮分离，桌面与触控端都可直接发现
                      ListenableBuilder(
                        listenable: _danmakuController,
                        builder: (context, _) {
                          final enabled = _danmakuController.config.enabled;
                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildHudChipButton(
                                label: '弹幕',
                                icon: enabled
                                    ? Icons.chat_bubble_rounded
                                    : Icons.chat_bubble_outline_rounded,
                                active: enabled,
                                onPressed: () {
                                  _danmakuController.toggleEnabled();
                                  _startHideTimer();
                                },
                              ),
                              _buildHudIconButton(
                                tooltip: '弹幕设置',
                                icon: Icons.tune_rounded,
                                iconSize: 18,
                                color: Colors.white70,
                                onPressed: _openDanmakuSettingsDialog,
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(width: 2),
                      _buildHudChipButton(
                        label: _getAspectRatioLabel(),
                        onPressed: _showAspectRatioMenu,
                      ),
                      const SizedBox(width: 2),
                      _buildHudChipButton(
                        label: '${_playbackSpeed}x',
                        tabular: true,
                        active: _playbackSpeed != 1.0,
                        onPressed: _showSpeedMenu,
                      ),
                      if (isDesktop) ...[
                        const SizedBox(width: 4),
                        _buildHudIconButton(
                          tooltip: _isFullScreen ? '退出全屏 (F)' : '全屏 (F)',
                          icon: _isFullScreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          iconSize: 21,
                          onPressed: () => unawaited(_toggleFullScreen()),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSheetContainer(
    BuildContext sheetContext,
    String title,
    Widget menuContent, {
    String? badge,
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
                    Flexible(child: menuContent),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickLocalSubtitleFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['srt', 'vtt', 'ass', 'ssa'],
      );
      final path =
          result != null && result.files.isNotEmpty ? result.files.first.path : null;
      if (path == null || path.isEmpty || !mounted) return;
      final fileName = path.split(Platform.pathSeparator).last;
      final existingIndex = _textTracks.indexWhere((t) => t['url'] == path);
      late final Map<String, dynamic> track;
      if (existingIndex >= 0) {
        track = _textTracks[existingIndex];
      } else {
        track = {
          'index': _textTracks.length,
          'title': fileName,
          'language': 'local',
          'url': path,
          'is_internal': false,
        };
        setState(() {
          _textTracks.add(track);
        });
      }
      await _selectTextTrack(track);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('打开本地字幕失败: $e')),
        );
      }
    }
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

  Widget _buildMediaInfoOverlay() {
    final size = _controller?.value.size ?? Size.zero;
    String vCodec = _request.profile.videoCodec ?? '未知';
    String aCodec = _request.profile.audioCodec ?? '未知';
    String fpsStr = '';
    try {
      final info = _controller?.getMediaInfo();
      if (info?.video != null && info!.video!.isNotEmpty) {
        final v = info.video!.first;
        vCodec = v.codec.codec.toUpperCase();
        if (v.codec.frameRate > 0) {
          fpsStr = '${v.codec.frameRate.toStringAsFixed(2)} fps';
        }
      }
      if (info?.audio != null && info!.audio!.isNotEmpty) {
        final aIdx = _selectedAudioTrack.clamp(0, info.audio!.length - 1);
        final a = info.audio![aIdx];
        aCodec = '${a.codec.codec.toUpperCase()} (${a.codec.channels}ch)';
      }
    } catch (_) {}

    final hwEnabled = PlayerConfig().hardwareDecodeEnabled;
    final subOffsetSec = (_subtitleDelayMs / 1000.0).toStringAsFixed(1);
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
                              'MDK',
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
                        '${size.width.toInt()}×${size.height.toInt()}${fpsStr.isNotEmpty ? " @ $fpsStr" : ""}',
                      ),
                      _buildDiagnosticInfoRow(
                        '视频编码',
                        '$vCodec (${hwEnabled ? "硬解优先" : "软解"})',
                      ),
                      _buildDiagnosticInfoRow('音频编码', aCodec),
                      _buildDiagnosticInfoRow(
                        '网络速率',
                        '$_networkSpeed${_isMultiThreadProxied ? ' · 多线程加速' : ''}',
                        valueColor: _hudEmeraldSoft,
                      ),
                      if (_subtitleDelayMs != 0)
                        _buildDiagnosticInfoRow(
                          '字幕偏移',
                          '${_subtitleDelayMs > 0 ? "+" : ""}${subOffsetSec}s',
                        ),
                      if (PlayerConfig().hasActiveAudioFilters)
                        _buildDiagnosticInfoRow(
                          '音频增强',
                          '已启用',
                          valueColor: _hudEmeraldSoft,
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

  void _showPlaylistMenu() {
    final items = _request.playlist;
    if (items == null || items.isEmpty || widget.onSelectPlaylistIndex == null) {
      return;
    }
    _hideTimer?.cancel();
    final activeIdx = _request.effectivePlaylistIndex;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) {
        return _buildBottomSheetContainer(
          sheetContext,
          '选集',
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.58,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: items.length,
              itemBuilder: (_, idx) {
                final ep = items[idx];
                return _buildActionItem(
                  ep.title,
                  idx,
                  activeIdx,
                  () {
                    Navigator.pop(sheetContext);
                    if (idx != activeIdx) {
                      widget.onSelectPlaylistIndex!(idx);
                    }
                  },
                  leadingIndex: '${idx + 1}',
                );
              },
            ),
          ),
          badge: '${activeIdx + 1}/${items.length}',
        );
      },
    ).then((_) => _startHideTimer());
  }

  void _showAudioTrackMenu() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) {
        return _buildBottomSheetContainer(
          sheetContext,
          '音轨选择',
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.52,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                if (_audioTracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '当前媒体未检测到可切换的多音轨',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 14,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._audioTracks.map((track) {
                    final idx = track['index'] as int;
                    final title = track['title']?.toString() ?? '音轨 ${idx + 1}';
                    return _buildActionItem(
                      title,
                      idx,
                      _selectedAudioTrack,
                      () {
                        Navigator.pop(sheetContext);
                        if (idx != _selectedAudioTrack) {
                          _selectAudioTrack(idx);
                        }
                      },
                    );
                  }),
              ],
            ),
          ),
          badge: _audioTracks.isNotEmpty ? '${_audioTracks.length}' : null,
        );
      },
    ).then((_) => _startHideTimer());
  }

  Widget _buildSubtitleDelayPill(String label, VoidCallback onTap) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        hoverColor: Colors.white.withValues(alpha: 0.12),
        focusColor: Colors.white.withValues(alpha: 0.18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.11),
              width: 0.8,
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }

  void _showSubtitleMenu() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final delaySec = (_subtitleDelayMs / 1000.0).toStringAsFixed(1);
            return _buildBottomSheetContainer(
              sheetContext,
              '字幕选择与同步',
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.62,
                ),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.09),
                            width: 0.8,
                          ),
                        ),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Text(
                              '时间轴偏移',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.76),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _buildSubtitleDelayPill('-0.5s', () {
                                  _adjustSubtitleDelay(-500);
                                  setSheetState(() {});
                                }),
                                _buildSubtitleDelayPill('-0.1s', () {
                                  _adjustSubtitleDelay(-100);
                                  setSheetState(() {});
                                }),
                                Material(
                                  type: MaterialType.transparency,
                                  child: InkWell(
                                    onTap: () {
                                      _adjustSubtitleDelay(0, reset: true);
                                      setSheetState(() {});
                                    },
                                    borderRadius: BorderRadius.circular(
                                      DesignSystem.radiusFull,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _subtitleDelayMs != 0
                                            ? _hudRoseFill.withValues(
                                                alpha: 0.18,
                                              )
                                            : _hudEmerald.withValues(
                                                alpha: 0.14,
                                              ),
                                        borderRadius: BorderRadius.circular(
                                          DesignSystem.radiusFull,
                                        ),
                                        border: Border.all(
                                          color: _subtitleDelayMs != 0
                                              ? _hudRoseAccent.withValues(
                                                  alpha: 0.38,
                                                )
                                              : _hudEmerald.withValues(
                                                  alpha: 0.30,
                                                ),
                                          width: 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        '${_subtitleDelayMs > 0 ? "+" : ""}${delaySec}s',
                                        style: TextStyle(
                                          color: _subtitleDelayMs != 0
                                              ? _hudRoseAccent
                                              : _hudEmeraldSoft,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                _buildSubtitleDelayPill('+0.1s', () {
                                  _adjustSubtitleDelay(100);
                                  setSheetState(() {});
                                }),
                                _buildSubtitleDelayPill('+0.5s', () {
                                  _adjustSubtitleDelay(500);
                                  setSheetState(() {});
                                }),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    _buildActionItem('关闭字幕', -1, _selectedTextTrack, () {
                      Navigator.pop(sheetContext);
                      if (_selectedTextTrack == -1 &&
                          _externalCaptions.isEmpty &&
                          !_hasMdkExternalSubtitle) {
                        return;
                      }
                      Future.microtask(() => _selectTextTrack(null));
                    }),
                    ..._textTracks.map((track) {
                      final index = track['index'] as int;
                      final isInternal = track['is_internal'] == true;
                      final title = track['title'] ?? '未知语言';
                      final displayTitle =
                          isInternal ? '$title (内置)' : '$title (外挂)';
                      return _buildActionItem(
                        displayTitle,
                        index,
                        _selectedTextTrack,
                        () {
                          Navigator.pop(sheetContext);
                          if (_selectedTextTrack == index) return;
                          Future.microtask(() => _selectTextTrack(track));
                        },
                      );
                    }),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Divider(
                        height: 1,
                        thickness: 0.8,
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          hoverColor: Colors.white.withValues(alpha: 0.06),
                          focusColor: Colors.white.withValues(alpha: 0.10),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            unawaited(_pickLocalSubtitleFile());
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.subtitles_outlined,
                                  color: Colors.white.withValues(alpha: 0.72),
                                  size: 19,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    '加载本地外挂字幕 (.srt / .vtt / .ass)...',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.90),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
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
              badge: _textTracks.isNotEmpty ? '${_textTracks.length}' : null,
            );
          },
        );
      },
    ).then((_) => _startHideTimer());
  }

  void _showAspectRatioMenu() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) {
        return _buildBottomSheetContainer(
          sheetContext,
          '画面比例',
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.65,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _buildActionItem('适应 (Fit)', 'fit', _aspectRatio,
                    () => _changeAspectRatio('fit')),
                _buildActionItem('填充裁剪 (Fill)', 'fill', _aspectRatio,
                    () => _changeAspectRatio('fill')),
                _buildActionItem('拉伸满屏 (Stretch)', 'stretch', _aspectRatio,
                    () => _changeAspectRatio('stretch')),
                _buildActionItem('强制 16:9', '16:9', _aspectRatio,
                    () => _changeAspectRatio('16:9')),
                _buildActionItem('强制 4:3', '4:3', _aspectRatio,
                    () => _changeAspectRatio('4:3')),
              ],
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  void _showSpeedMenu() {
    _hideTimer?.cancel();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) {
        return _buildBottomSheetContainer(
          sheetContext,
          '播放速度',
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.65,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _buildActionItem(
                  '0.5x',
                  0.5,
                  _playbackSpeed,
                  () => _changeSpeed(0.5),
                  tabularText: true,
                ),
                _buildActionItem(
                  '0.75x',
                  0.75,
                  _playbackSpeed,
                  () => _changeSpeed(0.75),
                  tabularText: true,
                ),
                _buildActionItem(
                  '1.0x (正常)',
                  1.0,
                  _playbackSpeed,
                  () => _changeSpeed(1.0),
                  tabularText: true,
                ),
                _buildActionItem(
                  '1.25x',
                  1.25,
                  _playbackSpeed,
                  () => _changeSpeed(1.25),
                  tabularText: true,
                ),
                _buildActionItem(
                  '1.5x',
                  1.5,
                  _playbackSpeed,
                  () => _changeSpeed(1.5),
                  tabularText: true,
                ),
                _buildActionItem(
                  '2.0x',
                  2.0,
                  _playbackSpeed,
                  () => _changeSpeed(2.0),
                  tabularText: true,
                ),
                _buildActionItem(
                  '3.0x',
                  3.0,
                  _playbackSpeed,
                  () => _changeSpeed(3.0),
                  tabularText: true,
                ),
              ],
            ),
          ),
        );
      },
    ).then((_) => _startHideTimer());
  }

  Widget _buildActionItem<T>(
    String title,
    T value,
    T groupValue,
    VoidCallback onTap, {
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

  Widget _buildBrightnessIndicator() {
    return Center(
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: _hudSurface.withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.brightness_6_rounded,
                color: Colors.white,
                size: 30,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 110,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value: _brightness,
                    backgroundColor: Colors.white.withValues(alpha: 0.20),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(_hudRoseFill),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${(_brightness * 100).toInt()}%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeIndicator() {
    return Center(
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: _hudSurface.withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _volume == 0
                    ? Icons.volume_off_rounded
                    : (_volume < 0.5
                        ? Icons.volume_down_rounded
                        : Icons.volume_up_rounded),
                color: Colors.white,
                size: 30,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: 110,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value: _volume,
                    backgroundColor: Colors.white.withValues(alpha: 0.20),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(_hudRoseFill),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${(_volume * 100).toInt()}%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeekIndicator() {
    return Center(
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          decoration: BoxDecoration(
            color: _hudSurface.withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 0.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fast_forward_rounded,
                color: _hudRoseAccent,
                size: 28,
              ),
              const SizedBox(height: 8),
              Text(
                _seekIndicatorText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBufferingIndicator() {
    return IgnorePointer(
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
            color: Colors.white,
            strokeWidth: 2.5,
          ),
        ),
      ),
    );
  }
}
