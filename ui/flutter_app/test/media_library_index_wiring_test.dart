import 'dart:io';

import 'package:bova_player_flutter/features/media_library/pages/indexed_library_page.dart';
import 'package:bova_player_flutter/features/media_library/services/media_library_index.dart';
import 'package:bova_player_flutter/features/media_library/services/rust_library_bridge.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 端到端接线验证：真实本地目录 → Rust 扫描 → 索引持久化 → 页面渲染 → 播放回调。
final bool _rustSkipped = Platform.environment['BOVA_FFI_LIBRARY'] == null;

/// testWidgets 只接受 bool?；缺真实库时直接跳过而不是伪通过。
final bool _rustSkip = Platform.environment['BOVA_FFI_LIBRARY'] == null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('bova-index-e2e');
    // 真实文件：大小/时间来自文件系统，而不是手写常量。
    await File('${tempDir.path}/Inception.2010.1080p.BluRay.x264-GROUP.mkv')
        .writeAsBytes(List<int>.filled(4096, 7));
    await Directory('${tempDir.path}/Show').create();
    await File('${tempDir.path}/Show/S01E02.1080p.mkv')
        .writeAsBytes(List<int>.filled(2048, 3));
    // 字幕不是视频，不能被索引进库。
    await File('${tempDir.path}/Show/S01E02.srt')
        .writeAsString('1\n00:00:01,000 --> 00:00:02,000\nhi\n');
  });

  tearDown(() async {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('real local files become Rust-indexed entries and persist', () async {
    final index = MediaLibraryIndex();
    final entries = <ScanEntry>[];
    for (final entity in tempDir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final stat = entity.statSync();
      entries.add(ScanEntry(
        path: entity.path.substring(tempDir.path.length + 1),
        size: stat.size,
        modified: stat.modified.millisecondsSinceEpoch ~/ 1000,
      ));
    }

    final outcome = await index.ingest(
      sourceKind: 'local',
      sourceId: 'local-fixture',
      root: tempDir.path,
      entries: entries,
    );

    expect(outcome, isNotNull,
        reason: '${index.lastError} / bridge: ${RustLibraryBridge.lastError}');
    expect(outcome!.summary.added, 2, reason: '字幕必须被忽略: ${outcome.summary}');
    expect(outcome.summary.ignored, 1);
    expect(index.length, 2);
    expect(outcome.items.every((i) => i.playbackUrl.startsWith('file://')),
        isTrue);
    final episode =
        outcome.items.firstWhere((i) => i.relativePath.contains('S01E02'));
    expect(episode.season, 1);
    expect(episode.episode, 2);
    expect(episode.sourceId, 'local-fixture');

    // 重新加载：条目与 id 必须完全一致，说明落盘的正是 Rust 的身份。
    final reloaded = MediaLibraryIndex();
    await reloaded.load();
    expect(reloaded.length, 2);
    expect(reloaded.byId(episode.id)?.playbackUrl, episode.playbackUrl);

    // 再扫一次：全部复用，不产生重复条目。
    final second = await reloaded.ingest(
      sourceKind: 'local',
      sourceId: 'local-fixture',
      root: tempDir.path,
      entries: entries,
    );
    expect(second!.summary.added, 0);
    expect(second.summary.skipped, 2);
    expect(reloaded.length, 2);
  }, skip: _rustSkip);

  testWidgets('indexed library page renders and plays through Rust urls',
      (tester) async {
    final index = MediaLibraryIndex();
    await index.ingest(
      sourceKind: 'local',
      sourceId: 'local-fixture',
      root: tempDir.path,
      entries: const [
        ScanEntry(
            path: 'Inception.2010.1080p.BluRay.x264-GROUP.mkv',
            size: 4096,
            modified: 1700000000),
        ScanEntry(
            path: 'Show/S01E02.1080p.mkv', size: 2048, modified: 1700000100),
      ],
    );
    var scanned = 0;
    String? playedUrl;

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: IndexedLibraryPage(
          index: index,
          onScan: () async => scanned++,
          onPlay: (entry) => playedUrl = entry.playbackUrl,
          // 显示返回头（其中包含「Rust 索引」状态）
          onExit: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Rust 索引'), findsOneWidget);
    expect(find.text('共 2 条'), findsOneWidget);
    expect(find.text('Inception'), findsOneWidget);

    await tester.tap(find.text('Inception'));
    await tester.pump();
    expect(playedUrl, isNotNull);
    expect(playedUrl, startsWith('file://'));
    expect(playedUrl!.endsWith('Inception.2010.1080p.BluRay.x264-GROUP.mkv'),
        isTrue);

    await tester.tap(find.text('扫描'));
    await tester.pump();
    expect(scanned, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: _rustSkip);
}
