import 'package:flutter/material.dart';

enum ContentSourceType {
  json,
  js,
  vod,
  m3u,
}

extension ContentSourceTypeX on ContentSourceType {
  String get storageKey => name;

  String get title {
    switch (this) {
      case ContentSourceType.json:
        return 'JSON 网页源';
      case ContentSourceType.js:
        return 'JS 内容源';
      case ContentSourceType.vod:
        return 'VOD 内容源';
      case ContentSourceType.m3u:
        return 'M3U 直播源';
    }
  }

  String get shortLabel {
    switch (this) {
      case ContentSourceType.json:
        return 'JSON';
      case ContentSourceType.js:
        return 'JS';
      case ContentSourceType.vod:
        return 'VOD';
      case ContentSourceType.m3u:
        return 'M3U';
    }
  }

  String get description {
    switch (this) {
      case ContentSourceType.json:
        return '兼容 WeBox / iPlayR 规则 JSON 网页源';
      case ContentSourceType.js:
        return '管理 JS 扩展源清单与订阅地址';
      case ContentSourceType.vod:
        return '兼容苹果 CMS / MacCMS JSON 与 XML 采集源';
      case ContentSourceType.m3u:
        return '支持 #EXTM3U / #EXTINF 电视直播源';
    }
  }

  IconData get icon {
    switch (this) {
      case ContentSourceType.json:
        return Icons.data_object_rounded;
      case ContentSourceType.js:
        return Icons.code_rounded;
      case ContentSourceType.vod:
        return Icons.layers_outlined;
      case ContentSourceType.m3u:
        return Icons.live_tv_rounded;
    }
  }

  static ContentSourceType fromString(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    switch (normalized) {
      case 'json':
        return ContentSourceType.json;
      case 'js':
      case 'javascript':
        return ContentSourceType.js;
      case 'vod':
      case 'xml':
      case 'cms':
      case 'maccms':
        return ContentSourceType.vod;
      case 'm3u':
      case 'm3u8':
      case 'iptv':
      case 'live':
        return ContentSourceType.m3u;
      default:
        return ContentSourceType.vod;
    }
  }
}

class ContentSource {
  final String id;
  final String name;
  final ContentSourceType type;
  final String url;
  final String? logo;
  final String? subType;
  final bool enabled;
  final String? userAgent;
  final String? referer;
  final Map<String, dynamic> settings;
  final int createdAtMs;

  const ContentSource({
    required this.id,
    required this.name,
    required this.type,
    required this.url,
    this.logo,
    this.subType,
    this.enabled = true,
    this.userAgent,
    this.referer,
    this.settings = const {},
    this.createdAtMs = 0,
  });

  bool get isXmlVod =>
      type == ContentSourceType.vod &&
      ((subType ?? '').toLowerCase() == 'xml' ||
          url.toLowerCase().contains('/at/xml'));

  String get formatBadge {
    if (isXmlVod) return 'XML';
    return type.shortLabel;
  }

  ContentSource copyWith({
    String? id,
    String? name,
    ContentSourceType? type,
    String? url,
    String? logo,
    String? subType,
    bool? enabled,
    String? userAgent,
    String? referer,
    Map<String, dynamic>? settings,
    int? createdAtMs,
  }) {
    return ContentSource(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      url: url ?? this.url,
      logo: logo ?? this.logo,
      subType: subType ?? this.subType,
      enabled: enabled ?? this.enabled,
      userAgent: userAgent ?? this.userAgent,
      referer: referer ?? this.referer,
      settings: settings ?? this.settings,
      createdAtMs: createdAtMs ?? this.createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.storageKey,
        'url': url,
        if (logo != null && logo!.isNotEmpty) 'logo': logo,
        if (subType != null && subType!.isNotEmpty) 'subType': subType,
        'enabled': enabled,
        if (userAgent != null && userAgent!.isNotEmpty) 'userAgent': userAgent,
        if (referer != null && referer!.isNotEmpty) 'referer': referer,
        if (settings.isNotEmpty) 'settings': settings,
        'createdAtMs': createdAtMs,
      };

  factory ContentSource.fromJson(Map<String, dynamic> json) {
    final rawType = json['type']?.toString();
    final type = ContentSourceTypeX.fromString(rawType);
    final rawSub = json['subType']?.toString();
    final subType = (rawSub != null && rawSub.isNotEmpty)
        ? rawSub
        : (rawType?.toLowerCase() == 'xml' ? 'xml' : null);
    final rawSettings = json['settings'];
    return ContentSource(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      type: type,
      url: json['url']?.toString() ?? '',
      logo: json['logo']?.toString(),
      subType: subType,
      enabled: json['enabled'] != false,
      userAgent: json['userAgent']?.toString(),
      referer: json['referer']?.toString(),
      settings: rawSettings is Map
          ? Map<String, dynamic>.from(rawSettings)
          : const {},
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}
