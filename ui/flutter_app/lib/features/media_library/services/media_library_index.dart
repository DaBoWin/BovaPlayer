import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'rust_library_bridge.dart';

/// 媒体库索引的 Dart 视图层。
///
/// **`MediaId` 与来源身份不在这里计算。**它们由 Rust 的
/// `bova_library_scan` / `bova_source_identity` 决定，Dart 只保存结果并渲染。
/// 这样可以避免两份实现分叉：此前 Dart 用 `codeUnits` 计算哈希，
/// 而 Rust 用 UTF-8 字节，中文/日文/emoji 文件名会得到不同 id。
class MediaLibraryIndex {
  final Map<String, IndexedEntry> _items = {};
  final Map<String, PlaybackProgress> _progress = {};

  static const _storageKey = 'bova_media_library_index_v2';
  static const _legacyStorageKey = 'bova_media_library_index_v1';

  /// 最近一次扫描失败的原因（Rust 不可用或返回错误）。
  String? lastError;

  bool get isRustBacked => RustLibraryBridge.isAvailable;
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  /// 全部条目：已匹配优先，其次按加入时间倒序。
  List<IndexedEntry> get all {
    final list = _items.values.toList()
      ..sort((a, b) {
        final sa = a.scrape == 'Matched' ? 0 : 1;
        final sb = b.scrape == 'Matched' ? 0 : 1;
        if (sa != sb) return sa - sb;
        return b.addedAt.compareTo(a.addedAt);
      });
    return list;
  }

  List<IndexedEntry> get pendingScrape =>
      _items.values.where((i) => i.scrape == 'Pending').toList();

  List<IndexedEntry> get matched =>
      _items.values.where((i) => i.scrape == 'Matched').toList();

  IndexedEntry? byId(String id) => _items[id];

  /// 按来源过滤（用 Rust 返回的 source_id，而不是路径前缀猜测）。
  List<IndexedEntry> forSource(String sourceId) =>
      _items.values.where((i) => i.sourceId == sourceId).toList();

  /// 把 Rust 的扫描结果并入索引。
  ///
  /// 返回给 Rust 的 `existing` 只含 id 与刮削状态，不含凭据。
  Future<LibraryScanOutcome?> ingest({
    required String sourceKind,
    required String sourceId,
    required String root,
    required List<ScanEntry> entries,
  }) async {
    final outcome = RustLibraryBridge.scan(
      sourceKind: sourceKind,
      sourceId: sourceId,
      root: root,
      entries: entries,
      existing: [
        for (final item in _items.values.where((i) => i.sourceId == sourceId))
          ExistingEntry(
            id: item.id,
            sourceId: item.sourceId,
            scrape: item.scrape,
            metadata: item.metadata,
          ),
      ],
    );
    if (outcome == null) {
      lastError = RustLibraryBridge.lastError ?? 'Rust library scan unavailable';
      debugPrint('[MediaLibraryIndex] Rust 扫描不可用: $lastError');
      return null;
    }
    lastError = null;
    for (final item in outcome.items) {
      _items[item.id] = item;
    }
    await save();
    return outcome;
  }

  /// 记录刮削结果（下次扫描时 Rust 会保留它）。
  Future<void> setScrapeResult(
    String id,
    String scrape, {
    Map<String, dynamic>? metadata,
  }) async {
    final existing = _items[id];
    if (existing == null) return;
    _items[id] = IndexedEntry(
      id: existing.id,
      sourceId: existing.sourceId,
      sourceKind: existing.sourceKind,
      identity: existing.identity,
      path: existing.path,
      relativePath: existing.relativePath,
      title: existing.title,
      year: existing.year,
      season: existing.season,
      episode: existing.episode,
      kind: existing.kind,
      sizeBytes: existing.sizeBytes,
      modified: existing.modified,
      scrape: scrape,
      metadata: metadata ?? existing.metadata,
      playbackUrl: existing.playbackUrl,
      addedAt: existing.addedAt,
    );
    await save();
  }

  bool recordProgress(PlaybackProgress progress) {
    final existing = _progress[progress.mediaId];
    if (existing != null && existing.updatedAt >= progress.updatedAt) {
      return false;
    }
    _progress[progress.mediaId] = progress;
    return true;
  }

  PlaybackProgress? progressFor(String mediaId) => _progress[mediaId];

  int pruneFinished() {
    final before = _progress.length;
    _progress.removeWhere((_, p) => p.isFinished);
    return before - _progress.length;
  }

  void clear() {
    _items.clear();
    _progress.clear();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'items': [
        for (final item in _items.values)
          {
            'id': item.id,
            'sourceId': item.sourceId,
            'sourceKind': item.sourceKind,
            'identity': item.identity,
            'path': item.path,
            'relativePath': item.relativePath,
            'title': item.title,
            'year': item.year,
            'season': item.season,
            'episode': item.episode,
            'kind': item.kind,
            'sizeBytes': item.sizeBytes,
            'modified': item.modified,
            'scrape': item.scrape,
            'metadata': item.metadata,
            'playbackUrl': item.playbackUrl,
            'addedAt': item.addedAt,
          },
      ],
      'progress': _progress.values.map((e) => e.toJson()).toList(),
    });
    await prefs.setString(_storageKey, payload);
    // 旧版是 Dart 自算 id 的索引，保留数值也无法与 Rust 对齐，直接丢弃。
    if (prefs.containsKey(_legacyStorageKey)) {
      await prefs.remove(_legacyStorageKey);
    }
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      for (final item in (data['items'] as List? ?? const [])) {
        final json = Map<String, dynamic>.from(item as Map);
        final entry = IndexedEntry(
          id: json['id']?.toString() ?? '',
          sourceId: json['sourceId']?.toString() ?? '',
          sourceKind: json['sourceKind']?.toString() ?? '',
          identity: json['identity']?.toString() ?? '',
          path: json['path']?.toString() ?? '',
          relativePath: json['relativePath']?.toString() ?? '',
          title: json['title']?.toString() ?? '',
          year: (json['year'] as num?)?.toInt(),
          season: (json['season'] as num?)?.toInt(),
          episode: (json['episode'] as num?)?.toInt(),
          kind: json['kind']?.toString() ?? 'Unknown',
          sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
          modified: (json['modified'] as num?)?.toInt() ?? 0,
          scrape: json['scrape']?.toString() ?? 'Pending',
          metadata: json['metadata'] is Map
              ? Map<String, dynamic>.from(json['metadata'] as Map)
              : null,
          playbackUrl: json['playbackUrl']?.toString() ?? '',
          addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
        );
        if (entry.id.isEmpty) continue;
        _items[entry.id] = entry;
      }
      for (final progress in (data['progress'] as List? ?? const [])) {
        final parsed = PlaybackProgress.fromJson(
          Map<String, dynamic>.from(progress as Map),
        );
        _progress[parsed.mediaId] = parsed;
      }
      debugPrint('[MediaLibraryIndex] 已恢复 ${_items.length} 条');
    } catch (error) {
      debugPrint('[MediaLibraryIndex] 恢复失败: $error');
    }
  }
}

/// 播放进度
class PlaybackProgress {
  final String mediaId;
  final int positionMs;
  final int durationMs;
  final int updatedAt;
  final String deviceId;

  const PlaybackProgress({
    required this.mediaId,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAt,
    required this.deviceId,
  });

  double get ratio =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  bool get isFinished => ratio >= 0.95;

  bool isWorthSaving({int minSeconds = 5}) =>
      positionMs >= minSeconds * 1000 && !isFinished;

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAt': updatedAt,
        'deviceId': deviceId,
      };

  factory PlaybackProgress.fromJson(Map<String, dynamic> json) =>
      PlaybackProgress(
        mediaId: json['mediaId']?.toString() ?? '',
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
        deviceId: json['deviceId']?.toString() ?? '',
      );
}
