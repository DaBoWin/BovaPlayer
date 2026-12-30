import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../player/playback_request.dart';
import '../../../player/playback_router.dart';
import '../../../player_window/desktop_player_window.dart';
import '../../discover/widgets/discover_empty_state.dart';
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
  String? _resolvingEpisodeTitle;
  int _selectedLineIndex = 0;
  bool _reverseOrder = false;
  bool _overviewExpanded = false;
  String _episodeFilter = '';
  final _episodeFilterController = TextEditingController();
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

  @override
  void dispose() {
    _episodeFilterController.dispose();
    super.dispose();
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

    setState(() {
      _isResolvingPlay = true;
      _resolvingEpisodeTitle = episode.title;
    });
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
        setState(() {
          _isResolvingPlay = false;
          _resolvingEpisodeTitle = null;
        });
        final loggedIn = await UcLoginDialog.show(context);
        if (loggedIn != true || !mounted) return;
        setState(() {
          _isResolvingPlay = true;
          _resolvingEpisodeTitle = episode.title;
        });
        resolved = await widget.client.resolvePlayableUrl(
          widget.source,
          _item,
          episode,
        );
      } on Pan123AuthRequiredException {
        if (!mounted) return;
        setState(() {
          _isResolvingPlay = false;
          _resolvingEpisodeTitle = null;
        });
        final loggedIn = await Pan123LoginDialog.show(context);
        if (loggedIn != true || !mounted) return;
        setState(() {
          _isResolvingPlay = true;
          _resolvingEpisodeTitle = episode.title;
        });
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
        setState(() {
          _isResolvingPlay = false;
          _resolvingEpisodeTitle = null;
        });
      }
    }
  }

  List<ContentEpisode> _displayedEpisodes(List<ContentEpisode> raw) {
    final ordered = _reverseOrder ? raw.reversed.toList() : raw;
    final query = _episodeFilter.trim().toLowerCase();
    if (query.isEmpty) return ordered;
    return ordered
        .where((e) => e.title.toLowerCase().contains(query))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMobile = DesignSystem.isMobile(context);
    final hPad = isMobile ? 16.0 : 28.0;
    final lines = _item.playLines;
    final safeLineIdx =
        lines.isEmpty ? 0 : _selectedLineIndex.clamp(0, lines.length - 1);
    final episodes =
        lines.isEmpty ? const <ContentEpisode>[] : lines[safeLineIdx].episodes;
    final filteredEpisodes = _displayedEpisodes(episodes);

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Text(
          _item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(CupertinoIcons.chevron_back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 48),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DetailHeroCard(
                      sourceName: widget.source.name,
                      item: _item,
                      firstEpisode: episodes.firstOrNull,
                      overviewExpanded: _overviewExpanded,
                      onToggleOverview: () => setState(
                          () => _overviewExpanded = !_overviewExpanded),
                      onPlayFirst: episodes.isEmpty
                          ? null
                          : () => _playEpisode(episodes.first),
                    ),
                    const SizedBox(height: 24),
                    if (_isLoading)
                      _DetailLoadingPanel(scheme: scheme)
                    else if (_errorMessage != null)
                      DiscoverEmptyState(
                        tone: DiscoverEmptyTone.error,
                        icon: CupertinoIcons.exclamationmark_triangle,
                        title: '剧集信息加载失败',
                        subtitle: _errorMessage!,
                        actionLabel: '重试加载剧集',
                        actionIcon: CupertinoIcons.refresh,
                        onAction: _loadDetail,
                      )
                    else if (lines.isEmpty)
                      DiscoverEmptyState(
                        icon: CupertinoIcons.play_rectangle,
                        title: '暂未解析到可播放线路',
                        subtitle: '可以尝试重新加载，或返回选择其他内容源。',
                        actionLabel: '重新解析',
                        actionIcon: CupertinoIcons.refresh,
                        onAction: _loadDetail,
                      )
                    else ...[
                      _SectionHeading(
                        title: '播放线路',
                        trailing: Text(
                          '${lines.length} 条线路',
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < lines.length; i++) ...[
                              if (i > 0) const SizedBox(width: 8),
                              _PlayLinePill(
                                line: lines[i],
                                selected: safeLineIdx == i,
                                onTap: () => setState(() {
                                  _selectedLineIndex = i;
                                  _episodeFilter = '';
                                  _episodeFilterController.clear();
                                }),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _SectionHeading(
                        title: '选集列表',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '共 ${episodes.length} 集',
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (episodes.length > 1) ...[
                              const SizedBox(width: 10),
                              _SortTogglePill(
                                reversed: _reverseOrder,
                                onTap: () => setState(
                                    () => _reverseOrder = !_reverseOrder),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (episodes.length > 16) ...[
                        const SizedBox(height: 12),
                        _EpisodeFilterBar(
                          controller: _episodeFilterController,
                          query: _episodeFilter,
                          onChanged: (v) => setState(() => _episodeFilter = v),
                          onClear: () {
                            _episodeFilterController.clear();
                            setState(() => _episodeFilter = '');
                          },
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (filteredEpisodes.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: Text(
                              '没有匹配「$_episodeFilter」的剧集',
                              style: TextStyle(
                                fontSize: 14,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        )
                      else
                        _EpisodeGrid(
                          episodes: filteredEpisodes,
                          onTap: _playEpisode,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_isResolvingPlay)
            _ResolvingOverlay(episodeTitle: _resolvingEpisodeTitle),
        ],
      ),
    );
  }
}

class _DetailHeroCard extends StatelessWidget {
  const _DetailHeroCard({
    required this.sourceName,
    required this.item,
    required this.firstEpisode,
    required this.overviewExpanded,
    required this.onToggleOverview,
    required this.onPlayFirst,
  });

  final String sourceName;
  final ContentItem item;
  final ContentEpisode? firstEpisode;
  final bool overviewExpanded;
  final VoidCallback onToggleOverview;
  final VoidCallback? onPlayFirst;

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 640;
    final radius = BorderRadius.circular(isCompact ? 20 : 24);
    final hasPoster = item.posterUrl != null && item.posterUrl!.startsWith('http');
    final overview = item.overview?.trim() ?? '';

    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xFF14141A),
              child: hasPoster
                  ? ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                      child: Transform.scale(
                        scale: 1.15,
                        child: ContentPosterImage(
                          url: item.posterUrl,
                          decode: item.posterDecode,
                          headers: item.headers,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xD6101015),
                    Color(0xB814141C),
                    Color(0xE80C0C10),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(isCompact ? 18 : 28),
            child: isCompact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _HeroPoster(item: item, width: 108, height: 154),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _HeroTitleMeta(
                              sourceName: sourceName,
                              item: item,
                              compact: true,
                            ),
                          ),
                        ],
                      ),
                      if (overview.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _HeroOverview(
                          overview: overview,
                          expanded: overviewExpanded,
                          onToggle: onToggleOverview,
                        ),
                      ],
                      if (firstEpisode != null && onPlayFirst != null) ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: _PrimaryPlayButton(
                            episode: firstEpisode!,
                            onPressed: onPlayFirst!,
                          ),
                        ),
                      ],
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _HeroPoster(item: item, width: 168, height: 240),
                      const SizedBox(width: 26),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _HeroTitleMeta(
                              sourceName: sourceName,
                              item: item,
                              compact: false,
                            ),
                            if (overview.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _HeroOverview(
                                overview: overview,
                                expanded: overviewExpanded,
                                onToggle: onToggleOverview,
                              ),
                            ],
                            if (firstEpisode != null && onPlayFirst != null) ...[
                              const SizedBox(height: 20),
                              _PrimaryPlayButton(
                                episode: firstEpisode!,
                                onPressed: onPlayFirst!,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _HeroPoster extends StatelessWidget {
  const _HeroPoster({
    required this.item,
    required this.width,
    required this.height,
  });

  final ContentItem item;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.16),
          width: 0.8,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: ContentPosterImage(
          url: item.posterUrl,
          decode: item.posterDecode,
          headers: item.headers,
          placeholderIconSize: 38,
        ),
      ),
    );
  }
}

class _HeroTitleMeta extends StatelessWidget {
  const _HeroTitleMeta({
    required this.sourceName,
    required this.item,
    required this.compact,
  });

  final String sourceName;
  final ContentItem item;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _HeroBadge(label: sourceName, accent: true),
            if (item.score != null && item.score!.isNotEmpty)
              _HeroBadge(label: '★ ${item.score}', gold: true),
            if (item.year != null && item.year!.isNotEmpty)
              _HeroBadge(label: item.year!),
            if (item.area != null && item.area!.isNotEmpty)
              _HeroBadge(label: item.area!),
            if (item.remarks != null && item.remarks!.isNotEmpty)
              _HeroBadge(label: item.remarks!),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: DesignSystem.displayFontFamily,
            fontSize: compact ? 22 : 30,
            height: 1.18,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        if (item.director != null && item.director!.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            '导演：${item.director}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
        ],
        if (item.actor != null && item.actor!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '主演：${item.actor}',
            maxLines: compact ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
        ],
      ],
    );
  }
}

class _HeroOverview extends StatelessWidget {
  const _HeroOverview({
    required this.overview,
    required this.expanded,
    required this.onToggle,
  });

  final String overview;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final isLong = overview.length > 96;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          overview,
          maxLines: expanded ? null : 3,
          overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.55,
            color: Colors.white.withValues(alpha: 0.84),
          ),
        ),
        if (isLong) ...[
          const SizedBox(height: 4),
          GestureDetector(
            onTap: onToggle,
            child: Text(
              expanded ? '收起简介' : '展开全部',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PrimaryPlayButton extends StatelessWidget {
  const _PrimaryPlayButton({
    required this.episode,
    required this.onPressed,
  });

  final ContentEpisode episode;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      ),
      icon: const Icon(CupertinoIcons.play_fill, size: 16),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Text(
          '立即播放 · ${episode.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  const _HeroBadge({
    required this.label,
    this.accent = false,
    this.gold = false,
  });

  final String label;
  final bool accent;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final bg = accent
        ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.28)
        : gold
            ? DesignSystem.accent500.withValues(alpha: 0.24)
            : Colors.white.withValues(alpha: 0.13);
    final border = accent
        ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.5)
        : gold
            ? DesignSystem.accent400.withValues(alpha: 0.45)
            : Colors.white.withValues(alpha: 0.14);
    final fg = gold ? DesignSystem.accent300 : Colors.white;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(color: border, width: 0.7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class _PlayLinePill extends StatefulWidget {
  const _PlayLinePill({
    required this.line,
    required this.selected,
    required this.onTap,
  });

  final ContentPlayLine line;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PlayLinePill> createState() => _PlayLinePillState();
}

class _PlayLinePillState extends State<_PlayLinePill> {
  bool _hovered = false;
  bool _focused = false;

  IconData _lineIcon() {
    final id = widget.line.id?.toLowerCase() ?? '';
    final name = widget.line.name.toLowerCase();
    if (id == 'uc' ||
        id == 'quark' ||
        id == 'pan123' ||
        name.contains('网盘') ||
        name.contains('云盘')) {
      return CupertinoIcons.cloud_fill;
    }
    return CupertinoIcons.play_circle_fill;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = DesignSystem.motion(context);
    final bg = widget.selected
        ? scheme.primary
        : _hovered
            ? scheme.onSurface.withValues(alpha: 0.08)
            : scheme.surfaceContainerHighest;
    final fg = widget.selected ? scheme.onPrimary : scheme.onSurface;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: _focused
                  ? scheme.primary
                  : widget.selected
                      ? Colors.transparent
                      : scheme.outlineVariant.withValues(alpha: 0.7),
              width: _focused ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_lineIcon(), size: 14, color: fg.withValues(alpha: 0.9)),
              const SizedBox(width: 6),
              Text(
                widget.line.name,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: widget.selected
                      ? fg.withValues(alpha: 0.2)
                      : scheme.onSurface.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                ),
                child: Text(
                  '${widget.line.episodes.length}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SortTogglePill extends StatelessWidget {
  const _SortTogglePill({required this.reversed, required this.onTap});

  final bool reversed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.65),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                reversed
                    ? CupertinoIcons.sort_down
                    : CupertinoIcons.sort_up,
                size: 14,
                color: scheme.onSurface,
              ),
              const SizedBox(width: 4),
              Text(
                reversed ? '倒序' : '正序',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeFilterBar extends StatelessWidget {
  const _EpisodeFilterBar({
    required this.controller,
    required this.query,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(color: scheme.onSurface.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Icon(CupertinoIcons.search, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              style: TextStyle(fontSize: 13.5, color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: '筛选剧集名称或集数…',
                hintStyle: TextStyle(
                  fontSize: 13.5,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                ),
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              onChanged: onChanged,
            ),
          ),
          if (query.isNotEmpty)
            IconButton(
              icon: Icon(
                CupertinoIcons.clear_circled_solid,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              onPressed: onClear,
            ),
        ],
      ),
    );
  }
}

class _EpisodeGrid extends StatelessWidget {
  const _EpisodeGrid({
    required this.episodes,
    required this.onTap,
  });

  final List<ContentEpisode> episodes;
  final ValueChanged<ContentEpisode> onTap;

  @override
  Widget build(BuildContext context) {
    final maxTitleLen = episodes.fold<int>(
      0,
      (prev, ep) => ep.title.length > prev ? ep.title.length : prev,
    );
    final isCompactLabels = maxTitleLen <= 14;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = isCompactLabels
            ? (width < 420
                ? 3
                : width < 680
                    ? 4
                    : (width / 138).floor().clamp(4, 7))
            : (width < 600
                ? 1
                : width < 900
                    ? 2
                    : 3);
        const spacing = 10.0;
        final itemWidth = (width - (columns - 1) * spacing) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < episodes.length; i++)
              SizedBox(
                width: itemWidth,
                child: _EpisodeTile(
                  episode: episodes[i],
                  compact: isCompactLabels,
                  onTap: () => onTap(episodes[i]),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _EpisodeTile extends StatefulWidget {
  const _EpisodeTile({
    required this.episode,
    required this.compact,
    required this.onTap,
  });

  final ContentEpisode episode;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_EpisodeTile> createState() => _EpisodeTileState();
}

class _EpisodeTileState extends State<_EpisodeTile> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  String? _extractQualityBadge(String title) {
    final upper = title.toUpperCase();
    if (upper.contains('2160P') || upper.contains('4K')) return '4K';
    if (upper.contains('DV') || upper.contains('DOLBY')) return 'DV';
    if (upper.contains('HDR')) return 'HDR';
    if (upper.contains('1080P')) return '1080P';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cardBg =
        Theme.of(context).cardTheme.color ?? scheme.surfaceContainerHighest;
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);
    final badge =
        widget.compact ? null : _extractQualityBadge(widget.episode.title);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        onHighlightChanged: (v) => setState(() => _pressed = v),
        borderRadius: BorderRadius.circular(12),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: AnimatedScale(
          duration: duration,
          curve: Curves.easeOutCubic,
          scale: _pressed ? 0.98 : 1,
          child: AnimatedContainer(
            duration: duration,
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 12 : 14,
              vertical: widget.compact ? 11 : 12,
            ),
            decoration: BoxDecoration(
              color: highlighted
                  ? scheme.primary.withValues(alpha: 0.10)
                  : cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused
                    ? scheme.primary
                    : highlighted
                        ? scheme.primary.withValues(alpha: 0.45)
                        : scheme.outlineVariant.withValues(alpha: 0.75),
                width: _focused ? 2 : 1,
              ),
            ),
            child: widget.compact
                ? Center(
                    child: Text(
                      widget.episode.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: highlighted ? scheme.primary : scheme.onSurface,
                      ),
                    ),
                  )
                : Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: highlighted
                              ? scheme.primary
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          CupertinoIcons.play_fill,
                          size: 13,
                          color: highlighted
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.episode.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color:
                                highlighted ? scheme.primary : scheme.onSurface,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _DetailLoadingPanel extends StatelessWidget {
  const _DetailLoadingPanel({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 42),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CupertinoActivityIndicator(radius: 13),
          const SizedBox(height: 12),
          Text(
            '正在解析线路与选集…',
            style: TextStyle(
              fontSize: 13.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ResolvingOverlay extends StatelessWidget {
  const _ResolvingOverlay({this.episodeTitle});

  final String? episodeTitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cardColor =
        Theme.of(context).cardTheme.color ?? scheme.surfaceContainerHighest;
    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 24),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 22,
                ),
                decoration: BoxDecoration(
                  color: cardColor.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                  boxShadow: DesignSystem.shadowLg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CupertinoActivityIndicator(radius: 13),
                    const SizedBox(height: 14),
                    Text(
                      '正在解析播放地址…',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (episodeTitle != null && episodeTitle!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        episodeTitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
