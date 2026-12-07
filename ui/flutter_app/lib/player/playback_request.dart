import 'playback_router.dart';

/// 剧集/同目录播放列表条目，可跨独立子窗口与 Android Intent 序列化传输。
class PlaybackPlaylistItem {
  final String url;
  final String title;
  final String? itemId;
  final Map<String, String>? httpHeaders;
  final List<Map<String, String>>? subtitles;
  final PlaybackProfile profile;

  PlaybackPlaylistItem({
    required this.url,
    required this.title,
    this.itemId,
    Map<String, String>? httpHeaders,
    List<Map<String, String>>? subtitles,
    this.profile = const PlaybackProfile(),
  })  : httpHeaders =
            httpHeaders == null ? null : Map.unmodifiable(httpHeaders),
        subtitles = subtitles == null
            ? null
            : List.unmodifiable(
                subtitles.map((s) => Map<String, String>.unmodifiable(s)));

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        if (itemId != null) 'itemId': itemId,
        if (httpHeaders != null) 'httpHeaders': httpHeaders,
        if (subtitles != null) 'subtitles': subtitles,
        'profile': profile.toJson(),
      };

  factory PlaybackPlaylistItem.fromJson(Map<String, dynamic> json) {
    Map<String, String>? strings(dynamic value) => value is Map
        ? value.map((key, v) => MapEntry(key.toString(), v.toString()))
        : null;
    final subs = json['subtitles'];
    return PlaybackPlaylistItem(
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? '',
      itemId: json['itemId'] as String?,
      httpHeaders: strings(json['httpHeaders']),
      subtitles: subs is List
          ? subs.whereType<Map>().map((e) => strings(e)!).toList()
          : null,
      profile: json['profile'] is Map
          ? PlaybackProfile.fromJson(
              Map<String, dynamic>.from(json['profile'] as Map))
          : const PlaybackProfile(),
    );
  }
}

/// 一次播放的完整、不可变输入。引擎切换只增加 resumePosition，不改写 URL、
/// 认证、字幕和原始 StartTimeTicks，避免签名 URL 失效和服务器二次定位。
class PlaybackRequest {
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
  final Duration? resumePosition;
  final Duration? streamOffset;
  final PlaybackProfile profile;
  final int? bandwidthBps;
  final bool autoplay;
  final double volume;
  final double playbackRate;
  final List<PlaybackPlaylistItem>? playlist;
  final int? playlistIndex;

  PlaybackRequest({
    required this.url,
    required this.title,
    Map<String, String>? httpHeaders,
    List<Map<String, String>>? subtitles,
    this.itemId,
    this.serverUrl,
    this.accessToken,
    this.userId,
    this.isSubWindow = false,
    this.startPosition,
    this.startTimeTicks,
    this.resumePosition,
    this.streamOffset,
    this.profile = const PlaybackProfile(),
    this.bandwidthBps,
    this.autoplay = true,
    this.volume = 1,
    this.playbackRate = 1,
    List<PlaybackPlaylistItem>? playlist,
    this.playlistIndex,
  }) : httpHeaders = httpHeaders == null ? null : Map.unmodifiable(httpHeaders),
       subtitles = subtitles == null ? null : List.unmodifiable(subtitles.map((s) => Map<String, String>.unmodifiable(s))),
       playlist = playlist == null ? null : List.unmodifiable(playlist);

  /// 显式 startTimeTicks 不等于流偏移：只有 URL 实际请求了该偏移才减掉它。
  /// 已知服务器仍返回完整时间轴时，调用方可传 streamOffset: Duration.zero。
  Duration get streamStartOffset {
    if (streamOffset != null) return _nonNegative(streamOffset!);
    final uri = Uri.tryParse(url);
    if (uri == null) return Duration.zero;
    for (final entry in uri.queryParameters.entries) {
      if (entry.key.toLowerCase() == 'starttimeticks') {
        final ticks = int.tryParse(entry.value) ?? startTimeTicks ?? 0;
        return _nonNegative(Duration(microseconds: ticks ~/ 10));
      }
    }
    return Duration.zero;
  }

  bool get hasExplicitStart => resumePosition != null || startPosition != null || streamStartOffset > Duration.zero;

  Duration get initialAbsolutePosition {
    final requested = resumePosition ?? startPosition ?? streamStartOffset;
    return requested < streamStartOffset ? streamStartOffset : _nonNegative(requested);
  }

  Duration get initialStreamPosition => streamPositionFor(initialAbsolutePosition);

  Duration streamPositionFor(Duration absolutePosition) => _nonNegative(absolutePosition - streamStartOffset);

  Duration absolutePositionFor(Duration streamPosition) => streamStartOffset + _nonNegative(streamPosition);

  /// duration == 0 表示未知/直播，不把 offset 伪装成整片时长。
  Duration absoluteDurationFor(Duration streamDuration) => streamDuration > Duration.zero ? streamStartOffset + streamDuration : Duration.zero;

  Map<String, String> get effectiveHttpHeaders {
    final headers = <String, String>{...?httpHeaders};
    final hasToken = headers.keys.any((key) => key.toLowerCase() == 'x-emby-token');
    if (accessToken?.isNotEmpty == true && !hasToken) headers['X-Emby-Token'] = accessToken!;
    return headers;
  }

  bool get hasPlaylist => playlist != null && playlist!.length > 1;

  int get effectivePlaylistIndex {
    final items = playlist;
    if (items == null || items.isEmpty) return -1;
    if (playlistIndex != null &&
        playlistIndex! >= 0 &&
        playlistIndex! < items.length) {
      return playlistIndex!;
    }
    final byUrl = items.indexWhere((e) => e.url == url);
    if (byUrl >= 0) return byUrl;
    if (itemId != null) {
      final byId = items.indexWhere((e) => e.itemId == itemId);
      if (byId >= 0) return byId;
    }
    return 0;
  }

  bool get hasPreviousEpisode => hasPlaylist && effectivePlaylistIndex > 0;

  bool get hasNextEpisode =>
      hasPlaylist && effectivePlaylistIndex < playlist!.length - 1;

  PlaybackRequest forPlaylistIndex(
    int index, {
    double? volume,
    double? playbackRate,
  }) {
    final items = playlist;
    if (items == null || index < 0 || index >= items.length) return this;
    final target = items[index];
    return PlaybackRequest(
      url: target.url,
      title: target.title,
      httpHeaders: target.httpHeaders ?? httpHeaders,
      subtitles: target.subtitles,
      itemId: target.itemId,
      serverUrl: serverUrl,
      accessToken: accessToken,
      userId: userId,
      isSubWindow: isSubWindow,
      profile: target.profile,
      bandwidthBps: bandwidthBps,
      autoplay: true,
      volume: volume ?? this.volume,
      playbackRate: playbackRate ?? this.playbackRate,
      playlist: playlist,
      playlistIndex: index,
    );
  }

  PlaybackRequest continueAt(Duration absolutePosition, {bool? autoplay, double? volume, double? playbackRate}) => PlaybackRequest(
    url: url, title: title, httpHeaders: httpHeaders, subtitles: subtitles,
    itemId: itemId, serverUrl: serverUrl, accessToken: accessToken, userId: userId,
    isSubWindow: isSubWindow, startPosition: startPosition, startTimeTicks: startTimeTicks,
    resumePosition: absolutePosition, streamOffset: streamOffset, profile: profile,
    bandwidthBps: bandwidthBps, autoplay: autoplay ?? this.autoplay,
    volume: volume ?? this.volume, playbackRate: playbackRate ?? this.playbackRate,
    playlist: playlist, playlistIndex: playlistIndex,
  );

  Map<String, dynamic> toJson() => {
    'url': url, 'title': title,
    if (httpHeaders != null) 'httpHeaders': httpHeaders,
    if (subtitles != null) 'subtitles': subtitles,
    if (itemId != null) 'itemId': itemId,
    if (serverUrl != null) 'serverUrl': serverUrl,
    if (accessToken != null) 'accessToken': accessToken,
    if (userId != null) 'userId': userId,
    'isSubWindow': isSubWindow,
    if (startPosition != null) 'startPositionMs': startPosition!.inMilliseconds,
    if (startTimeTicks != null) 'startTimeTicks': startTimeTicks,
    if (resumePosition != null) 'resumePositionMs': resumePosition!.inMilliseconds,
    if (streamOffset != null) 'streamOffsetMs': streamOffset!.inMilliseconds,
    'profile': profile.toJson(),
    if (bandwidthBps != null) 'bandwidthBps': bandwidthBps,
    'autoplay': autoplay, 'volume': volume, 'playbackRate': playbackRate,
    if (playlist != null && playlist!.isNotEmpty)
      'playlist': playlist!.map((e) => e.toJson()).toList(),
    if (playlistIndex != null) 'playlistIndex': playlistIndex,
  };

  factory PlaybackRequest.fromJson(Map<String, dynamic> json) {
    Map<String, String>? strings(dynamic value) => value is Map ? value.map((key, value) => MapEntry(key.toString(), value.toString())) : null;
    Duration? duration(String key) => json[key] is num ? Duration(milliseconds: (json[key] as num).toInt()) : null;
    final subtitles = json['subtitles'];
    final rawPlaylist = json['playlist'];
    return PlaybackRequest(
      url: json['url'] as String? ?? '', title: json['title'] as String? ?? 'BovaPlayer',
      httpHeaders: strings(json['httpHeaders']),
      subtitles: subtitles is List ? subtitles.whereType<Map>().map((e) => strings(e)!).toList() : null,
      itemId: json['itemId'] as String?, serverUrl: json['serverUrl'] as String?,
      accessToken: json['accessToken'] as String?, userId: json['userId'] as String?,
      isSubWindow: json['isSubWindow'] == true,
      startPosition: duration('startPositionMs'), startTimeTicks: (json['startTimeTicks'] as num?)?.toInt(),
      resumePosition: duration('resumePositionMs'), streamOffset: duration('streamOffsetMs'),
      profile: json['profile'] is Map ? PlaybackProfile.fromJson(Map<String, dynamic>.from(json['profile'] as Map)) : const PlaybackProfile(),
      bandwidthBps: (json['bandwidthBps'] as num?)?.toInt(),
      autoplay: json['autoplay'] != false,
      volume: (json['volume'] as num?)?.toDouble() ?? 1,
      playbackRate: (json['playbackRate'] as num?)?.toDouble() ?? 1,
      playlist: rawPlaylist is List
          ? rawPlaylist
              .whereType<Map>()
              .map((e) => PlaybackPlaylistItem.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : null,
      playlistIndex: (json['playlistIndex'] as num?)?.toInt(),
    );
  }

  static Duration _nonNegative(Duration value) => value < Duration.zero ? Duration.zero : value;
}
