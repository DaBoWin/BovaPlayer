import 'dart:io';

import 'rust_playback_bridge.dart';

/// 容器是必要条件，不代表容器里的任意音视频编码都可以原生播放。
enum MediaContainer {
  mp4, mov, m4v, hls, mkv, avi, wmv, flv, webm, ts, m2ts, rmvb, threeGp, unknown;

  static MediaContainer fromName(String? name) {
    switch (name?.trim().toLowerCase()) {
      case 'mp4': return MediaContainer.mp4;
      case 'mov': return MediaContainer.mov;
      case 'm4v': return MediaContainer.m4v;
      case 'hls':
      case 'm3u8': return MediaContainer.hls;
      case 'mkv':
      case 'matroska': return MediaContainer.mkv;
      case 'avi': return MediaContainer.avi;
      case 'wmv':
      case 'asf': return MediaContainer.wmv;
      case 'flv': return MediaContainer.flv;
      case 'webm': return MediaContainer.webm;
      case 'ts':
      case 'mpegts': return MediaContainer.ts;
      case 'm2ts':
      case 'mts': return MediaContainer.m2ts;
      case 'rmvb':
      case 'rm': return MediaContainer.rmvb;
      case '3gp':
      case 'threegp': return MediaContainer.threeGp;
      default: return MediaContainer.unknown;
    }
  }

  /// 查询串和片段不是文件扩展名。无扩展的 Emby URL 可以提供 Container 参数。
  static MediaContainer fromUrl(String url) {
    final uri = Uri.tryParse(url);
    final path = (uri?.path ?? url.split(RegExp(r'[?#]')).first).toLowerCase();
    final filename = path.split('/').last;
    final dot = filename.lastIndexOf('.');
    if (dot >= 0) {
      final inferred = fromName(filename.substring(dot + 1));
      if (inferred != MediaContainer.unknown) return inferred;
    }
    if (uri != null) {
      for (final entry in uri.queryParameters.entries) {
        if (entry.key.toLowerCase() == 'container') return fromName(entry.value);
      }
    }
    return MediaContainer.unknown;
  }

  bool get avFoundationSupported => switch (this) {
    MediaContainer.mp4 || MediaContainer.mov || MediaContainer.m4v || MediaContainer.hls => true,
    _ => false,
  };
}

enum PlaybackRoute {
  native,
  fallback;

  String get engineName => this == native ? 'AVPlayer' : 'MDK';
}

class RouteDecision {
  final PlaybackRoute route;
  final String reason;
  final MediaContainer container;
  final bool fromRust;

  const RouteDecision({
    required this.route,
    required this.reason,
    required this.container,
    this.fromRust = false,
  });

  String get engine => route.engineName;

  @override
  String toString() => '${route.engineName} (${container.name}): $reason';
}

/// 播放调用方可以传入探测结果；缺失的元数据不会伪装成已探测成功。
class PlaybackProfile {
  final MediaContainer? container;
  final String? protocol;
  final String? videoCodec;
  final String? audioCodec;
  final int? width;
  final int? height;
  final bool hasAssSubtitle;
  final bool hasEmbeddedSubtitles;
  final bool requiresSubtitleRendering;

  const PlaybackProfile({
    this.container,
    this.protocol,
    this.videoCodec,
    this.audioCodec,
    this.width,
    this.height,
    this.hasAssSubtitle = false,
    this.hasEmbeddedSubtitles = false,
    this.requiresSubtitleRendering = false,
  });

  Map<String, dynamic> toJson() => {
    if (container != null) 'container': container!.name,
    if (protocol != null) 'protocol': protocol,
    if (videoCodec != null) 'video_codec': videoCodec,
    if (audioCodec != null) 'audio_codec': audioCodec,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    'has_ass_subtitle': hasAssSubtitle,
    'has_embedded_subtitles': hasEmbeddedSubtitles,
    'requires_subtitle_rendering': requiresSubtitleRendering,
  };

  factory PlaybackProfile.fromJson(Map<String, dynamic> json) => PlaybackProfile(
    container: json['container'] == null ? null : MediaContainer.fromName(json['container'].toString()),
    protocol: json['protocol'] as String?,
    videoCodec: (json['video_codec'] ?? json['videoCodec']) as String?,
    audioCodec: (json['audio_codec'] ?? json['audioCodec']) as String?,
    width: (json['width'] as num?)?.toInt(),
    height: (json['height'] as num?)?.toInt(),
    hasAssSubtitle: json['has_ass_subtitle'] == true || json['hasAssSubtitle'] == true,
    hasEmbeddedSubtitles: json['has_embedded_subtitles'] == true || json['hasEmbeddedSubtitles'] == true,
    requiresSubtitleRendering: json['requires_subtitle_rendering'] == true || json['requiresSubtitleRendering'] == true,
  );

  Map<String, dynamic> toRustProfile(String url) => {
    ...toJson(),
    'url': url,
    'protocol': protocol ?? PlaybackRouter.protocolForUrl(url),
    'container': (container ?? MediaContainer.fromUrl(url)).name,
    if (videoCodec != null) 'video_codec': PlaybackRouter.normalizeVideoCodec(videoCodec!),
    if (audioCodec != null) 'audio_codec': PlaybackRouter.normalizeAudioCodec(audioCodec!),
  };
}

typedef RustRouteDecider = Map<String, dynamic>? Function(Map<String, dynamic> profile);

/// Rust 是生产路由的决策来源。Dart 再施加当前 UI/通道的硬性限制；
/// 缺少 Rust 时，仅显式已知支持的编码组合走 native，其余保守保留 MDK。
class PlaybackRouter {
  static bool get isNativeAvailable => Platform.isMacOS;

  static String protocolForUrl(String url) {
    final scheme = Uri.tryParse(url)?.scheme.toLowerCase() ?? '';
    return switch (scheme) {
      '' || 'file' => 'local',
      'http' || 'https' => 'http',
      'webdav' || 'webdavs' || 'dav' || 'davs' => 'webdav',
      'smb' => 'smb',
      'ftp' || 'ftps' => 'ftp',
      _ => scheme,
    };
  }

  static String normalizeVideoCodec(String value) {
    final name = value.toLowerCase().replaceAll(RegExp(r'[\s._-]'), '');
    if (name == 'h264' || name == 'x264' || name.startsWith('avc1') || name == 'avc') return 'h264';
    if (name == 'h265' || name == 'x265' || name == 'hevc' || name.startsWith('hvc1') || name.startsWith('hev1')) return 'hevc';
    return name;
  }

  static String normalizeAudioCodec(String value) {
    final name = value.toLowerCase().replaceAll(RegExp(r'[\s._-]'), '');
    if (name.startsWith('mp4a') || name == 'aaclc' || name == 'heaac') return 'aac';
    if (name == 'ec3') return 'eac3';
    if (name == 'dca' || name.startsWith('dts')) return 'dts';
    return name;
  }

  static PlaybackProfile inferFromNameAndUrl(
    String titleOrFilename,
    String url, {
    bool requiresSubtitleRendering = false,
  }) {
    final lower = titleOrFilename.toLowerCase();
    var container = MediaContainer.fromUrl(titleOrFilename);
    if (container == MediaContainer.unknown) {
      container = MediaContainer.fromUrl(url);
    }

    String? videoCodec;
    if (RegExp(r'(h\.?265|hevc|x265|\bdv\b|dolby|hdr)').hasMatch(lower)) {
      videoCodec = 'hevc';
    } else if (RegExp(r'(h\.?264|x264|\bavc\b)').hasMatch(lower)) {
      videoCodec = 'h264';
    }

    String? audioCodec;
    if (RegExp(r'(ddp|e-?ac-?3|atmos)').hasMatch(lower)) {
      audioCodec = 'eac3';
    } else if (RegExp(r'(ac-?3|dd5\.?1)').hasMatch(lower)) {
      audioCodec = 'ac3';
    } else if (lower.contains('truehd')) {
      audioCodec = 'truehd';
    } else if (lower.contains('dts')) {
      audioCodec = 'dts';
    } else if (lower.contains('aac')) {
      audioCodec = 'aac';
    }

    int? width;
    int? height;
    if (lower.contains('2160p') || lower.contains('4k')) {
      width = 3840;
      height = 2160;
    } else if (lower.contains('1080p')) {
      width = 1920;
      height = 1080;
    }

    return PlaybackProfile(
      container: container == MediaContainer.unknown ? null : container,
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      width: width,
      height: height,
      requiresSubtitleRendering: requiresSubtitleRendering,
    );
  }

  static RouteDecision decide(
    String url, {
    PlaybackProfile? profile,
    MediaContainer? container,
    String? videoCodec,
    String? audioCodec,
    int? width,
    int? height,
    bool hasAssSubtitle = false,
    bool hasEmbeddedSubtitles = false,
    bool requiresSubtitleRendering = false,
    bool hasExternalSubtitles = false,
    String? platform,
    bool? nativeAvailable,
    RustRouteDecider? rustDecider,
  }) {
    final p = profile ?? PlaybackProfile(
      container: container, videoCodec: videoCodec, audioCodec: audioCodec,
      width: width, height: height, hasAssSubtitle: hasAssSubtitle,
      hasEmbeddedSubtitles: hasEmbeddedSubtitles,
      requiresSubtitleRendering: requiresSubtitleRendering,
    );
    final format = p.container ?? MediaContainer.fromUrl(url);
    RouteDecision fallback(String reason, {bool fromRust = false}) => RouteDecision(
      route: PlaybackRoute.fallback, reason: reason, container: format, fromRust: fromRust,
    );
    final os = platform ?? Platform.operatingSystem;
    if (os != 'macos' || !(nativeAvailable ?? os == 'macos')) {
      return fallback('$os 平台的 AVPlayer 通道不可用，使用 MDK');
    }

    Map<String, dynamic>? rust;
    try {
      rust = (rustDecider ?? RustPlaybackBridge.tryDecide)(p.toRustProfile(url));
    } catch (_) {
      // 动态库版本不匹配/未打包不会让整个播放入口崩溃。
    }

    // Flutter Texture 只有视频像素，没有 AVPlayerLayer 的字幕合成。
    // 即便容器/编码可原生解码，也不能以「原生支持字幕」为由丢掉字幕。
    if (hasExternalSubtitles || p.hasAssSubtitle || p.hasEmbeddedSubtitles || p.requiresSubtitleRendering || hasAssSubtitle || hasEmbeddedSubtitles || requiresSubtitleRendering) {
      return fallback('需要外挂、ASS/SSA 或内嵌字幕渲染；原生 Texture 不合成字幕，保留 MDK 字幕能力');
    }
    if (!format.avFoundationSupported) {
      return fallback('容器 ${format.name} 未确认受 AVFoundation 支持');
    }
    final transport = protocolForUrl(url);
    if (transport != 'local' && transport != 'http') {
      return fallback('$transport 需要转换为本地/HTTP 传输，暂使用 MDK');
    }
    if (p.protocol == 'smb' || p.protocol == 'ftp') {
      return fallback('${p.protocol} 协议未接入原生代理，使用 MDK');
    }

    final video = normalizeVideoCodec(p.videoCodec ?? '');
    final audio = normalizeAudioCodec(p.audioCodec ?? '');
    const videos = {'h264', 'hevc'};
    const audios = {'aac', 'ac3', 'eac3', 'alac', 'mp3', 'none'};
    bool unknown(String codec) => codec.isEmpty || codec == 'unknown';
    if (!unknown(video) && !videos.contains(video)) return fallback('视频编码 $video 不在原生支持白名单');
    if (!unknown(audio) && !audios.contains(audio)) return fallback('音频编码 $audio 不在原生支持白名单');

    if (rust?['route'] == 'fallback') {
      return fallback(rust?['reason']?.toString() ?? 'Rust 能力探测选择 MDK', fromRust: true);
    }
    if (rust?['route'] == 'native') {
      return RouteDecision(
        route: PlaybackRoute.native, container: format, fromRust: true,
        reason: rust?['reason']?.toString() ?? 'Rust 能力探测选择 AVPlayer',
      );
    }
    if (!videos.contains(video) || !audios.contains(audio)) {
      return fallback('Rust 路由库不可用且编码信息不完整，保守使用 MDK');
    }
    return RouteDecision(
      route: PlaybackRoute.native, container: format,
      reason: 'Rust 路由库不可用；明确支持的 ${format.name}/$video/$audio 组合，准备或首帧失败会回退 MDK',
    );
  }
}
