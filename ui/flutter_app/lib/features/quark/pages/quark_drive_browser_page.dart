import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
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
  final _breadcrumbScrollCtrl = ScrollController();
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

  @override
  void dispose() {
    _breadcrumbScrollCtrl.dispose();
    super.dispose();
  }

  void _scrollBreadcrumbsToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_breadcrumbScrollCtrl.hasClients) return;
      final duration = DesignSystem.motion(context, DesignSystem.durationFast);
      if (duration == Duration.zero) {
        _breadcrumbScrollCtrl
            .jumpTo(_breadcrumbScrollCtrl.position.maxScrollExtent);
      } else {
        _breadcrumbScrollCtrl.animateTo(
          _breadcrumbScrollCtrl.position.maxScrollExtent,
          duration: duration,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: isError ? TextStyle(color: scheme.onError) : null,
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? scheme.error : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
          ),
        ),
      );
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
      _scrollBreadcrumbsToEnd();
      await _loadCurrent();
      return;
    }
    if (!entry.isVideo) {
      _showSnack('暂仅支持播放视频文件');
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
      _showSnack('获取夸克播放地址失败：$e', isError: true);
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

  List<_MediaTag> _extractMediaTags(QuarkDriveEntry entry, ColorScheme scheme,
      bool isDark) {
    if (entry.isDir) {
      return [
        _MediaTag(
          label: '文件夹',
          color: isDark ? DesignSystem.accent400 : DesignSystem.accent700,
        ),
      ];
    }
    final tags = <_MediaTag>[];
    final lower = entry.fileName.toLowerCase();
    final dot = lower.lastIndexOf('.');
    final ext = (dot > 0 && dot < lower.length - 1)
        ? lower.substring(dot + 1).toUpperCase()
        : '';

    if (entry.isVideo) {
      if (lower.contains('2160p') || lower.contains('4k')) {
        tags.add(_MediaTag(
          label: '4K',
          color: isDark ? DesignSystem.accent400 : DesignSystem.accent700,
        ));
      } else if (lower.contains('1080p')) {
        tags.add(_MediaTag(label: '1080P', color: scheme.primary));
      }
      if (lower.contains('dolby') ||
          RegExp(r'(^|[\.\s_\-])dv([\.\s_\-]|$)').hasMatch(lower)) {
        tags.add(_MediaTag(
          label: 'DV',
          color: isDark ? const Color(0xFFC084FC) : const Color(0xFF7C3AED),
        ));
      } else if (lower.contains('hdr')) {
        tags.add(_MediaTag(
          label: 'HDR',
          color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
        ));
      }
      if (ext.isNotEmpty && ext.length <= 5) {
        tags.add(_MediaTag(label: ext, color: scheme.primary));
      } else {
        tags.add(_MediaTag(label: '视频', color: scheme.primary));
      }
    } else if (ext.isNotEmpty && ext.length <= 6) {
      tags.add(_MediaTag(label: ext, color: scheme.onSurfaceVariant));
    }
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final horizontalPadding = DesignSystem.isMobile(context)
        ? DesignSystem.space4
        : DesignSystem.space6;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Flexible(
              child: Text(
                '我的夸克网盘',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!_isLoading && _error == null && _entries.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                ),
                child: Text(
                  '${_entries.length} 项',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(CupertinoIcons.chevron_back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (_breadcrumbs.length > 1)
            IconButton(
              tooltip: '返回上一级',
              onPressed: () {
                setState(() => _breadcrumbs.removeLast());
                _loadCurrent();
              },
              icon: const Icon(CupertinoIcons.arrow_turn_up_left, size: 19),
            ),
          IconButton(
            tooltip: '刷新',
            onPressed: _isLoading ? null : _loadCurrent,
            icon: const Icon(CupertinoIcons.refresh, size: 19),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Breadcrumb path bar
              Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.outlineVariant
                          .withValues(alpha: isDark ? 0.55 : 0.45),
                      width: 0.8,
                    ),
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: DesignSystem.isDesktop(context) ? 840 : 620,
                    ),
                    child: SingleChildScrollView(
                      controller: _breadcrumbScrollCtrl,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          for (var i = 0; i < _breadcrumbs.length; i++) ...[
                            if (i > 0)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Icon(
                                  CupertinoIcons.chevron_right,
                                  size: 12,
                                  color: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.55),
                                ),
                              ),
                            _BreadcrumbPill(
                              label: _breadcrumbs[i].$2,
                              icon: i == 0 ? CupertinoIcons.cloud : null,
                              isCurrent: i == _breadcrumbs.length - 1,
                              onTap: i == _breadcrumbs.length - 1
                                  ? null
                                  : () {
                                      setState(() {
                                        _breadcrumbs.removeRange(
                                          i + 1,
                                          _breadcrumbs.length,
                                        );
                                      });
                                      _loadCurrent();
                                    },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _isLoading
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CupertinoActivityIndicator(radius: 13),
                            const SizedBox(height: 12),
                            Text(
                              '正在读取目录...',
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: EdgeInsets.all(horizontalPadding),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 420),
                                child: Material(
                                  color: _panelColor(theme),
                                  clipBehavior: Clip.antiAlias,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      DesignSystem.radius2xl,
                                    ),
                                    side: BorderSide(
                                      color: _panelBorderColor(theme),
                                      width: 0.9,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 48,
                                          height: 48,
                                          decoration: BoxDecoration(
                                            color: scheme.error
                                                .withValues(alpha: 0.12),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            CupertinoIcons
                                                .exclamationmark_triangle,
                                            size: 22,
                                            color: scheme.error,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          '加载目录失败',
                                          style: TextStyle(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          _error!,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: scheme.onSurfaceVariant,
                                            height: 1.45,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: _loadCurrent,
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 10,
                                            ),
                                            minimumSize: const Size(0, 40),
                                          ),
                                          icon: const Icon(
                                            CupertinoIcons.refresh,
                                            size: 16,
                                          ),
                                          label: const Text('重试'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : _entries.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: EdgeInsets.all(horizontalPadding),
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 380),
                                    child: Material(
                                      color: _panelColor(theme),
                                      clipBehavior: Clip.antiAlias,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          DesignSystem.radius2xl,
                                        ),
                                        side: BorderSide(
                                          color: _panelBorderColor(theme),
                                          width: 0.9,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                          vertical: 28,
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 52,
                                              height: 52,
                                              decoration: BoxDecoration(
                                                color: scheme.primary
                                                    .withValues(alpha: 0.09),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                CupertinoIcons.folder,
                                                size: 24,
                                                color: scheme.primary,
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            Text(
                                              '当前目录为空',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: scheme.onSurface,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '该目录下暂无文件夹或可播放的媒体资源',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                            if (_breadcrumbs.length > 1) ...[
                                              const SizedBox(height: 16),
                                              OutlinedButton.icon(
                                                onPressed: () {
                                                  setState(() => _breadcrumbs
                                                      .removeLast());
                                                  _loadCurrent();
                                                },
                                                style: OutlinedButton.styleFrom(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 16,
                                                    vertical: 10,
                                                  ),
                                                  minimumSize:
                                                      const Size(0, 40),
                                                ),
                                                icon: const Icon(
                                                  CupertinoIcons
                                                      .arrow_turn_up_left,
                                                  size: 16,
                                                ),
                                                label: const Text('返回上一级'),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : Center(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: DesignSystem.isDesktop(context)
                                        ? 840
                                        : 620,
                                  ),
                                  child: ListView.builder(
                                    padding: EdgeInsets.fromLTRB(
                                      horizontalPadding,
                                      DesignSystem.space4,
                                      horizontalPadding,
                                      DesignSystem.space8,
                                    ),
                                    itemCount: _entries.length,
                                    itemBuilder: (context, index) {
                                      final item = _entries[index];
                                      return _DriveEntryRow(
                                        entry: item,
                                        sizeLabel: !item.isDir && item.size > 0
                                            ? _formatSize(item.size)
                                            : null,
                                        tags: _extractMediaTags(
                                            item, scheme, isDark),
                                        isFirst: index == 0,
                                        isLast: index == _entries.length - 1,
                                        onTap: () => _openEntry(item),
                                      );
                                    },
                                  ),
                                ),
                              ),
              ),
            ],
          ),
          if (_isResolving)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: isDark ? 0.56 : 0.36),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Material(
                      color: _panelColor(theme),
                      clipBehavior: Clip.antiAlias,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radius2xl),
                        side: BorderSide(
                          color: _panelBorderColor(theme),
                          width: 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 22,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CupertinoActivityIndicator(radius: 14),
                            const SizedBox(height: 14),
                            Text(
                              '正在获取夸克高清播放地址...',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '即将自动启动播放器',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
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

Color _panelColor(ThemeData theme) =>
    theme.cardTheme.color ?? theme.colorScheme.surfaceContainerHighest;

Color _panelBorderColor(ThemeData theme) {
  final shape = theme.cardTheme.shape;
  if (shape is RoundedRectangleBorder && shape.side != BorderSide.none) {
    return shape.side.color;
  }
  final isDark = theme.brightness == Brightness.dark;
  return theme.colorScheme.outlineVariant
      .withValues(alpha: isDark ? 0.85 : 0.7);
}

class _MediaTag {
  const _MediaTag({required this.label, required this.color});

  final String label;
  final Color color;
}

class _BreadcrumbPill extends StatefulWidget {
  const _BreadcrumbPill({
    required this.label,
    required this.isCurrent,
    this.icon,
    this.onTap,
  });

  final String label;
  final bool isCurrent;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  State<_BreadcrumbPill> createState() => _BreadcrumbPillState();
}

class _BreadcrumbPillState extends State<_BreadcrumbPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);

    final bgColor = widget.isCurrent
        ? scheme.primary.withValues(alpha: isDark ? 0.16 : 0.11)
        : (_hovered
            ? scheme.onSurface.withValues(alpha: isDark ? 0.09 : 0.06)
            : Colors.transparent);
    final fgColor = widget.isCurrent
        ? scheme.primary
        : (_hovered ? scheme.onSurface : scheme.onSurfaceVariant);

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        child: AnimatedContainer(
          duration: duration,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: _focused
                  ? scheme.primary
                  : (widget.isCurrent
                      ? scheme.primary.withValues(alpha: isDark ? 0.30 : 0.22)
                      : Colors.transparent),
              width: _focused ? 1.5 : 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 13.5, color: fgColor),
                const SizedBox(width: 5),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight:
                        widget.isCurrent ? FontWeight.w600 : FontWeight.w500,
                    color: fgColor,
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

class _DriveEntryRow extends StatefulWidget {
  const _DriveEntryRow({
    required this.entry,
    required this.tags,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
    this.sizeLabel,
  });

  final QuarkDriveEntry entry;
  final List<_MediaTag> tags;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTap;
  final String? sizeLabel;

  @override
  State<_DriveEntryRow> createState() => _DriveEntryRowState();
}

class _DriveEntryRowState extends State<_DriveEntryRow> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  IconData _leadingIcon() {
    if (widget.entry.isDir) return CupertinoIcons.folder_fill;
    if (widget.entry.isVideo) return CupertinoIcons.film;
    final lower = widget.entry.fileName.toLowerCase();
    if (lower.endsWith('.srt') ||
        lower.endsWith('.ass') ||
        lower.endsWith('.ssa') ||
        lower.endsWith('.vtt')) {
      return CupertinoIcons.captions_bubble;
    }
    if (lower.endsWith('.mp3') ||
        lower.endsWith('.flac') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.m4a')) {
      return CupertinoIcons.music_note;
    }
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp')) {
      return CupertinoIcons.photo;
    }
    return CupertinoIcons.doc;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final borderColor = _panelBorderColor(theme);
    final folderAccent =
        isDark ? DesignSystem.accent400 : DesignSystem.accent600;
    final iconColor = widget.entry.isDir
        ? folderAccent
        : widget.entry.isVideo
            ? scheme.primary
            : scheme.onSurfaceVariant;

    final radius = BorderRadius.vertical(
      top: widget.isFirst
          ? const Radius.circular(DesignSystem.radius2xl)
          : Radius.zero,
      bottom: widget.isLast
          ? const Radius.circular(DesignSystem.radius2xl)
          : Radius.zero,
    );

    final baseBg = _panelColor(theme);
    final rowBg = _pressed
        ? Color.alphaBlend(
            scheme.onSurface.withValues(alpha: isDark ? 0.09 : 0.06),
            baseBg,
          )
        : (_hovered
            ? Color.alphaBlend(
                scheme.onSurface.withValues(alpha: isDark ? 0.05 : 0.03),
                baseBg,
              )
            : baseBg);

    return CustomPaint(
      foregroundPainter: _GroupedRowBorderPainter(
        borderColor: borderColor,
        dividerColor:
            scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.45),
        radius: DesignSystem.radius2xl,
        isFirst: widget.isFirst,
        isLast: widget.isLast,
      ),
      child: Material(
        color: rowBg,
        clipBehavior: Clip.antiAlias,
        borderRadius: radius,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (v) => setState(() => _hovered = v),
          onFocusChange: (v) => setState(() => _focused = v),
          onHighlightChanged: (v) => setState(() => _pressed = v),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: AnimatedContainer(
            duration: DesignSystem.motion(context),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: _focused
                  ? Border.all(
                      color: scheme.primary.withValues(alpha: 0.85),
                      width: 1.5,
                    )
                  : null,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                  ),
                  child: Icon(_leadingIcon(), color: iconColor, size: 19),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.entry.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: widget.entry.isDir
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: scheme.onSurface,
                          height: 1.35,
                        ),
                      ),
                      if (widget.tags.isNotEmpty || widget.sizeLabel != null) ...[
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final tag in widget.tags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6.5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tag.color.withValues(
                                    alpha: isDark ? 0.16 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    DesignSystem.radiusFull,
                                  ),
                                  border: Border.all(
                                    color: tag.color.withValues(
                                      alpha: isDark ? 0.30 : 0.22,
                                    ),
                                    width: 0.6,
                                  ),
                                ),
                                child: Text(
                                  tag.label,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: tag.color,
                                    height: 1.2,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            if (widget.sizeLabel != null)
                              Text(
                                widget.sizeLabel!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (widget.entry.isDir)
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: _hovered
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant.withValues(alpha: 0.7),
                  )
                else if (widget.entry.isVideo)
                  AnimatedContainer(
                    duration: DesignSystem.motion(context),
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: _hovered
                          ? scheme.primary
                          : scheme.primary
                              .withValues(alpha: isDark ? 0.16 : 0.10),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.play_fill,
                      size: 13,
                      color: _hovered ? scheme.onPrimary : scheme.primary,
                    ),
                  )
                else
                  Icon(
                    CupertinoIcons.minus,
                    size: 15,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupedRowBorderPainter extends CustomPainter {
  const _GroupedRowBorderPainter({
    required this.borderColor,
    required this.dividerColor,
    required this.radius,
    required this.isFirst,
    required this.isLast,
  });

  final Color borderColor;
  final Color dividerColor;
  final double radius;
  final bool isFirst;
  final bool isLast;

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    final r = radius;
    const inset = 0.45;
    const left = inset;
    final right = size.width - inset;
    const top = inset;
    final bottom = size.height - inset;

    if (isFirst && isLast) {
      canvas.drawRRect(
        RRect.fromLTRBR(left, top, right, bottom, Radius.circular(r)),
        borderPaint,
      );
      return;
    }

    if (isFirst) {
      final path = Path()
        ..moveTo(left, size.height)
        ..lineTo(left, top + r)
        ..arcToPoint(Offset(left + r, top), radius: Radius.circular(r))
        ..lineTo(right - r, top)
        ..arcToPoint(Offset(right, top + r), radius: Radius.circular(r))
        ..lineTo(right, size.height);
      canvas.drawPath(path, borderPaint);
    } else if (isLast) {
      final path = Path()
        ..moveTo(left, 0)
        ..lineTo(left, bottom - r)
        ..arcToPoint(
          Offset(left + r, bottom),
          radius: Radius.circular(r),
          clockwise: false,
        )
        ..lineTo(right - r, bottom)
        ..arcToPoint(
          Offset(right, bottom - r),
          radius: Radius.circular(r),
          clockwise: false,
        )
        ..lineTo(right, 0);
      canvas.drawPath(path, borderPaint);
    } else {
      canvas.drawLine(
        const Offset(left, 0),
        Offset(left, size.height),
        borderPaint,
      );
      canvas.drawLine(Offset(right, 0), Offset(right, size.height), borderPaint);
    }

    if (!isFirst) {
      final dividerPaint = Paint()
        ..color = dividerColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      canvas.drawLine(
        const Offset(16, 0.35),
        Offset(size.width - 16, 0.35),
        dividerPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GroupedRowBorderPainter oldDelegate) =>
      oldDelegate.borderColor != borderColor ||
      oldDelegate.dividerColor != dividerColor ||
      oldDelegate.radius != radius ||
      oldDelegate.isFirst != isFirst ||
      oldDelegate.isLast != isLast;
}
