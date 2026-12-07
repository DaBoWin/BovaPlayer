import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:crypto/crypto.dart';
import 'package:window_manager/window_manager.dart';

import 'mdk_player_page.dart';
import 'mpv_android_player_page.dart';
import 'native_av_player_page.dart';
import 'player/playback_coordinator.dart';
import 'player/playback_request.dart';
import 'player/playback_router.dart';
import 'player/playback_session.dart';
import 'player/player_utils.dart';

typedef FallbackPlayerBuilder = Widget Function(BuildContext context, PlaybackRequest request, PlaybackSession session);

/// 桌面普通页和独立窗口都经过同一协调器；移动端保持现有播放器能力。
class UnifiedPlayerPage extends StatelessWidget {
  final String url;
  final String title;
  final Map<String, String>? httpHeaders;
  final List<Map<String, String>>? subtitles;
  final String? itemId;
  final String? serverUrl;
  final String? accessToken;
  final String? userId;
  final Duration? startPosition;
  final int? startTimeTicks;
  final Duration? resumePosition;
  final Duration? streamOffset;
  final int? bandwidthBps;
  final bool isSubWindow;
  final PlaybackProfile profile;
  final bool autoplay;
  final double volume;
  final double playbackRate;
  final List<PlaybackPlaylistItem>? playlist;
  final int? playlistIndex;
  final bool showMetrics;

  /// 可注入真实/模拟控制器和后备播放器，便于宿主诊断、嵌入及无硬件 widget 测试。
  final PlaybackCoordinator? coordinator;
  final ValueChanged<PlaybackCoordinator>? onCoordinatorCreated;
  final FallbackPlayerBuilder? fallbackBuilder;
  final String? platform;
  final bool? nativeAvailable;

  const UnifiedPlayerPage({
    super.key, required this.url, required this.title, this.httpHeaders, this.subtitles,
    this.itemId, this.serverUrl, this.accessToken, this.userId,
    this.startPosition, this.startTimeTicks, this.resumePosition, this.streamOffset, this.bandwidthBps,
    this.isSubWindow = false, this.profile = const PlaybackProfile(),
    this.autoplay = true, this.volume = 1, this.playbackRate = 1,
    this.playlist, this.playlistIndex, this.showMetrics = false,
    this.coordinator, this.onCoordinatorCreated, this.fallbackBuilder, this.platform, this.nativeAvailable,
  });

  PlaybackRequest get playbackRequest => PlaybackRequest(
    url: url, title: title, httpHeaders: httpHeaders, subtitles: subtitles,
    itemId: itemId, serverUrl: serverUrl, accessToken: accessToken, userId: userId,
    startPosition: startPosition, startTimeTicks: startTimeTicks, resumePosition: resumePosition,
    streamOffset: streamOffset, bandwidthBps: bandwidthBps, isSubWindow: isSubWindow,
    profile: profile, autoplay: autoplay, volume: volume, playbackRate: playbackRate,
    playlist: playlist, playlistIndex: playlistIndex,
  );

  @override
  Widget build(BuildContext context) {
    final os = platform ?? Platform.operatingSystem;
    if (os == 'android' && coordinator == null) {
      return MpvAndroidPlayerPage(
        url: url, title: title, httpHeaders: httpHeaders, subtitles: subtitles,
        itemId: itemId, serverUrl: serverUrl, accessToken: accessToken, userId: userId,
        request: playbackRequest,
      );
    }
    final request = coordinator?.originalRequest ?? playbackRequest;
    return _CoordinatedPlayerHost(
      key: coordinator == null ? ValueKey(sha256.convert(utf8.encode(jsonEncode(request.toJson()))).toString()) : ObjectKey(coordinator),
      request: request, coordinator: coordinator, platform: os, nativeAvailable: nativeAvailable,
      onCoordinatorCreated: onCoordinatorCreated, fallbackBuilder: fallbackBuilder, showMetrics: showMetrics,
    );
  }
}

class _CoordinatedPlayerHost extends StatefulWidget {
  final PlaybackRequest request;
  final PlaybackCoordinator? coordinator;
  final String platform;
  final bool? nativeAvailable;
  final ValueChanged<PlaybackCoordinator>? onCoordinatorCreated;
  final FallbackPlayerBuilder? fallbackBuilder;
  final bool showMetrics;

  const _CoordinatedPlayerHost({super.key, required this.request, this.coordinator,
    required this.platform, this.nativeAvailable, this.onCoordinatorCreated, this.fallbackBuilder,
    required this.showMetrics});

  @override
  State<_CoordinatedPlayerHost> createState() => _CoordinatedPlayerHostState();
}

class _CoordinatedPlayerHostState extends State<_CoordinatedPlayerHost> with WindowListener {
  late PlaybackCoordinator _coordinator;
  GlobalKey<MdkPlayerPageState> _mdkKey = GlobalKey<MdkPlayerPageState>();
  bool _exiting = false;
  bool _switchingEpisode = false;
  bool get _ownsWindow =>
      widget.request.isSubWindow &&
      (widget.platform == 'macos' || widget.platform == 'windows');

  @override
  void initState() {
    super.initState();
    _coordinator = widget.coordinator ?? PlaybackCoordinator(
      request: widget.request, platform: widget.platform, nativeAvailable: widget.nativeAvailable);
    widget.onCoordinatorCreated?.call(_coordinator);
    if (_ownsWindow) {
      windowManager.addListener(this);
      unawaited(_setPreventClose(true));
    }
    // 对话框/首次路由在 frame 后启动，避免 initState 修改 Navigator 和父级树。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startCoordinator(_coordinator);
    });
  }

  void _startCoordinator(PlaybackCoordinator coordinator) {
    unawaited(coordinator.start(confirmResume: (position) async {
      if (!mounted) return false;
      return await PlayerUtils.showResumeDialog(context, position) == true;
    }));
  }

  Future<void> _selectPlaylistIndex(int index) async {
    if (_exiting || _switchingEpisode) return;
    final currentRequest = _coordinator.value.request;
    final items = currentRequest.playlist;
    if (items == null || index < 0 || index >= items.length) return;
    if (index == currentRequest.effectivePlaylistIndex) return;
    _switchingEpisode = true;
    try {
      final snap = _coordinator.session.value;
      final nextRequest = currentRequest.forPlaylistIndex(
        index,
        volume: snap.volume,
        playbackRate: snap.playbackRate,
      );
      await _mdkKey.currentState?.shutdown();
      await _coordinator.close();
      if (!mounted || _exiting) return;
      if (_ownsWindow) {
        try {
          await windowManager.setTitle(nextRequest.title);
        } catch (_) {}
      }
      final nextCoordinator = PlaybackCoordinator(
        request: nextRequest,
        platform: widget.platform,
        nativeAvailable: widget.nativeAvailable,
      );
      widget.onCoordinatorCreated?.call(nextCoordinator);
      setState(() {
        _mdkKey = GlobalKey<MdkPlayerPageState>();
        _coordinator = nextCoordinator;
      });
      _startCoordinator(nextCoordinator);
    } finally {
      _switchingEpisode = false;
    }
  }

  Future<void> _setPreventClose(bool prevent) async {
    try {
      await windowManager.setPreventClose(prevent);
    } catch (_) {
      // 通道不可用的嵌入/测试宿主仍然允许走普通页面退出。
    }
  }

  Future<void> _exit() async {
    if (_exiting) return;
    _exiting = true;
    await _mdkKey.currentState?.shutdown();
    await _coordinator.close();
    if (_ownsWindow) {
      await _setPreventClose(false);
      await windowManager.close();
    } else if (mounted) {
      await Navigator.of(context).maybePop();
    }
  }

  @override
  void onWindowClose() => unawaited(_exit());

  @override
  void dispose() {
    if (_ownsWindow) {
      windowManager.removeListener(this);
      // 下一个 payload 可能已接管同一窗口；它会设置自己的 preventClose。
      // 不异步写回 false，以免覆盖新页面刚启用的退出拦截。
    }
    unawaited(_coordinator.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_ownsWindow,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) {
        unawaited(_mdkKey.currentState?.shutdown() ?? Future<void>.value());
        unawaited(_coordinator.close());
      } else if (_ownsWindow) {
        unawaited(_exit());
      }
    },
    child: ValueListenableBuilder<CoordinatedPlaybackValue>(
      valueListenable: _coordinator.state,
      builder: (context, state, _) {
        switch (state.phase) {
          case CoordinatedPlaybackPhase.native:
            return NativeAvPlayerPage(
              request: state.request, controller: _coordinator.nativeController!,
              onFallbackRequested: _coordinator.switchToMdk, onExit: _exit,
              onSelectPlaylistIndex: state.request.hasPlaylist ? (i) => unawaited(_selectPlaylistIndex(i)) : null,
              routeReason: state.decision?.reason, showMetrics: widget.showMetrics,
            );
          case CoordinatedPlaybackPhase.mdk:
            if (widget.fallbackBuilder != null) return widget.fallbackBuilder!(context, state.request, _coordinator.session);
            final request = state.request;
            return MdkPlayerPage(
              key: _mdkKey,
              url: request.url, title: request.title,
              httpHeaders: request.httpHeaders, subtitles: request.subtitles,
              itemId: request.itemId, serverUrl: request.serverUrl, accessToken: request.accessToken, userId: request.userId,
              isSubWindow: request.isSubWindow, startPosition: request.startPosition, startTimeTicks: request.startTimeTicks,
              playbackRequest: request, playbackSession: _coordinator.session,
              manageWindowLifecycle: false, onExit: _exit,
              onSelectPlaylistIndex: request.hasPlaylist ? (i) => unawaited(_selectPlaylistIndex(i)) : null,
              routeReason: state.decision?.reason,
            );
          case CoordinatedPlaybackPhase.routing:
          case CoordinatedPlaybackPhase.switchingToMdk:
            return Scaffold(backgroundColor: Colors.black, body: Stack(children: [
              Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(color: Colors.white),
                const SizedBox(height: 16),
                Text(state.phase == CoordinatedPlaybackPhase.switchingToMdk ? '正在释放原生播放器并切换 MDK…' : '正在选择播放引擎…',
                  style: const TextStyle(color: Colors.white70)),
                if (state.decision != null) Padding(padding: const EdgeInsets.all(20),
                  child: Text(state.decision!.reason, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12))),
              ])),
              SafeArea(child: IconButton(tooltip: '退出播放', onPressed: _exit,
                icon: const Icon(Icons.close, color: Colors.white))),
            ]));
          case CoordinatedPlaybackPhase.closed:
            return const ColoredBox(color: Colors.black);
        }
      },
    ),
  );
}
