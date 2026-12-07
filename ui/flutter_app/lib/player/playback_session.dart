import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'playback_request.dart';
import 'player_utils.dart';

typedef LoadPlaybackPosition = Future<Duration?> Function(String? itemId);
typedef SavePlaybackPosition = Future<void> Function(String? itemId, Duration position, Duration duration);

class PlaybackSessionValue {
  final Duration position;
  final Duration duration;
  final bool isPaused;
  final double volume;
  final double playbackRate;

  const PlaybackSessionValue({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isPaused = false,
    this.volume = 1,
    this.playbackRate = 1,
  });
}

/// 一个逻辑播放会话跨 AVPlayer→MDK 复用同一个 PlaySessionId。
/// 所有位置均为整片时间轴；引擎的相对流位置必须先经 PlaybackRequest 转换。
/// HTTP 上报有序且有超时，但绝不挡住播放器 pause/dispose。
class PlaybackSession {
  final PlaybackRequest request;
  final String playSessionId;
  final ValueNotifier<PlaybackSessionValue> state;
  final http.Client _client;
  final bool _ownsClient;
  final LoadPlaybackPosition _loadPosition;
  final SavePlaybackPosition _savePosition;
  final Duration reportInterval;
  final Duration reportTimeout;
  Timer? _timer;
  Future<void> _queue = Future.value();
  Future<void>? _stopFuture;
  bool _started = false;
  bool _stopped = false;
  bool _progressQueued = false;
  static int _serial = 0;

  PlaybackSession({
    required this.request,
    http.Client? client,
    String? playSessionId,
    LoadPlaybackPosition? loadPosition,
    SavePlaybackPosition? savePosition,
    this.reportInterval = const Duration(seconds: 10),
    this.reportTimeout = const Duration(seconds: 5),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _loadPosition = loadPosition ?? PlayerUtils.loadSavedPosition,
       _savePosition = savePosition ?? PlayerUtils.savePlayPosition,
       playSessionId = playSessionId ?? _query(request.url, 'playsessionid') ?? 'bova_${DateTime.now().microsecondsSinceEpoch}_${_serial++}',
       state = ValueNotifier(PlaybackSessionValue(
         position: request.initialAbsolutePosition,
         isPaused: !request.autoplay,
         volume: request.volume,
         playbackRate: request.playbackRate,
       ));

  PlaybackSessionValue get value => state.value;
  bool get hasStarted => _started;
  bool get hasStopped => _stopped;
  Future<void> get pendingReports => _queue;

  Future<Duration?> loadSavedPosition() => _loadPosition(request.itemId);

  void update({required Duration position, required Duration duration, required bool isPaused, double? volume, double? playbackRate}) {
    if (_stopped) return;
    state.value = PlaybackSessionValue(
      position: position < Duration.zero ? Duration.zero : position,
      duration: duration,
      isPaused: isPaused,
      volume: volume ?? value.volume,
      playbackRate: playbackRate ?? value.playbackRate,
    );
  }

  void updateStream(PlaybackRequest source, {required Duration position, required Duration duration, required bool isPaused, double? volume, double? playbackRate}) {
    update(
      position: source.absolutePositionFor(position),
      duration: source.absoluteDurationFor(duration),
      isPaused: isPaused, volume: volume, playbackRate: playbackRate,
    );
  }

  Future<void> start() {
    if (_started || _stopped) return _queue;
    _started = true;
    final initial = value;
    _timer = Timer.periodic(reportInterval, (_) {
      unawaited(savePosition());
      unawaited(reportProgress());
    });
    return _enqueue('Playing', _body(initial));
  }

  Future<void> reportProgress() {
    if (!_started || _stopped || _progressQueued) return _queue;
    _progressQueued = true;
    return _enqueue('Playing/Progress', _body(value)).whenComplete(() => _progressQueued = false);
  }

  Future<void> savePosition() async {
    final snapshot = value;
    try {
      await _savePosition(request.itemId, snapshot.position, snapshot.duration);
    } catch (_) {
      // 本地持久化不可用不能阻止释放音视频资源。
    }
  }

  Future<void> stop() {
    if (_stopFuture != null) return _stopFuture!;
    _stopped = true;
    _timer?.cancel();
    final finalValue = value;
    final save = savePosition();
    final report = _started ? _enqueue('Playing/Stopped', {
      'ItemId': request.itemId,
      'PlaySessionId': playSessionId,
      if (request.userId != null) 'UserId': request.userId,
      'PositionTicks': finalValue.position.inMicroseconds * 10,
    }) : _queue;
    return _stopFuture = Future.wait([save, report]).then<void>((_) {}).whenComplete(() {
      if (_ownsClient) _client.close();
    });
  }

  Map<String, dynamic> _body(PlaybackSessionValue snapshot) => {
    'ItemId': request.itemId,
    'PlaySessionId': playSessionId,
    if (request.userId != null) 'UserId': request.userId,
    if (_query(request.url, 'mediasourceid') != null) 'MediaSourceId': _query(request.url, 'mediasourceid'),
    'CanSeek': true,
    'IsPaused': snapshot.isPaused,
    'IsMuted': snapshot.volume == 0,
    'PositionTicks': snapshot.position.inMicroseconds * 10,
    'VolumeLevel': (snapshot.volume.clamp(0, 1) * 100).round(),
    'PlaybackRate': snapshot.playbackRate,
    'PlayMethod': 'DirectPlay',
  };

  Future<void> _enqueue(String endpoint, Map<String, dynamic> body) {
    if (request.itemId == null || request.serverUrl == null || request.accessToken == null) return _queue;
    // 捕获内容而非读取后续引擎状态，确保慢网络下 start/progress/stop 顺序不倒置。
    final encoded = jsonEncode(body);
    _queue = _queue.then((_) async {
      try {
        final base = request.serverUrl!.replaceFirst(RegExp(r'/+$'), '');
        await _client.post(
          Uri.parse('$base/Sessions/$endpoint'),
          headers: {...request.effectiveHttpHeaders, 'Content-Type': 'application/json', 'X-Emby-Token': request.accessToken!},
          body: encoded,
        ).timeout(reportTimeout);
      } catch (_) {
        // 离线/鉴权失败保留本地进度；不在日志打印带凭据的 URL。
      }
    });
    return _queue;
  }

  static String? _query(String url, String name) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    for (final entry in uri.queryParameters.entries) {
      if (entry.key.toLowerCase() == name && entry.value.isNotEmpty) return entry.value;
    }
    return null;
  }
}
