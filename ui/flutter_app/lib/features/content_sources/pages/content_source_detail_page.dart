import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_card.dart';
import '../../../player/playback_request.dart';
import '../../../player/playback_router.dart';
import '../../../player_window/desktop_player_window.dart';
import '../../quark/pages/cloud_drive_login_dialogs.dart';
import '../../quark/pages/quark_login_dialog.dart';
import '../../quark/services/cloud_drive_services.dart';
import '../../quark/services/quark_auth_service.dart';
import '../../quark/services/quark_drive_service.dart';
import '../../quark/services/quark_proxy_server.dart';
import '../models/content_item.dart';
import '../models/content_source.dart';
import '../services/content_source_client.dart';
import '../widgets/content_poster_image.dart';

class ContentSourceDetailPage extends StatefulWidget {
  const ContentSourceDetailPage({
    super.key,
    required this.source,
    required this.item,
    required this.client,
  });

  final ContentSource source;
  final ContentItem item;
  final ContentSourceClient client;

  @override
  State<ContentSourceDetailPage> createState() =>
      _ContentSourceDetailPageState();
}

class _ContentSourceDetailPageState extends State<ContentSourceDetailPage> {
  late ContentItem _item;
  bool _isLoading = false;
  bool _isResolvingPlay = false;
  int _selectedLineIndex = 0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    if (_item.playLines.isEmpty) {
      _loadDetail();
    } else {
      _selectedLineIndex = _preferredPlayLineIndex(_item.playLines);
    }
  }

  int _preferredPlayLineIndex(List<ContentPlayLine> lines) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lowerName = line.name.toLowerCase();
      final firstUrl = line.episodes.firstOrNull?.url.toLowerCase() ?? '';
      if (lowerName.contains('m3u8') ||
          firstUrl.contains('.m3u8') ||
          firstUrl.contains('.mp4')) {
        return i;
      }
    }
    // 若用户未登录夸克，自动优先选中免登录免配置的 UC网盘 或 123云盘 线路
    if (!QuarkAuthService.instance.isLoggedIn) {
      final ucIdx = lines.indexWhere((l) => l.id == 'uc');
      if (ucIdx >= 0) return ucIdx;
      final pan123Idx = lines.indexWhere((l) => l.id == 'pan123');
      if (pan123Idx >= 0) return pan123Idx;
    }
    return 0;
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final detailed = await widget.client.fetchDetail(widget.source, _item);
      if (!mounted) return;
      setState(() {
        _item = detailed;
        _selectedLineIndex = _preferredPlayLineIndex(detailed.playLines);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _playEpisode(ContentEpisode episode) async {
    if (_isResolvingPlay) return;
    // 仅夸克需要登录转存；UC 与 123 均支持免登录、免配置直接播放！
    if (QuarkDriveService.isQuarkShareUrl(episode.url) &&
        !QuarkAuthService.instance.isLoggedIn) {
      final loggedIn = await QuarkLoginDialog.show(context);
      if (loggedIn != true || !mounted) return;
      await _loadDetail();
      if (!mounted) return;
    }

    setState(() => _isResolvingPlay = true);
    try {
      ResolvedPlayStream resolved;
      try {
        resolved = await widget.client.resolvePlayableUrl(
          widget.source,
          _item,
          episode,
        );
      } on UcAuthRequiredException {
        if (!mounted) return;
        setState(() => _isResolvingPlay = false);
        final loggedIn = await UcLoginDialog.show(context);
        if (loggedIn != true || !mounted) return;
        setState(() => _isResolvingPlay = true);
        resolved = await widget.client.resolvePlayableUrl(
          widget.source,
          _item,
          episode,
        );
      } on Pan123AuthRequiredException {
        if (!mounted) return;
        setState(() => _isResolvingPlay = false);
        final loggedIn = await Pan123LoginDialog.show(context);
        if (loggedIn != true || !mounted) return;
        setState(() => _isResolvingPlay = true);
        resolved = await widget.client.resolvePlayableUrl(
          widget.source,
          _item,
          episode,
        );
      }

      if (!mounted) return;
      final isCloud = ContentSourceClient.isCloudShareEpisode(episode.url);
      final profile = isCloud
          ? PlaybackRouter.inferFromNameAndUrl(episode.title, resolved.url)
          : const PlaybackProfile(requiresSubtitleRendering: true);
      final lines = _item.playLines;
      final safeLineIdx = lines.isEmpty
          ? 0
          : _selectedLineIndex.clamp(0, lines.length - 1);
      final lineEpisodes =
          lines.isEmpty ? const <ContentEpisode>[] : lines[safeLineIdx].episodes;

      List<PlaybackPlaylistItem>? playlist;
      int? playlistIndex;
      if (lineEpisodes.length > 1) {
        var idx = lineEpisodes.indexOf(episode);
        if (idx < 0) {
          idx = lineEpisodes.indexWhere((e) => e.url == episode.url);
        }
        if (idx < 0) idx = 0;

        final items = <PlaybackPlaylistItem>[];
        for (var i = 0; i < lineEpisodes.length; i++) {
          final targetEp = lineEpisodes[i];
          final epIsCloud =
              ContentSourceClient.isCloudShareEpisode(targetEp.url);
          String itemUrl;
          Map<String, String>? itemHeaders;

          if (i == idx) {
            itemUrl = resolved.url;
            itemHeaders = resolved.headers.isEmpty ? null : resolved.headers;
          } else if (!epIsCloud &&
              (widget.source.type == ContentSourceType.vod ||
                  widget.source.type == ContentSourceType.m3u) &&
              (targetEp.url.trim().startsWith('http://') ||
                  targetEp.url.trim().startsWith('https://'))) {
            itemUrl = targetEp.url.trim();
            itemHeaders = resolved.headers.isEmpty ? null : resolved.headers;
          } else {
            // 网盘剧集（夸克 / UC / 123）及 WeBox JS 剧集注册本地按需懒解析代理地址，
            // 支持在 macOS/Windows 独立子窗口及 Android MPV 内直接显示「选集 / 上一集 / 下一集」！
            final capturedSource = widget.source;
            final capturedItem = _item;
            // 夸克 / UC / 123 网盘剧集统一接入多线程分片预取加速（跟随全局加速开关）
            final useMultiThread =
                epIsCloud && QuarkAuthService.instance.proxyEnabled;
            itemUrl = await QuarkProxyServer.instance.registerLazyEpisode(
              fileName: targetEp.title,
              multiThread: useMultiThread,
              resolve: () async {
                final r = await widget.client.resolvePlayableUrl(
                  capturedSource,
                  capturedItem,
                  targetEp,
                );
                return (url: r.url, headers: r.headers);
              },
            );
            itemHeaders = const <String, String>{};
          }

          final epProfile = epIsCloud
              ? PlaybackRouter.inferFromNameAndUrl(targetEp.title, itemUrl)
              : const PlaybackProfile(requiresSubtitleRendering: true);

          items.add(PlaybackPlaylistItem(
            url: itemUrl,
            title: '${_item.title} · ${targetEp.title}',
            httpHeaders: itemHeaders,
            profile: epProfile,
          ));
        }
        playlist = items;
        playlistIndex = idx;
      }
      if (!mounted) return;

      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: resolved.url,
        title: '${_item.title} · ${episode.title}',
        httpHeaders: resolved.headers.isEmpty ? null : resolved.headers,
        profile: profile,
        playlist: playlist,
        playlistIndex: playlistIndex,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('解析播放地址失败：$e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isResolvingPlay = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = _item.playLines;
    final safeLineIdx = lines.isEmpty
        ? 0
        : _selectedLineIndex.clamp(0, lines.length - 1);
    final episodes =
        lines.isEmpty ? const <ContentEpisode>[] : lines[safeLineIdx].episodes;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Text(_item.title),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              DesignSystem.space5,
              DesignSystem.space3,
              DesignSystem.space5,
              DesignSystem.space10,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BovaCard(
                      padding: const EdgeInsets.all(DesignSystem.space5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius:
                                BorderRadius.circular(DesignSystem.radiusLg),
                            child: SizedBox(
                              width: DesignSystem.isMobile(context) ? 110 : 156,
                              height:
                                  DesignSystem.isMobile(context) ? 158 : 224,
                              child: ContentPosterImage(
                                url: _item.posterUrl,
                                decode: _item.posterDecode,
                                headers: _item.headers,
                                placeholderIconSize: 42,
                              ),
                            ),
                          ),
                          const SizedBox(width: DesignSystem.space5),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    _MetaTag(label: widget.source.name),
                                    if (_item.remarks != null)
                                      _MetaTag(label: _item.remarks!),
                                    if (_item.year != null)
                                      _MetaTag(label: _item.year!),
                                    if (_item.area != null)
                                      _MetaTag(label: _item.area!),
                                    if (_item.score != null)
                                      _MetaTag(label: '★ ${_item.score}'),
                                  ],
                                ),
                                const SizedBox(height: DesignSystem.space3),
                                Text(
                                  _item.title,
                                  style: TextStyle(
                                    fontSize: DesignSystem.text2xl,
                                    fontWeight: DesignSystem.weightBold,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                if (_item.director != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    '导演：${_item.director}',
                                    style: TextStyle(
                                      fontSize: DesignSystem.textXs,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.7),
                                    ),
                                  ),
                                ],
                                if (_item.actor != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '主演：${_item.actor}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: DesignSystem.textXs,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.7),
                                    ),
                                  ),
                                ],
                                if (_item.overview != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    _item.overview!,
                                    maxLines: 5,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: DesignSystem.textSm,
                                      height: 1.55,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.8),
                                    ),
                                  ),
                                ],
                                if (episodes.isNotEmpty) ...[
                                  const SizedBox(height: DesignSystem.space4),
                                  FilledButton.icon(
                                    onPressed: () =>
                                        _playEpisode(episodes.first),
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: Text('立即播放 · ${episodes.first.title}'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: DesignSystem.space5),
                    if (_isLoading)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(DesignSystem.space8),
                          child: CircularProgressIndicator(color: scheme.primary),
                        ),
                      )
                    else if (_errorMessage != null)
                      BovaCard(
                        padding: const EdgeInsets.all(DesignSystem.space5),
                        child: Column(
                          children: [
                            Text(
                              _errorMessage!,
                              style: TextStyle(color: scheme.error),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _loadDetail,
                              child: const Text('重试加载剧集'),
                            ),
                          ],
                        ),
                      )
                    else if (lines.isEmpty)
                      BovaCard(
                        padding: const EdgeInsets.all(DesignSystem.space5),
                        child: Center(
                          child: Text(
                            '未解析到可播放线路',
                            style: TextStyle(
                              color: scheme.onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                      )
                    else ...[
                      Text(
                        '播放线路',
                        style: TextStyle(
                          fontSize: DesignSystem.textBase,
                          fontWeight: DesignSystem.weightSemibold,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < lines.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              ChoiceChip(
                                label: Text(
                                  '${lines[i].name} (${lines[i].episodes.length})',
                                ),
                                selected: safeLineIdx == i,
                                onSelected: (_) =>
                                    setState(() => _selectedLineIndex = i),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      Text(
                        '选集列表',
                        style: TextStyle(
                          fontSize: DesignSystem.textBase,
                          fontWeight: DesignSystem.weightSemibold,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: episodes.map((ep) {
                          return ActionChip(
                            label: Text(ep.title),
                            onPressed: () => _playEpisode(ep),
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_isResolvingPlay)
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
                        const Text('正在解析视频流地址...'),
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

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: DesignSystem.textXs,
          color: scheme.onSurface.withValues(alpha: 0.78),
        ),
      ),
    );
  }
}
