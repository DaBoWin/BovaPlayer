import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/design_system.dart';
import '../../content_sources/models/content_source.dart';
import '../../content_sources/services/content_source_store.dart';
import '../services/cloud_drive_services.dart';
import '../services/quark_auth_service.dart';
import '../services/quark_drive_service.dart';
import '../services/quark_proxy_server.dart';
import '../services/wogg_builtin_plugin.dart';
import 'cloud_drive_login_dialogs.dart';
import 'quark_drive_browser_page.dart';
import 'quark_login_dialog.dart';

class QuarkSettingsTab extends StatefulWidget {
  const QuarkSettingsTab({super.key});

  @override
  State<QuarkSettingsTab> createState() => _QuarkSettingsTabState();
}

class _QuarkSettingsTabState extends State<QuarkSettingsTab> {
  final _auth = QuarkAuthService.instance;
  final _ucAuth = UcAuthService.instance;
  final _pan123Auth = Pan123AuthService.instance;
  final _drive = QuarkDriveService();
  final _ucDrive = UcDriveService();
  final _store = ContentSourceStore.instance;
  late final TextEditingController _chunkCtrl;
  late final TextEditingController _concurrencyCtrl;
  late final TextEditingController _guestChunkCtrl;
  late final TextEditingController _guestConcurrencyCtrl;
  final _concurrencyFocus = FocusNode();
  final _guestConcurrencyFocus = FocusNode();
  bool _isCleaning = false;
  bool _isCleaningUc = false;

  @override
  void initState() {
    super.initState();
    _chunkCtrl = TextEditingController(text: '${_auth.chunkSizeKb}');
    _concurrencyCtrl = TextEditingController(text: '${_auth.concurrency}');
    _guestChunkCtrl = TextEditingController(text: '${_auth.guestChunkSizeKb}');
    _guestConcurrencyCtrl =
        TextEditingController(text: '${_auth.guestConcurrency}');
  }

  @override
  void dispose() {
    _chunkCtrl.dispose();
    _concurrencyCtrl.dispose();
    _guestChunkCtrl.dispose();
    _guestConcurrencyCtrl.dispose();
    _concurrencyFocus.dispose();
    _guestConcurrencyFocus.dispose();
    super.dispose();
  }

  void _showSnack(String message, {Duration? duration}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: duration ?? const Duration(seconds: 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
          ),
        ),
      );
  }

  Future<void> _applyVipPreset(int chunkKb, int threads) async {
    _chunkCtrl.text = '$chunkKb';
    _concurrencyCtrl.text = '$threads';
    await _auth.setAccelerationConfig(
      chunkSizeKb: chunkKb,
      concurrency: threads,
    );
    _showSnack(
      '会员档位已实时生效：分片 $chunkKb KB · 并发 $threads 线程',
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _applyGuestPreset(int chunkKb, int threads) async {
    _guestChunkCtrl.text = '$chunkKb';
    _guestConcurrencyCtrl.text = '$threads';
    await _auth.setAccelerationConfig(
      guestChunkSizeKb: chunkKb,
      guestConcurrency: threads,
    );
    _showSnack(
      '免登/非会员档位已实时生效：分片 $chunkKb KB · 并发 $threads 线程',
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _saveCustomAccelConfig() async {
    final parsedVipChunk = int.tryParse(_chunkCtrl.text.trim());
    final parsedVipThreads = int.tryParse(_concurrencyCtrl.text.trim());
    final parsedGuestChunk = int.tryParse(_guestChunkCtrl.text.trim());
    final parsedGuestThreads = int.tryParse(_guestConcurrencyCtrl.text.trim());
    if (parsedVipChunk == null ||
        parsedVipThreads == null ||
        parsedGuestChunk == null ||
        parsedGuestThreads == null) {
      _showSnack('请输入有效的正整数（分片 128~8192 KB，线程 1~160）');
      return;
    }
    final vipChunk = parsedVipChunk.clamp(128, 8192);
    final vipThreads = parsedVipThreads.clamp(1, 160);
    final guestChunk = parsedGuestChunk.clamp(128, 8192);
    final guestThreads = parsedGuestThreads.clamp(1, 160);
    _chunkCtrl.text = '$vipChunk';
    _concurrencyCtrl.text = '$vipThreads';
    _guestChunkCtrl.text = '$guestChunk';
    _guestConcurrencyCtrl.text = '$guestThreads';
    FocusScope.of(context).unfocus();
    await _auth.setAccelerationConfig(
      chunkSizeKb: vipChunk,
      concurrency: vipThreads,
      guestChunkSizeKb: guestChunk,
      guestConcurrency: guestThreads,
    );
    _showSnack(
      '已保存并实时热生效：会员(${vipChunk}KB/$vipThreads线程) · 免登(${guestChunk}KB/$guestThreads线程)',
    );
  }

  String _formatGB(int bytes) {
    if (bytes <= 0) return '0 GB';
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1024) {
      return '${(gb / 1024).toStringAsFixed(2)} TB';
    }
    return '${gb.toStringAsFixed(1)} GB';
  }

  Future<void> _installBuiltinSpec(BuiltinPanPluginSpec spec) async {
    ContentSource? existing;
    for (final s in _store.sources) {
      if (s.id == spec.id) {
        existing = s;
        break;
      }
    }
    final source = ContentSource(
      id: spec.id,
      name: spec.name,
      type: ContentSourceType.js,
      url: spec.script,
      logo: existing?.logo,
      subType: existing?.subType,
      enabled: true,
      userAgent: existing?.userAgent,
      referer: existing?.referer,
      settings: existing?.settings ?? const {},
      createdAtMs:
          existing?.createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    await _store.addOrUpdateSource(source);
    await _store.setActiveHomeSourceId(source.id);
    _showSnack('已启用「${spec.name}」并设为当前首页源');
  }

  Future<void> _installAllBuiltinPanPlugins() async {
    await _store.ensureDefaultPanSourcesInstalled(force: true);
    await _store.setActiveHomeSourceId(shandianBuiltinPluginId);
    _showSnack(
      '已一键导入全部 ${builtinPanPlugins.length} 个精选 4K 网盘源（闪电 / UC / 123 / 蜡笔 / 多多 / 米盘聚搜 / 玩偶）',
    );
  }

  Future<void> _cleanupTemp() async {
    setState(() => _isCleaning = true);
    try {
      final count = await _drive.cleanupTempFiles();
      _showSnack('已清理 $count 个临时转存文件');
    } catch (e) {
      _showSnack('清理失败：$e');
    } finally {
      if (mounted) setState(() => _isCleaning = false);
    }
  }

  Future<void> _cleanupUcTemp() async {
    setState(() => _isCleaningUc = true);
    try {
      final count = await _ucDrive.cleanupTempFiles();
      _showSnack('已清理 $count 个 UC 临时转存文件');
    } catch (e) {
      _showSnack('清理 UC 临时文件失败：$e');
    } finally {
      if (mounted) setState(() => _isCleaningUc = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final vipColor =
        isDark ? DesignSystem.accent400 : DesignSystem.accent700;
    final ucColor =
        isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);
    final pan123Color =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1);
    final successColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF047857);

    final horizontalPadding = DesignSystem.isMobile(context)
        ? DesignSystem.space4
        : DesignSystem.space6;

    final compactFilledStyle = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
    );
    final compactOutlinedStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
    );
    final compactDangerTextStyle = TextButton.styleFrom(
      foregroundColor: scheme.error,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
    );

    return ListenableBuilder(
      listenable: Listenable.merge([_auth, _ucAuth, _pan123Auth, _store]),
      builder: (context, _) {
        final account = _auth.account;
        final isLoggedIn = _auth.isLoggedIn;
        final ucAccount = _ucAuth.account;
        final isUcLoggedIn = _ucAuth.isLoggedIn;
        final pan123Account = _pan123Auth.account;
        final isPan123LoggedIn = _pan123Auth.isLoggedIn;
        final woggInstalled =
            _store.sources.any((s) => s.id == woggBuiltinPluginId);

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            DesignSystem.space4,
            horizontalPadding,
            DesignSystem.space8,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: DesignSystem.isDesktop(context) ? 680 : 540,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 夸克网盘面板
                  _CloudDriveAccountPanel(
                    icon: CupertinoIcons.cloud_fill,
                    accentColor: scheme.primary,
                    title: isLoggedIn
                        ? (account?.nickname ?? '已登录夸克账号')
                        : '夸克网盘（未登录）',
                    subtitle: isLoggedIn
                        ? (account != null && account.totalCapacity > 0
                            ? '已用 ${_formatGB(account.useCapacity)} / ${_formatGB(account.totalCapacity)}'
                            : '已绑定夸克 Cookie，可直接解析播放分享链接')
                        : '登录后可直接浏览个人网盘并解析播放玩偶4K等夸克分享资源',
                    badges: [
                      if (account?.isVip == true)
                        _BadgePill(label: 'SVIP', color: vipColor)
                      else if (isLoggedIn)
                        _BadgePill(label: '已登录', color: successColor),
                    ],
                    capacityRatio: isLoggedIn &&
                            account != null &&
                            account.totalCapacity > 0
                        ? (account.useCapacity / account.totalCapacity)
                            .clamp(0.0, 1.0)
                        : null,
                    actions: [
                      if (!isLoggedIn)
                        FilledButton.icon(
                          onPressed: () => QuarkLoginDialog.show(context),
                          style: compactFilledStyle,
                          icon: const Icon(
                            CupertinoIcons.qrcode_viewfinder,
                            size: 16,
                          ),
                          label: const Text('扫码 / Cookie 登录'),
                        )
                      else ...[
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const QuarkDriveBrowserPage(),
                              ),
                            );
                          },
                          style: compactFilledStyle,
                          icon: const Icon(
                            CupertinoIcons.folder_open,
                            size: 16,
                          ),
                          label: const Text('浏览我的夸克网盘'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isCleaning ? null : _cleanupTemp,
                          style: compactOutlinedStyle,
                          icon: _isCleaning
                              ? const CupertinoActivityIndicator(radius: 7)
                              : const Icon(CupertinoIcons.trash, size: 15),
                          label: Text(_isCleaning ? '清理中...' : '清理临时转存'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => QuarkLoginDialog.show(context),
                          style: compactOutlinedStyle,
                          icon: const Icon(
                            CupertinoIcons.arrow_2_squarepath,
                            size: 15,
                          ),
                          label: const Text('切换账号'),
                        ),
                        TextButton.icon(
                          onPressed: _auth.logout,
                          style: compactDangerTextStyle,
                          icon: Icon(
                            CupertinoIcons.square_arrow_right,
                            size: 16,
                            color: scheme.error,
                          ),
                          label: Text(
                            '退出登录',
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: DesignSystem.space4),

                  // UC 网盘面板
                  _CloudDriveAccountPanel(
                    icon: CupertinoIcons.cloud_bolt_fill,
                    accentColor: ucColor,
                    title: isUcLoggedIn
                        ? (ucAccount?.nickname ?? '已登录 UC 网盘')
                        : 'UC网盘（免配置 · 免登录直连）',
                    subtitle: isUcLoggedIn
                        ? (ucAccount != null && ucAccount.totalCapacity > 0
                            ? '已用 ${_formatGB(ucAccount.useCapacity)} / ${_formatGB(ucAccount.totalCapacity)}'
                            : '已绑定 UC Cookie，支持多线程分片加速')
                        : QuarkProxyServer.isMobilePlatform
                            ? '免登录免配置 · 移动端默认启用「${_auth.guestConcurrency}并发线程 × ${_auth.guestChunkSizeKb}KB」均衡高速引擎'
                            : '免登录免配置 · 已默认启用「4独立会话 × ${_auth.guestConcurrency}并发线程 × ${_auth.guestChunkSizeKb}KB」条带化满速引擎 (10MB/s+)',
                    badges: [
                      if (ucAccount?.isVip == true)
                        _BadgePill(label: 'VIP', color: vipColor)
                      else if (isUcLoggedIn)
                        _BadgePill(label: '已绑定', color: successColor)
                      else
                        _BadgePill(label: '免登直连', color: successColor),
                    ],
                    capacityRatio: isUcLoggedIn &&
                            ucAccount != null &&
                            ucAccount.totalCapacity > 0
                        ? (ucAccount.useCapacity / ucAccount.totalCapacity)
                            .clamp(0.0, 1.0)
                        : null,
                    actions: [
                      if (!isUcLoggedIn)
                        OutlinedButton.icon(
                          onPressed: () => UcLoginDialog.show(context),
                          style: compactOutlinedStyle,
                          icon: const Icon(CupertinoIcons.qrcode, size: 16),
                          label: const Text('可选：绑定 UC 账号'),
                        )
                      else ...[
                        OutlinedButton.icon(
                          onPressed: _isCleaningUc ? null : _cleanupUcTemp,
                          style: compactOutlinedStyle,
                          icon: _isCleaningUc
                              ? const CupertinoActivityIndicator(radius: 7)
                              : const Icon(CupertinoIcons.trash, size: 15),
                          label: Text(
                              _isCleaningUc ? '清理中...' : '清理 UC 临时转存'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => UcLoginDialog.show(context),
                          style: compactOutlinedStyle,
                          icon: const Icon(
                            CupertinoIcons.arrow_2_squarepath,
                            size: 15,
                          ),
                          label: const Text('切换 UC 账号'),
                        ),
                        TextButton.icon(
                          onPressed: _ucAuth.logout,
                          style: compactDangerTextStyle,
                          icon: Icon(
                            CupertinoIcons.square_arrow_right,
                            size: 16,
                            color: scheme.error,
                          ),
                          label: Text(
                            '退出 UC',
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: DesignSystem.space4),

                  // 123 云盘面板
                  _CloudDriveAccountPanel(
                    icon: CupertinoIcons.cloud_download_fill,
                    accentColor: pan123Color,
                    title: isPan123LoggedIn
                        ? (pan123Account?.nickname ?? '已登录 123 云盘')
                        : '123云盘（免配置 · 免登录直连）',
                    subtitle: isPan123LoggedIn
                        ? (pan123Account != null &&
                                pan123Account.totalCapacity > 0
                            ? '已用 ${_formatGB(pan123Account.useCapacity)} / ${_formatGB(pan123Account.totalCapacity)}'
                            : '已绑定 123 云盘 Token，支持多线程分片加速')
                        : '免登录免配置 · 已默认启用多线程分片预取加速播放',
                    badges: [
                      if (pan123Account?.isVip == true)
                        _BadgePill(label: 'VIP', color: vipColor)
                      else if (isPan123LoggedIn)
                        _BadgePill(label: '已绑定', color: successColor)
                      else
                        _BadgePill(label: '免登直连', color: successColor),
                    ],
                    capacityRatio: isPan123LoggedIn &&
                            pan123Account != null &&
                            pan123Account.totalCapacity > 0
                        ? (pan123Account.useCapacity /
                                pan123Account.totalCapacity)
                            .clamp(0.0, 1.0)
                        : null,
                    actions: [
                      if (!isPan123LoggedIn)
                        OutlinedButton.icon(
                          onPressed: () => Pan123LoginDialog.show(context),
                          style: compactOutlinedStyle,
                          icon: const Icon(
                            CupertinoIcons.person_crop_circle,
                            size: 16,
                          ),
                          label: const Text('可选：绑定 123 账号'),
                        )
                      else ...[
                        OutlinedButton.icon(
                          onPressed: () => Pan123LoginDialog.show(context),
                          style: compactOutlinedStyle,
                          icon: const Icon(
                            CupertinoIcons.arrow_2_squarepath,
                            size: 15,
                          ),
                          label: const Text('切换 123 账号'),
                        ),
                        TextButton.icon(
                          onPressed: _pan123Auth.logout,
                          style: compactDangerTextStyle,
                          icon: Icon(
                            CupertinoIcons.square_arrow_right,
                            size: 16,
                            color: scheme.error,
                          ),
                          label: Text(
                            '退出 123',
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: DesignSystem.space4),

                  // 玩偶4K JS 联动插件面板
                  _GroupedPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(
                                        DesignSystem.radiusLg,
                                      ),
                                    ),
                                    child: Icon(
                                      CupertinoIcons.sparkles,
                                      color: scheme.primary,
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              '玩偶4K JS 联动插件',
                                              style: TextStyle(
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w600,
                                                color: scheme.onSurface,
                                              ),
                                            ),
                                            _BadgePill(
                                              label:
                                                  '${builtinPanPlugins.length} 套精选',
                                              color: scheme.primary,
                                              tabular: true,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '已从牛虎 TVBox 精选实测内置 ${builtinPanPlugins.length} 套高质量 4K 网盘源（自动识别并展开 UC网盘、123云盘、夸克网盘分享目录）：',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            color: scheme.onSurfaceVariant,
                                            height: 1.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                onPressed: _installAllBuiltinPanPlugins,
                                style: compactFilledStyle,
                                icon: const Icon(
                                  CupertinoIcons.checkmark_seal,
                                  size: 16,
                                ),
                                label: Text(
                                  woggInstalled
                                      ? '刷新并启用全部 ${builtinPanPlugins.length} 个精选 4K 网盘源'
                                      : '一键导入全部 ${builtinPanPlugins.length} 个精选 4K 网盘源',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const _HairlineDivider(),
                        for (var i = 0; i < builtinPanPlugins.length; i++) ...[
                          if (i > 0)
                            const _HairlineDivider(indent: 16, endIndent: 16),
                          _BuiltinPluginRow(
                            spec: builtinPanPlugins[i],
                            installed: _store.sources.any(
                              (s) =>
                                  s.id == builtinPanPlugins[i].id && s.enabled,
                            ),
                            isCurrent: _store.activeHomeSourceId ==
                                builtinPanPlugins[i].id,
                            onActivate: () =>
                                _installBuiltinSpec(builtinPanPlugins[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space4),

                  // 多线程播放加速面板
                  _GroupedPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(
                                    DesignSystem.radiusLg,
                                  ),
                                ),
                                child: Icon(
                                  CupertinoIcons.gauge,
                                  color: scheme.primary,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '多线程播放加速',
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '本地多线程分片预取代理，修改保存后实时热生效',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Switch.adaptive(
                                value: _auth.proxyEnabled,
                                activeTrackColor: scheme.primary,
                                onChanged: (v) => _auth.setAccelerationConfig(
                                  proxyEnabled: v,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _BadgePill(
                                label:
                                    '会员档 ${_auth.chunkSizeKb} KB · ${_auth.concurrency} 线程',
                                color: scheme.primary,
                                tabular: true,
                              ),
                              _BadgePill(
                                label:
                                    '免登档 ${_auth.guestChunkSizeKb} KB · ${_auth.guestConcurrency} 线程',
                                color: scheme.onSurfaceVariant,
                                tabular: true,
                              ),
                            ],
                          ),
                        ),
                        if (_auth.proxyEnabled) ...[
                          const _HairlineDivider(),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '1. 会员直连档（作用于已登录 VIP 的夸克 / UC / 123）',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _PresetPill(
                                      label: '会员高速 (1024KB / 10线程)',
                                      selected: _auth.chunkSizeKb == 1024 &&
                                          _auth.concurrency == 10,
                                      onTap: () => _applyVipPreset(1024, 10),
                                    ),
                                    _PresetPill(
                                      label: '大缓冲均衡 (2048KB / 6线程)',
                                      selected: _auth.chunkSizeKb == 2048 &&
                                          _auth.concurrency == 6,
                                      onTap: () => _applyVipPreset(2048, 6),
                                    ),
                                    _PresetPill(
                                      label: '防限速保守 (1024KB / 4线程)',
                                      selected: _auth.chunkSizeKb == 1024 &&
                                          _auth.concurrency == 4,
                                      onTap: () => _applyVipPreset(1024, 4),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _ResponsiveFieldPair(
                                  first: TextField(
                                    controller: _chunkCtrl,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    style: const TextStyle(
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    onSubmitted: (_) =>
                                        _concurrencyFocus.requestFocus(),
                                    decoration: _accelInputDecoration(
                                      context,
                                      labelText: '会员分片大小 (KB)',
                                      helperText: '范围 128 ~ 8192 KB',
                                      suffixText: 'KB',
                                    ),
                                  ),
                                  second: TextField(
                                    controller: _concurrencyCtrl,
                                    focusNode: _concurrencyFocus,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.done,
                                    style: const TextStyle(
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    onSubmitted: (_) =>
                                        _saveCustomAccelConfig(),
                                    decoration: _accelInputDecoration(
                                      context,
                                      labelText: '会员并发线程数',
                                      helperText: '建议 6 ~ 16 线程',
                                      suffixText: '线程',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const _HairlineDivider(indent: 16, endIndent: 16),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '2. 免登 / 非会员极速档（作用于 UC免登 / 123免登 / 夸克非会员）',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (QuarkProxyServer.isMobilePlatform)
                                      _PresetPill(
                                        label: '移动端推荐 (512KB / 32线程)',
                                        selected:
                                            _auth.guestChunkSizeKb == 512 &&
                                                _auth.guestConcurrency == 32,
                                        onTap: () => _applyGuestPreset(512, 32),
                                      ),
                                    _PresetPill(
                                      label: '极速10M+ (256KB / 112线程)',
                                      selected: _auth.guestChunkSizeKb == 256 &&
                                          _auth.guestConcurrency == 112,
                                      onTap: () => _applyGuestPreset(256, 112),
                                    ),
                                    if (!QuarkProxyServer.isMobilePlatform)
                                      _PresetPill(
                                        label: '超强12M+ (256KB / 144线程)',
                                        selected:
                                            _auth.guestChunkSizeKb == 256 &&
                                                _auth.guestConcurrency == 144,
                                        onTap: () =>
                                            _applyGuestPreset(256, 144),
                                      ),
                                    _PresetPill(
                                      label: '免登均衡 (512KB / 48线程)',
                                      selected: _auth.guestChunkSizeKb == 512 &&
                                          _auth.guestConcurrency == 48,
                                      onTap: () => _applyGuestPreset(512, 48),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _ResponsiveFieldPair(
                                  first: TextField(
                                    controller: _guestChunkCtrl,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    style: const TextStyle(
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    onSubmitted: (_) =>
                                        _guestConcurrencyFocus.requestFocus(),
                                    decoration: _accelInputDecoration(
                                      context,
                                      labelText: '免登分片大小 (KB)',
                                      helperText: '建议 256 或 512 KB',
                                      suffixText: 'KB',
                                    ),
                                  ),
                                  second: TextField(
                                    controller: _guestConcurrencyCtrl,
                                    focusNode: _guestConcurrencyFocus,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.done,
                                    style: const TextStyle(
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    onSubmitted: (_) =>
                                        _saveCustomAccelConfig(),
                                    decoration: _accelInputDecoration(
                                      context,
                                      labelText: '免登并发线程数',
                                      helperText: '范围 1 ~ 160 线程',
                                      suffixText: '线程',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: DesignSystem.space4),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: FilledButton.icon(
                                    onPressed: _saveCustomAccelConfig,
                                    style: compactFilledStyle,
                                    icon: const Icon(
                                      CupertinoIcons.checkmark_alt_circle,
                                      size: 16,
                                    ),
                                    label: const Text('保存并实时生效'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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

InputDecoration _accelInputDecoration(
  BuildContext context, {
  required String labelText,
  required String helperText,
  required String suffixText,
}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  return InputDecoration(
    labelText: labelText,
    helperText: helperText,
    suffixText: suffixText,
    isDense: true,
    filled: true,
    fillColor: scheme.onSurface.withValues(alpha: isDark ? 0.065 : 0.045),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.7),
      ),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.65),
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    ),
  );
}

class _GroupedPanel extends StatelessWidget {
  const _GroupedPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: _panelColor(theme),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
        side: BorderSide(color: _panelBorderColor(theme), width: 0.9),
      ),
      child: child,
    );
  }
}

class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider({this.indent = 0, this.endIndent = 0});

  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Divider(
      height: 1,
      thickness: 0.8,
      indent: indent,
      endIndent: endIndent,
      color: theme.colorScheme.outlineVariant
          .withValues(alpha: isDark ? 0.65 : 0.55),
    );
  }
}

class _CloudDriveAccountPanel extends StatelessWidget {
  const _CloudDriveAccountPanel({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.badges,
    required this.actions,
    this.capacityRatio,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final List<Widget> badges;
  final List<Widget> actions;
  final double? capacityRatio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return _GroupedPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(
                          alpha: isDark ? 0.16 : 0.11,
                        ),
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusXl),
                      ),
                      child: Icon(icon, color: accentColor, size: 21),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                              ...badges,
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (capacityRatio != null) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius:
                              BorderRadius.circular(DesignSystem.radiusFull),
                          child: LinearProgressIndicator(
                            value: capacityRatio,
                            minHeight: 6,
                            backgroundColor: scheme.onSurface.withValues(
                              alpha: isDark ? 0.10 : 0.08,
                            ),
                            valueColor:
                                AlwaysStoppedAnimation<Color>(accentColor),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${(capacityRatio! * 100).round()}%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const _HairlineDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Wrap(
              spacing: DesignSystem.space2,
              runSpacing: DesignSystem.space2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ),
        ],
      ),
    );
  }
}

class _BuiltinPluginRow extends StatefulWidget {
  const _BuiltinPluginRow({
    required this.spec,
    required this.installed,
    required this.isCurrent,
    required this.onActivate,
  });

  final BuiltinPanPluginSpec spec;
  final bool installed;
  final bool isCurrent;
  final VoidCallback onActivate;

  @override
  State<_BuiltinPluginRow> createState() => _BuiltinPluginRowState();
}

class _BuiltinPluginRowState extends State<_BuiltinPluginRow> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onActivate,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: AnimatedContainer(
          duration: DesignSystem.motion(context),
          decoration: BoxDecoration(
            color: _hovered
                ? scheme.onSurface.withValues(alpha: isDark ? 0.045 : 0.03)
                : Colors.transparent,
            border: _focused
                ? Border.all(
                    color: scheme.primary.withValues(alpha: 0.8),
                    width: 1.5,
                  )
                : null,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          widget.spec.name,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        _BadgePill(
                          label: widget.spec.badge,
                          color: scheme.primary,
                          compact: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.spec.description,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AnimatedContainer(
                duration: DesignSystem.motion(context),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: widget.isCurrent
                      ? scheme.primary
                      : scheme.primary.withValues(
                          alpha: widget.installed
                              ? (isDark ? 0.16 : 0.10)
                              : (isDark ? 0.10 : 0.06),
                        ),
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  border: Border.all(
                    color: widget.isCurrent
                        ? Colors.transparent
                        : scheme.primary.withValues(
                            alpha: isDark ? 0.34 : 0.24,
                          ),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.isCurrent) ...[
                      Icon(
                        CupertinoIcons.checkmark_alt,
                        size: 13,
                        color: scheme.onPrimary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      widget.isCurrent
                          ? '当前使用'
                          : (widget.installed ? '切换使用' : '添加启用'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.isCurrent
                            ? scheme.onPrimary
                            : scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({
    required this.label,
    required this.color,
    this.compact = false,
    this.tabular = false,
  });

  final String label;
  final Color color;
  final bool compact;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.32 : 0.22),
          width: 0.7,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w600,
          color: color,
          height: 1.2,
          fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
        ),
      ),
    );
  }
}

class _PresetPill extends StatefulWidget {
  const _PresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PresetPill> createState() => _PresetPillState();
}

class _PresetPillState extends State<_PresetPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);

    final bgColor = widget.selected
        ? scheme.primary
        : (_hovered
            ? scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.07)
            : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.045));
    final borderColor = _focused
        ? scheme.primary
        : (widget.selected
            ? Colors.transparent
            : scheme.outlineVariant.withValues(alpha: isDark ? 0.75 : 0.65));

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: borderColor,
              width: _focused ? 1.5 : 0.9,
            ),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              color: widget.selected ? scheme.onPrimary : scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResponsiveFieldPair extends StatelessWidget {
  const _ResponsiveFieldPair({
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
        final stack = constraints.maxWidth < (textScale > 1.2 ? 420 : 340);
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: DesignSystem.space3),
              second,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: DesignSystem.space3),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}
