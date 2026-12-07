import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_card.dart';
import '../../../player/playback_request.dart';
import '../../../player/playback_router.dart';
import '../../../player_window/desktop_player_window.dart';
import '../services/quark_drive_service.dart';
import '../services/quark_proxy_server.dart';

class QuarkDriveBrowserPage extends StatefulWidget {
  const QuarkDriveBrowserPage({super.key});

  @override
  State<QuarkDriveBrowserPage> createState() => _QuarkDriveBrowserPageState();
}

class _QuarkDriveBrowserPageState extends State<QuarkDriveBrowserPage> {
  final _drive = QuarkDriveService();
  final List<(String fid, String name)> _breadcrumbs = [('0', '全部文件')];
  List<QuarkDriveEntry> _entries = const [];
  bool _isLoading = true;
  bool _isResolving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await _drive.listMyDriveFiles(
        pdirFid: _breadcrumbs.last.$1,
      );
      if (!mounted) return;
      setState(() {
        _entries = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _openEntry(QuarkDriveEntry entry) async {
    if (entry.isDir) {
      setState(() => _breadcrumbs.add((entry.fid, entry.fileName)));
      await _loadCurrent();
      return;
    }
    if (!entry.isVideo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂仅支持播放视频文件')),
      );
      return;
    }
    if (_isResolving) return;
    setState(() => _isResolving = true);
    try {
      final stream = await _drive.resolvePlayUrlForMyFile(
        entry.fid,
        fileName: entry.fileName,
      );
      if (!mounted) return;
      final videos = _entries.where((e) => e.isVideo).toList(growable: false);
      List<PlaybackPlaylistItem>? playlist;
      int? playlistIndex;
      if (videos.length > 1) {
        final idx = videos.indexWhere((e) => e.fid == entry.fid);
        final items = <PlaybackPlaylistItem>[];
        for (var i = 0; i < videos.length; i++) {
          final v = videos[i];
          final itemUrl = i == idx
              ? stream.url
              : await QuarkProxyServer.instance.registerLazyEpisode(
                  fileName: v.fileName,
                  resolve: () async {
                    final s = await _drive.resolvePlayUrlForMyFile(
                      v.fid,
                      fileName: v.fileName,
                    );
                    return (url: s.url, headers: s.headers);
                  },
                );
          items.add(PlaybackPlaylistItem(
            url: itemUrl,
            title: v.fileName,
            httpHeaders:
                i == idx && stream.headers.isNotEmpty ? stream.headers : null,
            profile: PlaybackRouter.inferFromNameAndUrl(v.fileName, itemUrl),
          ));
        }
        playlist = items;
        playlistIndex = idx >= 0 ? idx : 0;
      }
      if (!mounted) return;
      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: stream.url,
        title: entry.fileName,
        httpHeaders: stream.headers.isEmpty ? null : stream.headers,
        profile: PlaybackRouter.inferFromNameAndUrl(entry.fileName, stream.url),
        playlist: playlist,
        playlistIndex: playlistIndex,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('获取夸克播放地址失败：$e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isResolving = false);
      }
    }
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var val = bytes.toDouble();
    var idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return '${val.toStringAsFixed(idx == 0 ? 0 : 1)} ${units[idx]}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('我的夸克网盘'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (_breadcrumbs.length > 1)
            IconButton(
              tooltip: '返回上一级',
              onPressed: () {
                setState(() => _breadcrumbs.removeLast());
                _loadCurrent();
              },
              icon: const Icon(Icons.drive_folder_upload_rounded),
            ),
          IconButton(
            tooltip: '刷新',
            onPressed: _loadCurrent,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignSystem.space4,
                  vertical: DesignSystem.space2,
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < _breadcrumbs.length; i++) ...[
                      if (i > 0)
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: scheme.onSurface.withValues(alpha: 0.4),
                        ),
                      ActionChip(
                        label: Text(_breadcrumbs[i].$2),
                        onPressed: i == _breadcrumbs.length - 1
                            ? null
                            : () {
                                setState(() {
                                  _breadcrumbs.removeRange(
                                      i + 1, _breadcrumbs.length);
                                });
                                _loadCurrent();
                              },
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: _isLoading
                    ? Center(
                        child: CircularProgressIndicator(color: scheme.primary),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _error!,
                                    style: TextStyle(color: scheme.error),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: _loadCurrent,
                                    child: const Text('重试'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _entries.isEmpty
                            ? Center(
                                child: Text(
                                  '当前目录为空',
                                  style: TextStyle(
                                    color: scheme.onSurface
                                        .withValues(alpha: 0.55),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(DesignSystem.space4),
                                itemCount: _entries.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: DesignSystem.space2),
                                itemBuilder: (context, index) {
                                  final item = _entries[index];
                                  return BovaCard(
                                    onTap: () => _openEntry(item),
                                    padding: const EdgeInsets.all(
                                      DesignSystem.space4,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          item.isDir
                                              ? Icons.folder_rounded
                                              : item.isVideo
                                                  ? Icons.movie_outlined
                                                  : Icons.insert_drive_file_outlined,
                                          color: item.isDir
                                              ? Colors.amber
                                              : item.isVideo
                                                  ? scheme.primary
                                                  : scheme.onSurface
                                                      .withValues(alpha: 0.5),
                                        ),
                                        const SizedBox(width: DesignSystem.space3),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.fileName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: DesignSystem.textBase,
                                                  fontWeight:
                                                      DesignSystem.weightMedium,
                                                  color: scheme.onSurface,
                                                ),
                                              ),
                                              if (!item.isDir && item.size > 0)
                                                Text(
                                                  _formatSize(item.size),
                                                  style: TextStyle(
                                                    fontSize: DesignSystem.textXs,
                                                    color: scheme.onSurface
                                                        .withValues(alpha: 0.55),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          item.isDir
                                              ? Icons.chevron_right_rounded
                                              : Icons.play_arrow_rounded,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.55),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
              ),
            ],
          ),
          if (_isResolving)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black38,
                child: Center(
                  child: BovaCard(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: scheme.primary),
                        const SizedBox(height: 12),
                        const Text('正在获取夸克高清播放地址...'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
