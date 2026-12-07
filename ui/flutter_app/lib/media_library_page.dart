import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'emby_page.dart';
import 'core/theme/design_system.dart';
import 'core/widgets/shell_top_bar.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/media_library/controllers/media_library_controller.dart';
import 'features/media_library/models/media_source.dart';
import 'features/media_library/pages/indexed_library_page.dart';
import 'features/media_library/services/rust_library_bridge.dart';
import 'features/media_library/widgets/media_library_browser.dart';
import 'features/media_library/widgets/media_library_dialogs.dart';
import 'features/media_library/widgets/media_library_overview.dart';
import 'l10n/generated/app_localizations.dart';
import 'models/network_file.dart';
import 'player/playback_request.dart';
import 'player/playback_router.dart';
import 'player_window/desktop_player_window.dart';
import 'widgets/custom_app_bar.dart';

class MediaLibraryPage extends StatefulWidget {
  const MediaLibraryPage({
    super.key,
    this.embedded = false,
    this.onSourcesChanged,
    this.controller,
  });

  final bool embedded;
  final VoidCallback? onSourcesChanged;

  /// Optional initial dependency for an offline workspace. An injected
  /// controller remains owned by its caller, not by this page.
  final MediaLibraryController? controller;

  @override
  State<MediaLibraryPage> createState() => MediaLibraryPageState();
}

class MediaLibraryPageState extends State<MediaLibraryPage> {
  late final MediaLibraryController _controller;

  /// 概览页显示的是「来源列表」还是「已索引的媒体库」
  bool _showIndexed = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? MediaLibraryController();
    _controller.initialize();
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      unawaited(_controller.disposeController());
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final activeSource = _controller.activeSource;
        final rawError = _controller.errorMessage;
        final localizedError =
            rawError != null ? _localizeError(rawError) : null;
        final content = activeSource == null
            ? (_showIndexed
                ? IndexedLibraryPage(
                    key: const ValueKey('library-indexed'),
                    index: _controller.index,
                    embedded: widget.embedded,
                    onScan: _scanAllSources,
                    onPlay: _openIndexedEntry,
                    onExit: () => setState(() => _showIndexed = false),
                  )
                : MediaLibraryOverview(
                    key: const ValueKey('library-overview'),
                    sources: _controller.sources,
                    isLoading: _controller.isLoading,
                    errorMessage: localizedError,
                    onRefresh: _controller.loadSources,
                    onAddSource: () => _showAddSourcePicker(context),
                    onOpenSource: _handleOpenSource,
                    onOpenSourceOptions: _showSourceOptions,
                    onOpenIndex: () => setState(() => _showIndexed = true),
                  ))
            : MediaLibraryBrowserView(
                key: ValueKey('library-browser-${activeSource.id}'),
                source: activeSource,
                showNavigationHeader: !widget.embedded,
                items: _controller.currentItems,
                currentPath: _controller.currentPath,
                isLoading: _controller.isLoading,
                errorMessage: localizedError,
                onRefresh: () =>
                    _controller.loadDirectory(_controller.currentPath),
                onNavigateTo: _controller.loadDirectory,
                onItemTap: _handleFileTap,
              );

        if (widget.embedded) {
          return ColoredBox(
            color: EmbyColors.of(context).workspaceCanvas,
            child: Column(
              children: [
                if (!_showIndexed || activeSource != null)
                  _buildEmbeddedToolbar(activeSource),
                Expanded(child: content),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: EmbyColors.of(context).workspaceCanvas,
          appBar: activeSource != null
              ? CustomAppBar(
                  showBackButton: true,
                  title: activeSource.name,
                  onBackPressed: _controller.leaveFileBrowser,
                )
              : null,
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            child: content,
          ),
        );
      },
    );
  }

  Widget _buildEmbeddedToolbar(MediaSource? source) {
    final l = S.of(context);
    if (source == null) {
      return ShellTopBar(
        key: const ValueKey('media-sources-toolbar'),
        title: l.navMediaLibrary,
        sectionIcon: Icons.video_library_outlined,
        actions: [
          WorkspaceIconButton(
            key: const ValueKey('media-sources-refresh'),
            icon: Icons.refresh_rounded,
            tooltip: l.actionRefreshSync,
            onPressed: () => unawaited(refreshAndSync()),
          ),
          WorkspaceIconButton(
            key: const ValueKey('media-sources-add'),
            icon: Icons.add_rounded,
            tooltip: l.mediaSourceAdd,
            onPressed: () => _showAddSourcePicker(context),
          ),
        ],
      );
    }
    final segments = _controller.currentPath
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    final parent = segments.length <= 1
        ? '/'
        : '/${segments.sublist(0, segments.length - 1).join('/')}';
    return ShellTopBar(
      key: const ValueKey('media-files-toolbar'),
      title: segments.isEmpty ? source.name : segments.last,
      sectionIcon: Icons.folder_open_outlined,
      titleWidget: WorkspaceBreadcrumbs(entries: [
        WorkspaceBreadcrumb(
            label: l.navMediaLibrary, onTap: _controller.leaveFileBrowser),
        WorkspaceBreadcrumb(
          label: source.name,
          onTap: segments.isEmpty
              ? null
              : () => unawaited(_controller.loadDirectory('/')),
        ),
        for (var i = 0; i < segments.length; i++)
          WorkspaceBreadcrumb(
            label: segments[i],
            onTap: i < segments.length - 1
                ? () => unawaited(_controller
                    .loadDirectory('/${segments.sublist(0, i + 1).join('/')}'))
                : null,
          ),
      ]),
      subtitle: l.embyItemCount(_controller.currentItems.length),
      onBack: segments.isEmpty
          ? _controller.leaveFileBrowser
          : () => unawaited(_controller.loadDirectory(parent)),
      actions: [
        WorkspaceIconButton(
          icon: Icons.refresh_rounded,
          tooltip: l.browserRefreshDir,
          onPressed: () =>
              unawaited(_controller.loadDirectory(_controller.currentPath)),
        ),
      ],
    );
  }

  void showAddSourceDialog(SourceType type) {
    if (type == SourceType.emby) {
      _showAddEmbyDialog();
    } else {
      _showAddNetworkDialog(type);
    }
  }

  Future<void> refreshAndSync() async {
    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final messageKey = await _controller.refreshAndSync(authProvider);
      if (!mounted) return;
      _showSuccess(_localizeMessage(messageKey));
    } catch (error) {
      if (!mounted) return;
      _showError(_localizeError(error));
    }
  }

  Future<void> _handleOpenSource(MediaSource source) async {
    if (source.type == SourceType.emby) {
      final embyServer = EmbyServer(
        id: source.id,
        name: source.name,
        url: source.url,
        username: source.username,
        password: source.password,
        accessToken: source.accessToken,
        userId: source.userId,
      );
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EmbyPage(
            initialServer: embyServer,
            embedded: widget.embedded,
          ),
        ),
      );
      return;
    }

    try {
      await _controller.connectToSource(source);
    } catch (error) {
      if (!mounted) return;
      _showError(_localizeError(error));
    }
  }

  void _handleFileTap(NetworkFile file) {
    if (file.isDirectory) {
      _controller.loadDirectory(file.path);
      return;
    }

    if (file.isVideo || file.isAudio) {
      _openPlayer(file);
      return;
    }

    _showError(S.of(context).mediaSourceFileUnsupported);
  }

  Future<void> _openPlayer(NetworkFile file) async {
    try {
      final proxyUrl = _controller.createProxyUrl(file);
      final mediaFiles = _controller.currentItems
          .where((f) => !f.isDirectory && (f.isVideo || f.isAudio))
          .toList();
      List<PlaybackPlaylistItem>? playlist;
      int? playlistIndex;
      if (mediaFiles.length > 1) {
        final idx = mediaFiles.indexWhere((f) => f.path == file.path);
        playlist = mediaFiles.map((f) {
          final itemUrl = f.path == file.path
              ? proxyUrl
              : _controller.createProxyUrl(f);
          return PlaybackPlaylistItem(
            url: itemUrl,
            title: f.name,
            profile: PlaybackRouter.inferFromNameAndUrl(f.name, itemUrl),
          );
        }).toList();
        playlistIndex = idx >= 0 ? idx : 0;
      }
      if (!mounted) return;
      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: proxyUrl,
        title: file.name,
        httpHeaders: const {},
        profile: PlaybackRouter.inferFromNameAndUrl(file.name, proxyUrl),
        playlist: playlist,
        playlistIndex: playlistIndex,
      );
    } catch (error) {
      if (!mounted) return;
      _showError(S.of(context).mediaSourcePlayFailed(_localizeError(error)));
    }
  }

  /// 依次扫描所有非 Emby 源，把结果写入 Rust 索引。
  Future<void> _scanAllSources() async {
    final sources = _controller.sources
        .where((source) => source.type != SourceType.emby)
        .toList();
    if (sources.isEmpty) {
      if (!mounted) return;
      _showError(S.of(context).mediaSourceEmpty);
      return;
    }
    var total = 0;
    var failed = 0;
    for (final source in sources) {
      if (!mounted) return;
      try {
        await _controller.connectToSource(source);
        final summary = await _controller.scanActiveSource();
        if (summary == null) {
          failed++;
        } else {
          total += summary.added;
        }
      } catch (_) {
        failed++;
      } finally {
        _controller.leaveFileBrowser();
      }
    }
    if (!mounted) return;
    setState(() {});
    if (failed > 0) {
      _showError('扫描完成：新增 $total 条，$failed 个源失败');
    } else {
      _showSuccess('扫描完成：新增 $total 条');
    }
  }

  /// 播放索引中的条目：SMB/FTP 经由本地流代理注入凭据，本地/HTTP 直接播放。
  Future<void> _openIndexedEntry(IndexedEntry entry) async {
    if (!mounted) return;
    try {
      final resolvedUrl = _controller.resolveIndexedPlaybackUrl(entry);
      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: resolvedUrl,
        title: entry.displayTitle,
        httpHeaders: const {},
        itemId: entry.id,
        profile: PlaybackRouter.inferFromNameAndUrl(
          entry.relativePath,
          resolvedUrl,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _showError(S.of(context).mediaSourcePlayFailed(_localizeError(error)));
    }
  }

  void _showAddSourcePicker(BuildContext context) {
    showAddSourcePickerSheet(
      context,
      onSelected: showAddSourceDialog,
    );
  }

  void _showSourceOptions(MediaSource source) {
    showSourceOptionsSheet(
      context,
      source: source,
      onEdit: () => _editSource(source),
      onDelete: () => _deleteSource(source),
    );
  }

  Future<void> _showAddEmbyDialog({MediaSource? editSource}) async {
    final formData = await showEmbySourceDialog(
      context,
      initialSource: editSource,
      onTestConnection: ({
        required String url,
        required String username,
        required String password,
      }) async {
        final error = await _controller.testEmbyConnection(
          url: url,
          username: username,
          password: password,
        );
        if (error == null) return null;
        return _describeLoginFailure(
          error,
          S.of(context).mediaSourceLoginFailed,
        );
      },
    );
    if (formData == null) return;

    try {
      final messageKey = await _controller.saveEmbySource(
        existingSource: editSource,
        name: formData.name,
        url: formData.url,
        username: formData.username,
        password: formData.password,
      );
      if (!mounted) return;
      _showSuccess(_localizeMessage(messageKey));
    } catch (error) {
      if (!mounted) return;
      _showError(_localizeError(error));
    }
  }

  Future<void> _showAddNetworkDialog(
    SourceType type, {
    MediaSource? editSource,
  }) async {
    final formData = await showNetworkSourceDialog(
      context,
      type: type,
      initialSource: editSource,
    );
    if (formData == null) return;

    try {
      final messageKey = await _controller.saveNetworkSource(
        existingSource: editSource,
        type: type,
        name: formData.name,
        host: formData.host,
        port: formData.port,
        username: formData.username,
        password: formData.password,
        shareName: formData.shareName,
        workgroup: formData.workgroup,
        savePassword: formData.savePassword,
      );
      if (!mounted) return;
      _showSuccess(_localizeMessage(messageKey));
    } catch (error) {
      if (!mounted) return;
      _showError(_localizeError(error));
    }
  }

  Future<void> _deleteSource(MediaSource source) async {
    final shouldDelete = await showDeleteSourceDialog(context, source);
    if (!shouldDelete) return;

    try {
      final messageKey = await _controller.deleteSource(source);
      if (!mounted) return;
      _showSuccess(_localizeMessage(messageKey));
    } catch (error) {
      if (!mounted) return;
      _showError(_localizeError(error));
    }
  }

  Future<void> _editSource(MediaSource source) async {
    if (source.type == SourceType.emby) {
      await _showAddEmbyDialog(editSource: source);
    } else {
      await _showAddNetworkDialog(source.type, editSource: source);
    }
  }

  void _showSuccess(String message) {
    widget.onSourcesChanged?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF047857),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        ),
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: DesignSystem.error,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        ),
      ),
    );
  }

  String _localizeMessage(String key) {
    final l10n = S.of(context);
    switch (key) {
      case 'add_success':
        return l10n.mediaSourceAddSuccess;
      case 'update_success':
      case 'server_update_success':
        return l10n.mediaSourceUpdateSuccess;
      case 'delete_success':
        return l10n.mediaSourceDeleteSuccess;
      case 'sync_complete':
        return l10n.mediaSourceSyncComplete;
      default:
        return key;
    }
  }

  String _localizeError(Object error) {
    final raw = error.toString();
    final message = raw.startsWith('Exception: ')
        ? raw.substring('Exception: '.length)
        : raw;
    final l10n = S.of(context);

    if (message == 'connection_failed') {
      return l10n.mediaSourceConnectionFailed;
    }
    if (message.startsWith('connection_failed:')) {
      final detail = message.substring('connection_failed:'.length);
      return '${l10n.mediaSourceConnectionFailed}: $detail';
    }
    if (message == 'login_failed') {
      return l10n.mediaSourceLoginFailed;
    }
    if (message.startsWith('login_failed:')) {
      return _describeLoginFailure(
        message.substring('login_failed:'.length),
        l10n.mediaSourceLoginFailed,
      );
    }
    if (message == 'please_login') {
      return l10n.mediaSourcePleaseLogin;
    }
    if (message == 'enable_sync') {
      return l10n.mediaSourceEnableSync;
    }
    if (message == 'no_active_source') {
      return l10n.mediaSourceNoActive;
    }
    if (message.startsWith('delete_failed:')) {
      final detail = message.substring('delete_failed:'.length);
      return l10n.mediaSourceDeleteFailed(detail);
    }
    if (message.startsWith('load_failed:')) {
      final detail = message.substring('load_failed:'.length);
      return l10n.mediaSourceLoadFailed(detail);
    }
    if (message.startsWith('load_dir_failed:')) {
      final detail = message.substring('load_dir_failed:'.length);
      return l10n.mediaSourceLoadFailed(detail);
    }

    return message;
  }

  /// 把认证失败的具体原因翻译成用户能照着处理的句子。
  static String _describeLoginFailure(String detail, String fallback) {
    if (detail.startsWith('server_error:')) {
      final code = detail.substring('server_error:'.length);
      return '服务器返回 $code：Emby 服务可能没有在运行（反向代理没有可用后端）。'
          '请检查服务器上的 Emby 是否已启动，这不一定是密码问题。';
    }
    switch (detail) {
      case 'invalid_credentials':
        return '用户名或密码不正确';
      case 'forbidden':
        return '该账号被服务器拒绝访问（403）';
      case 'timeout':
        return '连接服务器超时，请检查网络或地址';
      case 'invalid_url':
        return '服务器地址无效，示例：https://example.com 或 http://192.168.1.10:8096';
      case 'bad_response':
        return '服务器响应异常：没有返回访问令牌或用户信息';
      case 'tls':
        return 'TLS 握手失败：证书无效或协议不匹配';
    }
    if (detail.startsWith('network:')) {
      return '无法连接服务器：${detail.substring('network:'.length)}';
    }
    if (detail.startsWith('http:')) {
      return '$fallback（HTTP ${detail.substring('http:'.length)}）';
    }
    return fallback;
  }
}
