import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'features/auth/presentation/providers/auth_provider.dart';
import 'player/playback_request.dart';
import 'player/playback_session.dart';
import 'player/player_config.dart';
import 'player/player_utils.dart';

/// MPV Android 播放器宿主页面
/// 负责：断点续播确认、向原生 MpvPlayerActivity 传递完整请求与播放列表、接收返回进度并持久化/回传 Emby。
class MpvAndroidPlayerPage extends StatefulWidget {
  final String url;
  final String title;
  final Map<String, String>? httpHeaders;
  final List<Map<String, String>>? subtitles;
  final String? itemId;
  final String? serverUrl;
  final String? accessToken;
  final String? userId;
  final PlaybackRequest? request;
  final PlaybackSession Function(PlaybackRequest request)? sessionFactory;

  const MpvAndroidPlayerPage({
    super.key,
    required this.url,
    required this.title,
    this.httpHeaders,
    this.subtitles,
    this.itemId,
    this.serverUrl,
    this.accessToken,
    this.userId,
    this.request,
    this.sessionFactory,
  });

  @override
  State<MpvAndroidPlayerPage> createState() => _MpvAndroidPlayerPageState();
}

class _MpvAndroidPlayerPageState extends State<MpvAndroidPlayerPage>
    with WidgetsBindingObserver {
  static const platform = MethodChannel('com.bovaplayer/mpv');

  bool _hasError = false;
  String? _errorMessage;
  bool _activityLaunched = false;
  bool _closedHandled = false;
  bool _disposing = false;
  Future<void> _nativeEvents = Future.value();
  late PlaybackRequest _effectiveRequest;
  late PlaybackSession _session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _effectiveRequest = widget.request ??
        PlaybackRequest(
          url: widget.url,
          title: widget.title,
          httpHeaders: widget.httpHeaders,
          subtitles: widget.subtitles,
          itemId: widget.itemId,
          serverUrl: widget.serverUrl,
          accessToken: widget.accessToken,
          userId: widget.userId,
        );
    _session = _createSession();
    platform.setMethodCallHandler(_handleNativeCallback);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _prepareAndLaunch();
    });
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    platform.setMethodCallHandler(null);
    unawaited(_nativeEvents.whenComplete(() => _session.stop()));
    unawaited(platform.invokeMethod<void>('dispose').catchError((Object _) {}));
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  PlaybackSession _createSession() =>
      widget.sessionFactory?.call(_effectiveRequest) ??
      PlaybackSession(request: _effectiveRequest);

  Future<void> _handleNativeCallback(MethodCall call) {
    return _nativeEvents = _nativeEvents.then((_) async {
      if (_disposing || _closedHandled) return;
      final args = call.arguments is Map ? call.arguments as Map : const {};
      if (call.method == 'onMpvProgress' ||
          call.method == 'onMpvReady' ||
          call.method == 'onMpvEpisodeChanged') {
        await _applyNativeSnapshot(args);
      } else if (call.method == 'onMpvClosed') {
        await _finalizeSession(args);
        if (mounted) Navigator.of(context).maybePop();
      }
    }).catchError((Object error) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = '播放状态同步失败';
        });
      }
    });
  }

  Future<void> _applyNativeSnapshot(Map args) async {
    final playlistIndex = (args['playlistIndex'] as num?)?.toInt() ?? -1;
    if (playlistIndex >= 0 &&
        _effectiveRequest.playlist != null &&
        playlistIndex < _effectiveRequest.playlist!.length &&
        playlistIndex != _effectiveRequest.effectivePlaylistIndex) {
      await _session.stop();
      if (_disposing) return;
      _effectiveRequest = _effectiveRequest.forPlaylistIndex(
        playlistIndex,
        volume: _session.value.volume,
        playbackRate: _session.value.playbackRate,
      );
      _session = _createSession();
    }

    _session.updateStream(
      _effectiveRequest,
      position: args['positionMs'] is num
          ? Duration(milliseconds: (args['positionMs'] as num).toInt())
          : _effectiveRequest.streamPositionFor(_session.value.position),
      duration: args['durationMs'] is num
          ? Duration(milliseconds: (args['durationMs'] as num).toInt())
          : _effectiveRequest.streamPositionFor(_session.value.duration),
      isPaused: args['isPaused'] as bool? ?? _session.value.isPaused,
      volume: (args['volume'] as num?)?.toDouble(),
      playbackRate: (args['playbackRate'] as num?)?.toDouble(),
    );
    if (!_disposing) unawaited(_session.start());
  }

  Future<void> _finalizeSession(Map args) async {
    if (_closedHandled) return;
    await _applyNativeSnapshot(args);
    _closedHandled = true;
    await _session.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _activityLaunched) {
      unawaited(_recoverNativeState());
    }
  }

  Future<void> _recoverNativeState() async {
    try {
      final state =
          await platform.invokeMapMethod<String, dynamic>('getPlaybackState');
      if (!mounted || _closedHandled || state == null) return;
      await _handleNativeCallback(MethodCall(
        state['isRunning'] == false ? 'onMpvClosed' : 'onMpvProgress',
        state,
      ));
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _prepareAndLaunch() async {
    try {
      if (!_effectiveRequest.hasExplicitStart) {
        final saved = await _session.loadSavedPosition();
        if (!mounted) return;
        if (saved != null && saved > const Duration(seconds: 5)) {
          final resume = await PlayerUtils.showResumeDialog(context, saved);
          if (!mounted) return;
          _effectiveRequest = _effectiveRequest.continueAt(
            resume == true ? saved : Duration.zero,
          );
        }
      }

      final subtitlesList = _effectiveRequest.subtitles?.map((sub) {
        return {
          'title': sub['title'] ?? '',
          'url': sub['url'] ?? '',
          'language': sub['language'] ?? '',
        };
      }).toList();

      final authProvider = Provider.of<AuthProvider?>(context, listen: false);
      final isPro = authProvider?.user?.isPro ?? false;

      final config = PlayerConfig();
      final params = <String, dynamic>{
        'url': _effectiveRequest.url,
        'title': _effectiveRequest.title,
        'httpHeaders': _effectiveRequest.effectiveHttpHeaders,
        'subtitles': subtitlesList,
        'startPositionMs':
            _effectiveRequest.initialStreamPosition.inMilliseconds,
        'hardwareDecode': config.hardwareDecodeEnabled,
        'audioFilter': config.buildMpvAudioFilter(),
        'audioChannels': config.mpvAudioChannelsOption,
        'isPro': isPro,
        if (_effectiveRequest.itemId != null &&
            _effectiveRequest.itemId!.isNotEmpty)
          'itemId': _effectiveRequest.itemId,
        if (_effectiveRequest.serverUrl != null &&
            _effectiveRequest.serverUrl!.isNotEmpty)
          'serverUrl': _effectiveRequest.serverUrl,
        if (_effectiveRequest.accessToken != null &&
            _effectiveRequest.accessToken!.isNotEmpty)
          'accessToken': _effectiveRequest.accessToken,
        if (_effectiveRequest.userId != null &&
            _effectiveRequest.userId!.isNotEmpty)
          'userId': _effectiveRequest.userId,
        if (_effectiveRequest.playlist != null &&
            _effectiveRequest.playlist!.isNotEmpty) ...{
          'playlist': _effectiveRequest.playlist!
              .asMap()
              .entries
              .map((entry) => {
                    ...entry.value.toJson(),
                    'httpHeaders': _effectiveRequest
                        .forPlaylistIndex(entry.key)
                        .effectiveHttpHeaders,
                  })
              .toList(),
          'playlistIndex': _effectiveRequest.effectivePlaylistIndex,
        },
      };

      await platform.invokeMethod('initialize', params);

      if (mounted && !_closedHandled) {
        _session.update(
          position: _effectiveRequest.initialAbsolutePosition,
          duration: _session.value.duration,
          isPaused: !_effectiveRequest.autoplay,
          volume: _effectiveRequest.volume,
          playbackRate: _effectiveRequest.playbackRate,
        );
        unawaited(_session.start());
        setState(() {
          _activityLaunched = true;
        });
      }
    } catch (e) {
      await _session.stop();
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = 'MPV 启动失败: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (_hasError)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.8),
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline,
                          color: Colors.red, size: 64),
                      const SizedBox(height: 24),
                      const Text(
                        'MPV 播放失败',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      const SizedBox(height: 32),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(
                          '返回',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (!_hasError)
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.9,
                    colors: [Color(0xFF1a1a2e), Colors.black],
                  ),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 56,
                        height: 56,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Color(0xFF7C3AED),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.memory,
                                color: Color(0xFF7C3AED), size: 14),
                            SizedBox(width: 6),
                            Text(
                              'MPV Engine',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '正在加载…',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.4),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
