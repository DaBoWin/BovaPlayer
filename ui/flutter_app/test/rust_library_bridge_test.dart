import 'dart:io';

import 'package:bova_player_flutter/features/media_library/services/rust_library_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

/// 这些用例直接调用真实的 `libbova_ffi.dylib`：
/// `MediaId`、来源身份和扫描合并都由 Rust 计算，Dart 侧不再有第二份实现。
void main() {
  group('real Rust library index C ABI', () {
    test('source identity separates hosts and keeps Unicode paths', () {
      expect(RustLibraryBridge.isAvailable, isTrue,
          reason: RustLibraryBridge.lastError);

      final a = RustLibraryBridge.resolveSource(
        root: 'smb://nas-a.local/share/电影',
        entry: '预告.mkv',
      );
      final b = RustLibraryBridge.resolveSource(
        root: 'smb://nas-b.local/share/电影',
        entry: '预告.mkv',
      );
      expect(a, isNotNull);
      expect(b, isNotNull);
      expect(a!.protocol, 'smb');
      expect(a.host, 'nas-a.local');
      expect(a.rootPath, '/share/电影');
      expect(a.entryPath, '/share/电影/预告.mkv');
      expect(a.playbackUrl, 'smb://nas-a.local/share/电影/预告.mkv');
      expect(b!.itemUri, isNot(a.itemUri), reason: '不同主机的同名文件必须区分');

      final local = RustLibraryBridge.resolveSource(
        root: '/tmp/fixtures',
        entry: 'a.mkv',
      );
      expect(local!.playbackUrl, 'file:///tmp/fixtures/a.mkv');
    });

    test('unsupported protocol is an explicit error, not a silent local path', () {
      expect(
        RustLibraryBridge.resolveSource(root: 'gopher://example/x'),
        isNull,
      );
      expect(RustLibraryBridge.lastError, contains('不支持的协议'));
    });

    test('scan indexes videos, ignores sidecars, keeps stable ids', () {
      final first = RustLibraryBridge.scan(
        sourceKind: 'local',
        sourceId: 'local-1',
        root: '/tmp/fixtures',
        entries: const [
          ScanEntry(path: 'Movies/Inception.2010.1080p.BluRay.mkv', size: 100, modified: 1000),
          ScanEntry(path: 'Show/S01E05.mkv', size: 300, modified: 3000),
          ScanEntry(path: 'Show/S01E05.srt', size: 20, modified: 3000),
        ],
      );
      expect(first, isNotNull, reason: RustLibraryBridge.lastError);
      expect(first!.summary.added, 2);
      expect(first.summary.ignored, 1);
      expect(first.items.map((i) => i.relativePath), [
        'Movies/Inception.2010.1080p.BluRay.mkv',
        'Show/S01E05.mkv',
      ]);
      final inception = first.items.first;
      expect(inception.title, 'Inception');
      expect(inception.year, 2010);
      expect(inception.sourceId, 'local-1');
      expect(inception.playbackUrl, startsWith('file:///tmp/fixtures/Movies/'));
      final second0Id = first.items.last.id;
      expect(first.items.last.season, 1);
      expect(first.items.last.episode, 5);

      final second = RustLibraryBridge.scan(
        sourceKind: 'local',
        sourceId: 'local-1',
        root: '/tmp/fixtures',
        entries: const [
          ScanEntry(path: 'Movies/Inception.2010.1080p.BluRay.mkv', size: 100, modified: 1000),
          ScanEntry(path: 'Show/S01E05.mkv', size: 300, modified: 3000),
        ],
        existing: [
          ExistingEntry(
            id: inception.id,
            sourceId: 'local-1',
            scrape: 'matched',
            metadata: const {'tmdbId': 27205, 'displayTitle': 'Inception'},
          ),
          // 第二个条目也必须出现在 existing 里，否则它会被当作新条目。
          ExistingEntry(id: second0Id, sourceId: 'local-1'),
        ],
      );
      expect(second!.summary.added, 0, reason: '${second.summary}');
      expect(second.summary.skipped, 2);
      final kept = second.items.firstWhere((i) => i.id == inception.id);
      expect(kept.scrape, 'Matched');
      expect(kept.metadata?['tmdb_id'], 27205);
    });

    test('replaced file gets a new id and drops stale metadata', () {
      const entries = [
        ScanEntry(path: 'a.mkv', size: 10, modified: 100),
      ];
      final first = RustLibraryBridge.scan(
        sourceKind: 'smb',
        sourceId: 'nas-1',
        root: 'smb://nas/Media',
        entries: entries,
      )!;
      final replaced = RustLibraryBridge.scan(
        sourceKind: 'smb',
        sourceId: 'nas-1',
        root: 'smb://nas/Media',
        entries: const [ScanEntry(path: 'a.mkv', size: 11, modified: 100)],
        existing: [
          ExistingEntry(
            id: first.items.single.id,
            sourceId: 'nas-1',
            scrape: 'matched',
          ),
        ],
      )!;
      expect(replaced.items.single.id, isNot(first.items.single.id));
      expect(replaced.items.single.scrape, 'Pending');
      expect(replaced.summary.added, 1);
    });

    test('declared source kind must match the root protocol', () {
      expect(
        RustLibraryBridge.scan(
          sourceKind: 'smb',
          sourceId: 'x',
          root: '/local/path',
          entries: const [ScanEntry(path: 'a.mkv')],
        ),
        isNull,
      );
      expect(RustLibraryBridge.lastError, contains('does not match'));
    });
  }, skip: Platform.environment['BOVA_FFI_LIBRARY'] == null
      ? 'Set BOVA_FFI_LIBRARY to test a real built Rust library.'
      : false);
}
