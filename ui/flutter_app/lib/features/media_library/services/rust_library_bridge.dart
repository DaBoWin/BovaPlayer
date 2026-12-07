import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _JsonNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _JsonDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

/// 媒体库索引与来源身份的 Rust 绑定。
///
/// 这里的每个决策（`MediaId`、来源身份、扫描合并）都在 Rust 内完成，
/// Dart 只负责列出目录和渲染结果。此前 Dart 有一份复制的索引实现，
/// 一旦两边的路径/编码处理分叉，同一条目就会得到不同的 id。
/// 静态字段是可变状态；把符号引用包成 const 包装器，避免在参数位置
/// 读到未初始化或已被替换的值。
class _ScanFn {
  const _ScanFn();
}

class _IdentityFn {
  const _IdentityFn();
}

class RustLibraryBridge {
  static bool _attempted = false;
  static _JsonDart? _scan;
  static _JsonDart? _identity;
  static _FreeDart? _free;
  static String? _lastError;

  static String? get lastError => _lastError;
  static bool get isAvailable => _load();

  static bool _load() {
    if (_attempted) return _scan != null && _identity != null;
    _attempted = true;
    final override = Platform.environment['BOVA_FFI_LIBRARY'];
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      if (override != null && override.isNotEmpty) override,
      if (Platform.isMacOS) ...[
        '$executableDirectory/../Frameworks/libbova_ffi.dylib',
        '@executable_path/../Frameworks/libbova_ffi.dylib',
      ],
      if (Platform.isLinux || Platform.isAndroid) ...[
        if (Platform.isLinux) '$executableDirectory/lib/libbova_ffi.so',
        'libbova_ffi.so',
      ],
      if (Platform.isWindows) ...[
        '$executableDirectory/bova_ffi.dll',
        'bova_ffi.dll',
      ],
    ];
    for (final path in candidates) {
      try {
        final library = DynamicLibrary.open(path);
        final scan = library.lookupFunction<_JsonNative, _JsonDart>(
          'bova_library_scan',
        );
        final identity = library.lookupFunction<_JsonNative, _JsonDart>(
          'bova_source_identity',
        );
        final free = library.lookupFunction<_FreeNative, _FreeDart>(
          'bova_string_free',
        );
        _scan = scan;
        _identity = identity;
        _free = free;
        _lastError = null;
        return true;
      } catch (error) {
        _lastError = error.toString();
      }
    }
    return false;
  }

  static Map<String, dynamic>? _call(
    Object symbol,
    Map<String, dynamic> request,
  ) {
    if (!_load()) {
      _lastError = 'Rust library not loaded: ${_lastError ?? 'unknown'}';
      return null;
    }
    final _JsonDart? function =
        symbol is _ScanFn ? _scan : (symbol is _IdentityFn ? _identity : null);
    if (function == null) {
      _lastError = 'Rust symbol missing for $symbol';
      return null;
    }
    Pointer<Utf8>? input;
    Pointer<Utf8>? output;
    try {
      input = jsonEncode(request).toNativeUtf8();
      output = function(input);
      if (output == nullptr) {
        _lastError = 'Rust returned a null pointer';
        return null;
      }
      final raw = output.toDartString();
      if (raw.trim().isEmpty) {
        _lastError = 'Rust returned an empty payload';
        return null;
      }

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        _lastError = 'Rust returned a non-object payload';
        return null;
      }
      final error = decoded['error'];
      if (error != null) {
        // 保留 Rust 的具体原因（例如 source kind 与根协议不匹配）
        _lastError = error.toString();
        return decoded;
      }
      return decoded;
    } catch (error) {
      _lastError = error.toString();
      return null;
    } finally {
      if (input != null) malloc.free(input);
      if (output != null && output != nullptr) _free!(output);
    }
  }

  /// 来源身份与某个条目的 URI / 播放 URL。密码与凭据不参与，也不会外泄。
  static SourceIdentity? resolveSource({
    required String root,
    String? entry,
  }) {
    final result = _call(_IdentityFn(), {
      'root': root,
      if (entry != null) 'entry': entry,
    });
    if (result == null || result['error'] != null) return null;
    return SourceIdentity._fromJson(result);
  }

  /// 把来源的文件列表合并进索引。
  ///
  /// [existing] 只用于保留已刮削的元数据；不要传凭据或访问令牌。
  static LibraryScanOutcome? scan({
    required String sourceKind,
    required String sourceId,
    required String root,
    required List<ScanEntry> entries,
    List<ExistingEntry> existing = const [],
  }) {
    final result = _call(_ScanFn(), {
      'source': {'kind': sourceKind, 'id': sourceId, 'root': root},
      'entries': [
        for (final entry in entries)
          {
            'path': entry.path,
            'size': entry.size,
            'modified': entry.modified,
          },
      ],
      'existing': [
        for (final item in existing)
          {
            'id': item.id,
            'source_id': item.sourceId,
            'scrape': item.scrape,
            if (item.metadata != null) 'metadata': item.metadata,
          },
      ],
    });
    if (result == null || result['error'] != null) return null;
    return LibraryScanOutcome._fromJson(result);
  }
}

/// 来源身份，由 Rust `SourceUri` 决定。
class SourceIdentity {
  final String protocol;
  final String host;
  final int? port;
  final String rootPath;
  final String identity;
  final String entryPath;
  final String itemUri;
  final String playbackUrl;

  const SourceIdentity({
    required this.protocol,
    required this.host,
    required this.port,
    required this.rootPath,
    required this.identity,
    required this.entryPath,
    required this.itemUri,
    required this.playbackUrl,
  });

  factory SourceIdentity._fromJson(Map<String, dynamic> json) => SourceIdentity(
        protocol: json['protocol']?.toString() ?? '',
        host: json['host']?.toString() ?? '',
        port: (json['port'] as num?)?.toInt(),
        rootPath: json['root_path']?.toString() ?? '/',
        identity: json['identity']?.toString() ?? '',
        entryPath: json['entry_path']?.toString() ?? '/',
        itemUri: json['item_uri']?.toString() ?? '',
        playbackUrl: json['playback_url']?.toString() ?? '',
      );
}

/// 交给 Rust 的一个文件条目；[path] 必须是相对源根的路径。
class ScanEntry {
  final String path;
  final int size;
  final int modified;

  const ScanEntry({
    required this.path,
    this.size = 0,
    this.modified = 0,
  });
}

/// 上一轮入库的条目（用于保留刮削状态）。
class ExistingEntry {
  final String id;
  final String sourceId;
  final String? scrape;
  final Map<String, dynamic>? metadata;

  const ExistingEntry({
    required this.id,
    this.sourceId = '',
    this.scrape,
    this.metadata,
  });
}

class IndexedEntry {
  final String id;
  final String sourceId;
  final String sourceKind;
  final String identity;
  final String path;
  final String relativePath;
  final String title;
  final int? year;
  final int? season;
  final int? episode;
  final String kind;
  final int sizeBytes;
  final int modified;
  final String scrape;
  final Map<String, dynamic>? metadata;
  final String playbackUrl;
  final int addedAt;

  const IndexedEntry({
    required this.id,
    required this.sourceId,
    required this.sourceKind,
    required this.identity,
    required this.path,
    required this.relativePath,
    required this.title,
    required this.year,
    required this.season,
    required this.episode,
    required this.kind,
    required this.sizeBytes,
    required this.modified,
    required this.scrape,
    required this.metadata,
    required this.playbackUrl,
    required this.addedAt,
  });

  factory IndexedEntry._fromJson(Map<String, dynamic> json) => IndexedEntry(
        id: json['id']?.toString() ?? '',
        sourceId: json['source_id']?.toString() ?? '',
        sourceKind: json['source_kind']?.toString() ?? '',
        identity: json['identity']?.toString() ?? '',
        path: json['path']?.toString() ?? '',
        relativePath: json['relative_path']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        year: (json['year'] as num?)?.toInt(),
        season: (json['season'] as num?)?.toInt(),
        episode: (json['episode'] as num?)?.toInt(),
        kind: json['kind']?.toString() ?? 'Unknown',
        sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
        modified: (json['modified'] as num?)?.toInt() ?? 0,
        scrape: json['scrape']?.toString() ?? 'Pending',
        metadata: json['metadata'] is Map
            ? Map<String, dynamic>.from(json['metadata'] as Map)
            : null,
        playbackUrl: json['playback_url']?.toString() ?? '',
        addedAt: (json['added_at'] as num?)?.toInt() ?? 0,
      );

  bool get isEpisode => kind == 'Episode';
  String get displayTitle => title.isNotEmpty ? title : relativePath;
}

class ScanCounts {
  final int scanned;
  final int added;
  final int skipped;
  final int total;
  final int ignored;

  const ScanCounts({
    required this.scanned,
    required this.added,
    required this.skipped,
    required this.total,
    required this.ignored,
  });

  @override
  String toString() =>
      '新增 $added，复用 $skipped，忽略 $ignored，库中共 $total 条';
}

class LibraryScanOutcome {
  final String sourceIdentity;
  final List<IndexedEntry> items;
  final ScanCounts summary;

  const LibraryScanOutcome({
    required this.sourceIdentity,
    required this.items,
    required this.summary,
  });

  factory LibraryScanOutcome._fromJson(Map<String, dynamic> json) {
    final summary = (json['summary'] as Map?) ?? const {};
    return LibraryScanOutcome(
      sourceIdentity: json['sourceIdentity']?.toString() ?? '',
      items: [
        for (final item in (json['items'] as List? ?? const []))
          IndexedEntry._fromJson(Map<String, dynamic>.from(item as Map)),
      ],
      summary: ScanCounts(
        scanned: (summary['scanned'] as num?)?.toInt() ?? 0,
        added: (summary['added'] as num?)?.toInt() ?? 0,
        skipped: (summary['skipped'] as num?)?.toInt() ?? 0,
        total: (summary['total'] as num?)?.toInt() ?? 0,
        ignored: (summary['ignored'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}
