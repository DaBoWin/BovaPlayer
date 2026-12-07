import 'package:flutter_test/flutter_test.dart';
import 'package:bova_player_flutter/player/playback_request.dart';
import 'package:bova_player_flutter/player/playback_router.dart';
import 'package:bova_player_flutter/player_window/desktop_player_window.dart';

void main() {
  RouteDecision decide({String url = 'https://host/video.mp4', String? video = 'h264', String? audio = 'aac', bool ass = false, bool embedded = false, bool external = false, String platform = 'macos', bool available = true}) => PlaybackRouter.decide(
    url, videoCodec: video, audioCodec: audio, hasAssSubtitle: ass,
    hasEmbeddedSubtitles: embedded, hasExternalSubtitles: external,
    platform: platform, nativeAvailable: available, rustDecider: (_) => null,
  );

  test('codec/container/platform 矩阵独立于运行测试的机器', () {
    for (final video in ['h264', 'avc1.640028', 'H.264', 'hevc', 'hvc1', 'hev1', 'H265']) {
      for (final audio in ['aac', 'mp4a.40.2', 'AC-3', 'E-AC-3', 'alac', 'mp3', 'none']) {
        expect(decide(video: video, audio: audio).route, PlaybackRoute.native, reason: '$video/$audio');
      }
    }
    for (final video in ['av1', 'vp9', 'mpeg2video', 'vc1', 'prores']) {
      expect(decide(video: video).route, PlaybackRoute.fallback, reason: video);
    }
    for (final audio in ['truehd', 'dts', 'dca', 'DTS-HD', 'opus', 'flac', 'vorbis']) {
      expect(decide(audio: audio).route, PlaybackRoute.fallback, reason: audio);
    }
    for (final ext in ['mkv', 'avi', 'webm', 'ts', 'm2ts', 'rmvb', '3gp']) {
      expect(decide(url: 'https://host/file.$ext').route, PlaybackRoute.fallback);
    }
    for (final os in ['windows', 'linux', 'android', 'ios']) {
      expect(decide(platform: os).route, PlaybackRoute.fallback);
    }
    expect(decide(available: false).route, PlaybackRoute.fallback);
    expect(decide(video: null, audio: null).route, PlaybackRoute.fallback);
  });

  test('已知字幕要求不被原生 container/Rust native 决策覆盖', () {
    for (final profile in [
      const PlaybackProfile(hasAssSubtitle: true),
      const PlaybackProfile(hasEmbeddedSubtitles: true),
      const PlaybackProfile(requiresSubtitleRendering: true),
    ]) {
      final decision = PlaybackRouter.decide('https://host/video.mp4', profile: profile,
        platform: 'macos', nativeAvailable: true, rustDecider: (_) => {'route': 'native'});
      expect(decision.route, PlaybackRoute.fallback);
      expect(decision.reason, contains('Texture'));
      expect(decision.reason, contains('字幕'));
    }
    expect(decide(external: true).route, PlaybackRoute.fallback);
    for (final url in ['smb://nas/a.mp4', 'ftp://host/a.mp4', 'webdav://host/a.mp4']) {
      expect(decide(url: url).route, PlaybackRoute.fallback);
    }
  });

  test('Rust 实际参与决策并收到完整规范化 profile', () {
    Map<String, dynamic>? received;
    final decision = PlaybackRouter.decide('https://host/stream?token=exact',
      profile: const PlaybackProfile(container: MediaContainer.mp4, videoCodec: 'hvc1', audioCodec: 'E-AC-3', width: 3840, height: 2160),
      platform: 'macos', nativeAvailable: true,
      rustDecider: (profile) {
        received = profile;
        return {'route': 'fallback', 'reason': 'rust capability veto', 'engine': 'MDK', 'container': 'mp4'};
      });
    expect(decision.route, PlaybackRoute.fallback);
    expect(decision.fromRust, isTrue);
    expect(decision.reason, 'rust capability veto');
    expect(received, containsPair('url', 'https://host/stream?token=exact'));
    expect(received, containsPair('protocol', 'http'));
    expect(received, containsPair('container', 'mp4'));
    expect(received, containsPair('video_codec', 'hevc'));
    expect(received, containsPair('audio_codec', 'eac3'));
    expect(received, containsPair('width', 3840));
    expect(received, containsPair('height', 2160));
    expect(received, containsPair('has_ass_subtitle', false));
    final allowed = PlaybackRouter.decide('/local/no-metadata.mp4', platform: 'macos', nativeAvailable: true,
      rustDecider: (_) => {'route': 'native', 'reason': 'Rust known container policy'});
    expect(allowed.route, PlaybackRoute.native);
    expect(allowed.fromRust, isTrue);
  });

  test('容器忽略 query/fragment 且支持显式 Container', () {
    expect(MediaContainer.fromUrl('https://host/a.MP4#fragment.mkv'), MediaContainer.mp4);
    expect(MediaContainer.fromUrl('https://host/stream?Container=mov&token=a.mkv'), MediaContainer.mov);
    expect(MediaContainer.fromUrl('https://host/a.m3u8/malformed'), MediaContainer.unknown);
  });

  test('跨引擎 request roundtrip 完整保存认证、字幕、起点和流偏移', () {
    final request = PlaybackRequest(
      url: 'https://host/stream.mp4?StartTimeTicks=1200000000&signature=keep', title: '电影',
      httpHeaders: {'Authorization': 'Bearer TOKEN', 'Cookie': 'session=1'},
      subtitles: [{'url': 'https://host/sub.ass?key=exact', 'title': 'ASS', 'language': 'zh'}],
      serverUrl: 'https://host/emby', itemId: 'ITEM', userId: 'USER', accessToken: 'TOKEN',
      isSubWindow: true, startPosition: const Duration(seconds: 120), startTimeTicks: 1200000000,
      profile: const PlaybackProfile(videoCodec: 'hevc', audioCodec: 'aac', width: 3840, height: 2160, hasAssSubtitle: true),
      bandwidthBps: 9000000, volume: 0.3, playbackRate: 1.5,
    );
    expect(request.initialStreamPosition, Duration.zero);
    final continued = request.continueAt(const Duration(seconds: 135), autoplay: false);
    expect(continued.initialStreamPosition, const Duration(seconds: 15));
    expect(continued.startPosition, const Duration(seconds: 120));
    expect(continued.startTimeTicks, 1200000000);
    expect(PlaybackRequest.fromJson(continued.toJson()).toJson(), continued.toJson());
    expect(continued.url, request.url);
    expect(continued.httpHeaders, request.httpHeaders);
    expect(continued.subtitles, request.subtitles);
    expect(continued.effectiveHttpHeaders['X-Emby-Token'], 'TOKEN');
    final payload = DesktopPlayerPayload.fromJson(continued.toJson());
    expect(payload.resumePositionMs, 135000);
    expect(payload.startPositionMs, 120000);
    expect(payload.startTimeTicks, 1200000000);
    expect(payload.profile.hasAssSubtitle, isTrue);
    expect(payload.toJson()['httpHeaders'], request.httpHeaders);
    expect(payload.toJson()['subtitles'], request.subtitles);
    expect(payload.playbackRate, 1.5);
    expect(payload.volume, 0.3);
    expect(payload.autoplay, isFalse);
  });

  test('仅参数中的 startTimeTicks 不减流 offset；URL offset 不重复 seek', () {
    final full = PlaybackRequest(url: 'https://host/a.mp4', title: 'full', startPosition: const Duration(seconds: 120), startTimeTicks: 1200000000);
    expect(full.streamStartOffset, Duration.zero);
    expect(full.initialStreamPosition, const Duration(seconds: 120));
    final stream = PlaybackRequest(url: 'https://host/a.mp4?starttimeticks=1200000000', title: 'stream');
    expect(stream.initialAbsolutePosition, const Duration(seconds: 120));
    expect(stream.initialStreamPosition, Duration.zero);
    expect(stream.absolutePositionFor(const Duration(seconds: 8)), const Duration(seconds: 128));
    expect(stream.absoluteDurationFor(const Duration(seconds: 300)), const Duration(seconds: 420));
    expect(stream.absoluteDurationFor(Duration.zero), Duration.zero);
    final overridden = PlaybackRequest(url: stream.url, title: 'full timeline server', startPosition: const Duration(seconds: 120), streamOffset: Duration.zero);
    expect(overridden.initialStreamPosition, const Duration(seconds: 120));
  });

  test('播放列表序列化、上下集状态与 forPlaylistIndex 切换保持会话参数', () {
    final playlist = [
      PlaybackPlaylistItem(
        url: 'https://host/ep1.mp4',
        title: '第 1 集',
        itemId: 'ep-1',
        profile: const PlaybackProfile(container: MediaContainer.mp4, videoCodec: 'h264', audioCodec: 'aac'),
      ),
      PlaybackPlaylistItem(
        url: 'https://host/ep2.mkv',
        title: '第 2 集',
        itemId: 'ep-2',
        profile: const PlaybackProfile(container: MediaContainer.mkv, videoCodec: 'hevc', audioCodec: 'eac3'),
      ),
      PlaybackPlaylistItem(
        url: 'https://host/ep3.mp4',
        title: '第 3 集',
        itemId: 'ep-3',
      ),
    ];

    final req1 = PlaybackRequest(
      url: playlist[0].url,
      title: playlist[0].title,
      itemId: playlist[0].itemId,
      serverUrl: 'https://emby.local',
      accessToken: 'TOK',
      userId: 'U1',
      playlist: playlist,
      playlistIndex: 0,
      volume: 0.65,
      playbackRate: 1.25,
    );

    expect(req1.hasPlaylist, isTrue);
    expect(req1.hasPreviousEpisode, isFalse);
    expect(req1.hasNextEpisode, isTrue);
    expect(req1.effectivePlaylistIndex, 0);

    final roundtrip = PlaybackRequest.fromJson(req1.toJson());
    expect(roundtrip.toJson(), req1.toJson());
    expect(roundtrip.playlist!.length, 3);

    final req2 = req1.forPlaylistIndex(1, volume: 0.8, playbackRate: 1.5);
    expect(req2.url, 'https://host/ep2.mkv');
    expect(req2.title, '第 2 集');
    expect(req2.itemId, 'ep-2');
    expect(req2.serverUrl, 'https://emby.local');
    expect(req2.accessToken, 'TOK');
    expect(req2.hasPreviousEpisode, isTrue);
    expect(req2.hasNextEpisode, isTrue);
    expect(req2.volume, 0.8);
    expect(req2.playbackRate, 1.5);
    expect(req2.profile.container, MediaContainer.mkv);
  });
}
