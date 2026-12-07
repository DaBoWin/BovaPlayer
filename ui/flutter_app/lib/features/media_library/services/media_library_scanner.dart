import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/network_file.dart';
import '../models/media_source.dart';
import 'media_library_index.dart';
import 'rust_library_bridge.dart';

/// 媒体库扫描器：把各数据源的目录树写入索引。
///
/// 只负责「列出目录 + 归一化相对路径」；`MediaId`、来源身份、标题解析和
/// 刮削状态保留全部由 Rust 决定，因此同一文件在任意入口都得到同一 id。
class MediaLibraryScanner {
  final MediaLibraryIndex index;

  MediaLibraryScanner({required this.index});

  ScanCounts? _lastCounts;
  String? _lastSourceIdentity;

  /// 最近一次扫描的计数（来自 Rust）
  ScanCounts? get lastCounts => _lastCounts;

  /// 最近一次扫描使用的来源身份（Rust `SourceUri::identity`）
  String? get lastSourceIdentity => _lastSourceIdentity;

  /// 扫描一个源的全部视频文件。
  ///
  /// [files] 可以是当前目录条目，也可以是递归展开后的完整列表；
  /// [rootPath] 必须是该源的根（本地路径或 `scheme://host[:port]/path`），
  /// 条目路径相对它计算，否则来源身份会随浏览位置漂移。
  Future<LibraryScanOutcome?> ingestFiles({
    required List<NetworkFile> files,
    required String rootPath,
    required MediaSource source,
    List<NetworkFile>? recursiveFiles,
  }) async {
    final allFiles = recursiveFiles ?? files;
    final entries = <ScanEntry>[];

    for (final file in allFiles) {
      if (file.isDirectory) continue;
      // 用 NetworkFile.path（各协议返回的真实相对/绝对路径），而不是拼接 root+name。
      final relative = _relativePath(file.path, rootPath);
      if (relative.isEmpty) continue;
      entries.add(
        ScanEntry(
          path: relative,
          size: file.size,
          modified: file.modified?.millisecondsSinceEpoch != null
              ? file.modified!.millisecondsSinceEpoch ~/ 1000
              : 0,
        ),
      );
    }

    final outcome = await index.ingest(
      sourceKind: _kindOf(source),
      sourceId: source.id,
      root: rootPath,
      entries: entries,
    );

    _lastCounts = outcome?.summary;
    _lastSourceIdentity = outcome?.sourceIdentity;
    if (outcome == null) {
      debugPrint('[MediaLibraryScanner] 扫描失败: ${index.lastError}');
    } else {
      debugPrint(
        '[MediaLibraryScanner] $rootPath → ${outcome.sourceIdentity} '
        '${outcome.summary}',
      );
    }
    return outcome;
  }

  Future<LibraryScanOutcome?> ingestRecursive({
    required List<NetworkFile> allFiles,
    required String rootPath,
    required MediaSource source,
  }) {
    return ingestFiles(
      files: allFiles,
      rootPath: rootPath,
      source: source,
      recursiveFiles: allFiles,
    );
  }

  static String _kindOf(MediaSource source) {
    switch (source.type) {
      case SourceType.emby:
        return 'http';
      case SourceType.ftp:
        return 'ftp';
      case SourceType.smb:
        return 'smb';
    }
  }

  /// 来源的根：网络源用 `protocol://host[:port]/share`，本地目录直接给路径。
  ///
  /// 这里只用主机名与共享名，**不含用户名与密码**，所以来源身份可以安全落盘。
  static String rootFor(MediaSource source) {
    if (source.type == SourceType.emby) {
      return source.url;
    }
    final uri = Uri.tryParse(source.url);
    final host = uri?.host ?? '';
    if (host.isEmpty) return source.url;
    final scheme = source.type == SourceType.smb ? 'smb' : 'ftp';
    final port = uri?.hasPort == true ? ':${uri!.port}' : '';
    final share = (source.shareName ?? '').trim();
    final sharePath = share.isEmpty ? '' : '/${share.replaceAll(RegExp(r'^/+'), '')}';
    return '$scheme://$host$port$sharePath';
  }

  /// 把协议返回的路径归一化成「相对源根」的形式。
  ///
  /// 不同协议的 `NetworkFile.path` 形态不同：SMB 常见 `share/dir/file.mkv`，
  /// FTP 常见 `/dir/file.mkv`。这里只做裁剪，不做路径猜测。
  static String _relativePath(String path, String rootPath) {
    var p = path.replaceAll('\\', '/').trim();
    final root = rootPath.replaceAll('\\', '/').trim();
    final rootWithSlash = root.endsWith('/') ? root : '$root/';
    if (p.startsWith(rootWithSlash)) {
      p = p.substring(rootWithSlash.length);
    } else if (p == root) {
      return '';
    }
    return p.replaceFirst(RegExp(r'^/+'), '');
  }
}
