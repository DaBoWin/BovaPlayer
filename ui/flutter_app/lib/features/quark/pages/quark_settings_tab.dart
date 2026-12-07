import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_card.dart';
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
    super.dispose();
  }

  Future<void> _applyVipPreset(int chunkKb, int threads) async {
    _chunkCtrl.text = '$chunkKb';
    _concurrencyCtrl.text = '$threads';
    await _auth.setAccelerationConfig(
      chunkSizeKb: chunkKb,
      concurrency: threads,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('会员档位已实时生效：分片 $chunkKb KB · 并发 $threads 线程'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _applyGuestPreset(int chunkKb, int threads) async {
    _guestChunkCtrl.text = '$chunkKb';
    _guestConcurrencyCtrl.text = '$threads';
    await _auth.setAccelerationConfig(
      guestChunkSizeKb: chunkKb,
      guestConcurrency: threads,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('免登/非会员档位已实时生效：分片 $chunkKb KB · 并发 $threads 线程'),
        duration: const Duration(seconds: 2),
      ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效的正整数（分片 128~8192 KB，线程 1~160）')),
      );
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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已保存并实时热生效：会员(${vipChunk}KB/${vipThreads}线程) · 免登(${guestChunk}KB/${guestThreads}线程)',
        ),
      ),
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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已启用「${spec.name}」并设为当前首页源')),
    );
  }

  Future<void> _installAllBuiltinPanPlugins() async {
    await _store.ensureDefaultPanSourcesInstalled(force: true);
    await _store.setActiveHomeSourceId(shandianBuiltinPluginId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已一键导入全部 ${builtinPanPlugins.length} 个精选 4K 网盘源（闪电 / UC / 123 / 蜡笔 / 多多 / 米盘聚搜 / 玩偶）',
        ),
      ),
    );
  }

  Future<void> _cleanupTemp() async {
    setState(() => _isCleaning = true);
    try {
      final count = await _drive.cleanupTempFiles();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已清理 $count 个临时转存文件')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('清理失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _isCleaning = false);
    }
  }

  Future<void> _cleanupUcTemp() async {
    setState(() => _isCleaningUc = true);
    try {
      final count = await _ucDrive.cleanupTempFiles();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已清理 $count 个 UC 临时转存文件')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('清理 UC 临时文件失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _isCleaningUc = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
            DesignSystem.isMobile(context)
                ? DesignSystem.space4
                : DesignSystem.space6,
            DesignSystem.space4,
            DesignSystem.isMobile(context)
                ? DesignSystem.space4
                : DesignSystem.space6,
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
                  BovaCard(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.12),
                                borderRadius:
                                    BorderRadius.circular(DesignSystem.radiusXl),
                              ),
                              child: Icon(
                                Icons.cloud_done_outlined,
                                color: scheme.primary,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: DesignSystem.space4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        isLoggedIn
                                            ? (account?.nickname ?? '已登录夸克账号')
                                            : '夸克网盘（未登录）',
                                        style: TextStyle(
                                          fontSize: DesignSystem.textLg,
                                          fontWeight:
                                              DesignSystem.weightSemibold,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                      if (account?.isVip == true) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.amber
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: const Text(
                                            'SVIP',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.amber,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isLoggedIn
                                        ? (account != null &&
                                                account.totalCapacity > 0
                                            ? '已用 ${_formatGB(account.useCapacity)} / ${_formatGB(account.totalCapacity)}'
                                            : '已绑定夸克 Cookie，可直接解析播放分享链接')
                                        : '登录后可直接浏览个人网盘并解析播放玩偶4K等夸克分享资源',
                                    style: TextStyle(
                                      fontSize: DesignSystem.textXs,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.62),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (isLoggedIn &&
                            account != null &&
                            account.totalCapacity > 0) ...[
                          const SizedBox(height: DesignSystem.space4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: (account.useCapacity /
                                      account.totalCapacity)
                                  .clamp(0.0, 1.0),
                              minHeight: 6,
                            ),
                          ),
                        ],
                        const SizedBox(height: DesignSystem.space4),
                        Wrap(
                          spacing: DesignSystem.space2,
                          runSpacing: DesignSystem.space2,
                          children: [
                            if (!isLoggedIn)
                              FilledButton.icon(
                                onPressed: () => QuarkLoginDialog.show(context),
                                icon: const Icon(Icons.qr_code_scanner_rounded,
                                    size: 18),
                                label: const Text('扫码 / Cookie 登录'),
                              )
                            else ...[
                              FilledButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const QuarkDriveBrowserPage(),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.folder_open_rounded,
                                    size: 18),
                                label: const Text('浏览我的夸克网盘'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _isCleaning ? null : _cleanupTemp,
                                icon: const Icon(
                                    Icons.cleaning_services_outlined,
                                    size: 18),
                                label: Text(
                                    _isCleaning ? '清理中...' : '清理临时转存'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => QuarkLoginDialog.show(context),
                                icon: const Icon(Icons.swap_horiz_rounded,
                                    size: 18),
                                label: const Text('切换账号'),
                              ),
                              TextButton.icon(
                                onPressed: _auth.logout,
                                icon: Icon(Icons.logout_rounded,
                                    size: 18, color: scheme.error),
                                label: Text('退出登录',
                                    style: TextStyle(color: scheme.error)),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space4),
                  // UC 网盘账号卡片
                  BovaCard(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: Colors.orange.withValues(alpha: 0.14),
                                borderRadius:
                                    BorderRadius.circular(DesignSystem.radiusXl),
                              ),
                              child: const Icon(
                                Icons.cloud_circle_outlined,
                                color: Colors.orange,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: DesignSystem.space4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        isUcLoggedIn
                                            ? (ucAccount?.nickname ?? '已登录 UC 网盘')
                                            : 'UC网盘（免配置 · 免登录直连）',
                                        style: TextStyle(
                                          fontSize: DesignSystem.textLg,
                                          fontWeight:
                                              DesignSystem.weightSemibold,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                      if (ucAccount?.isVip == true) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.amber
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: const Text(
                                            'VIP',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.amber,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isUcLoggedIn
                                        ? (ucAccount != null &&
                                                ucAccount.totalCapacity > 0
                                            ? '已用 ${_formatGB(ucAccount.useCapacity)} / ${_formatGB(ucAccount.totalCapacity)}'
                                            : '已绑定 UC Cookie，支持多线程分片加速')
                                        : QuarkProxyServer.isMobilePlatform
                                            ? '免登录免配置 · 移动端默认启用「${_auth.guestConcurrency}并发线程 × ${_auth.guestChunkSizeKb}KB」均衡高速引擎'
                                            : '免登录免配置 · 已默认启用「4独立会话 × ${_auth.guestConcurrency}并发线程 × ${_auth.guestChunkSizeKb}KB」条带化满速引擎 (10MB/s+)',
                                    style: TextStyle(
                                      fontSize: DesignSystem.textXs,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.62),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: DesignSystem.space4),
                        Wrap(
                          spacing: DesignSystem.space2,
                          runSpacing: DesignSystem.space2,
                          children: [
                            if (!isUcLoggedIn)
                              OutlinedButton.icon(
                                onPressed: () => UcLoginDialog.show(context),
                                icon: const Icon(Icons.qr_code_2_rounded,
                                    size: 18),
                                label: const Text('可选：绑定 UC 账号'),
                              )
                            else ...[
                              OutlinedButton.icon(
                                onPressed: _isCleaningUc ? null : _cleanupUcTemp,
                                icon: const Icon(
                                    Icons.cleaning_services_outlined,
                                    size: 18),
                                label: Text(
                                    _isCleaningUc ? '清理中...' : '清理 UC 临时转存'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => UcLoginDialog.show(context),
                                icon: const Icon(Icons.swap_horiz_rounded,
                                    size: 18),
                                label: const Text('切换 UC 账号'),
                              ),
                              TextButton.icon(
                                onPressed: _ucAuth.logout,
                                icon: Icon(Icons.logout_rounded,
                                    size: 18, color: scheme.error),
                                label: Text('退出 UC',
                                    style: TextStyle(color: scheme.error)),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space4),
                  // 123 云盘账号卡片
                  BovaCard(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: Colors.blue.withValues(alpha: 0.14),
                                borderRadius:
                                    BorderRadius.circular(DesignSystem.radiusXl),
                              ),
                              child: const Icon(
                                Icons.cloud_queue_rounded,
                                color: Colors.blue,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: DesignSystem.space4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        isPan123LoggedIn
                                            ? (pan123Account?.nickname ??
                                                '已登录 123 云盘')
                                            : '123云盘（免配置 · 免登录直连）',
                                        style: TextStyle(
                                          fontSize: DesignSystem.textLg,
                                          fontWeight:
                                              DesignSystem.weightSemibold,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                      if (pan123Account?.isVip == true) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.amber
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: const Text(
                                            'VIP',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.amber,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isPan123LoggedIn
                                        ? (pan123Account != null &&
                                                pan123Account.totalCapacity > 0
                                            ? '已用 ${_formatGB(pan123Account.useCapacity)} / ${_formatGB(pan123Account.totalCapacity)}'
                                            : '已绑定 123 云盘 Token，支持多线程分片加速')
                                        : '免登录免配置 · 已默认启用多线程分片预取加速播放',
                                    style: TextStyle(
                                      fontSize: DesignSystem.textXs,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.62),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: DesignSystem.space4),
                        Wrap(
                          spacing: DesignSystem.space2,
                          runSpacing: DesignSystem.space2,
                          children: [
                            if (!isPan123LoggedIn)
                              OutlinedButton.icon(
                                onPressed: () => Pan123LoginDialog.show(context),
                                icon: const Icon(Icons.login_rounded, size: 18),
                                label: const Text('可选：绑定 123 账号'),
                              )
                            else ...[
                              OutlinedButton.icon(
                                onPressed: () => Pan123LoginDialog.show(context),
                                icon: const Icon(Icons.swap_horiz_rounded,
                                    size: 18),
                                label: const Text('切换 123 账号'),
                              ),
                              TextButton.icon(
                                onPressed: _pan123Auth.logout,
                                icon: Icon(Icons.logout_rounded,
                                    size: 18, color: scheme.error),
                                label: Text('退出 123',
                                    style: TextStyle(color: scheme.error)),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space4),
                  BovaCard(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.auto_awesome_rounded,
                                color: scheme.primary, size: 22),
                            const SizedBox(width: 10),
                            Text(
                              '玩偶4K JS 联动插件',
                              style: TextStyle(
                                fontSize: DesignSystem.textBase,
                                fontWeight: DesignSystem.weightSemibold,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: DesignSystem.space2),
                        Text(
                          '已从牛虎 TVBox 精选实测内置 ${builtinPanPlugins.length} 套高质量 4K 网盘源（自动识别并展开 UC网盘、123云盘、夸克网盘分享目录）：',
                          style: TextStyle(
                            fontSize: DesignSystem.textXs,
                            color: scheme.onSurface.withValues(alpha: 0.65),
                            height: 1.55,
                          ),
                        ),
                        const SizedBox(height: DesignSystem.space3),
                        FilledButton.icon(
                          onPressed: _installAllBuiltinPanPlugins,
                          icon: const Icon(Icons.playlist_add_check_rounded,
                              size: 18),
                          label: Text(
                            woggInstalled
                                ? '刷新并启用全部 ${builtinPanPlugins.length} 个精选 4K 网盘源'
                                : '一键导入全部 ${builtinPanPlugins.length} 个精选 4K 网盘源',
                          ),
                        ),
                        const SizedBox(height: DesignSystem.space3),
                        ...builtinPanPlugins.map((spec) {
                          final installed = _store.sources
                              .any((s) => s.id == spec.id && s.enabled);
                          final isCurrent = _store.activeHomeSourceId == spec.id;
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest
                                    .withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(
                                    DesignSystem.radiusLg),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                spec.name,
                                                style: TextStyle(
                                                  fontSize: DesignSystem.textSm,
                                                  fontWeight: DesignSystem
                                                      .weightSemibold,
                                                  color: scheme.onSurface,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: scheme.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                spec.badge,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                  color: scheme.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          spec.description,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.6),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton(
                                    onPressed: () => _installBuiltinSpec(spec),
                                    child: Text(
                                      isCurrent
                                          ? '当前使用'
                                          : (installed ? '切换使用' : '添加启用'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space4),
                  BovaCard(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.speed_rounded,
                                color: scheme.primary, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '多线程播放加速',
                                style: TextStyle(
                                  fontSize: DesignSystem.textBase,
                                  fontWeight: DesignSystem.weightSemibold,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            Switch(
                              value: _auth.proxyEnabled,
                              onChanged: (v) =>
                                  _auth.setAccelerationConfig(proxyEnabled: v),
                            ),
                          ],
                        ),
                        Text(
                          '会员档当前：${_auth.chunkSizeKb} KB / ${_auth.concurrency} 线程  |  '
                          '免登档当前：${_auth.guestChunkSizeKb} KB / ${_auth.guestConcurrency} 线程\n'
                          '两套配置独立生效、互不干扰，修改保存后对正在播放的视频实时热生效。',
                          style: TextStyle(
                            fontSize: DesignSystem.textXs,
                            color: scheme.onSurface.withValues(alpha: 0.65),
                            height: 1.5,
                          ),
                        ),
                        if (_auth.proxyEnabled) ...[
                          const SizedBox(height: DesignSystem.space4),
                          Text(
                            '1. 会员直连档（作用于已登录 VIP 的夸克 / UC / 123）',
                            style: TextStyle(
                              fontSize: DesignSystem.textSm,
                              fontWeight: DesignSystem.weightSemibold,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                label: const Text('会员高速 (1024KB / 10线程)'),
                                selected: _auth.chunkSizeKb == 1024 &&
                                    _auth.concurrency == 10,
                                onSelected: (_) => _applyVipPreset(1024, 10),
                              ),
                              ChoiceChip(
                                label: const Text('大缓冲均衡 (2048KB / 6线程)'),
                                selected: _auth.chunkSizeKb == 2048 &&
                                    _auth.concurrency == 6,
                                onSelected: (_) => _applyVipPreset(2048, 6),
                              ),
                              ChoiceChip(
                                label: const Text('防限速保守 (1024KB / 4线程)'),
                                selected: _auth.chunkSizeKb == 1024 &&
                                    _auth.concurrency == 4,
                                onSelected: (_) => _applyVipPreset(1024, 4),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _chunkCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onSubmitted: (_) => _saveCustomAccelConfig(),
                                  decoration: const InputDecoration(
                                    labelText: '会员分片大小 (KB)',
                                    helperText: '范围 128 ~ 8192 KB',
                                    suffixText: 'KB',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: DesignSystem.space3),
                              Expanded(
                                child: TextField(
                                  controller: _concurrencyCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onSubmitted: (_) => _saveCustomAccelConfig(),
                                  decoration: const InputDecoration(
                                    labelText: '会员并发线程数',
                                    helperText: '建议 6 ~ 16 线程',
                                    suffixText: '线程',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Divider(height: 1),
                          ),
                          Text(
                            '2. 免登 / 非会员极速档（作用于 UC免登 / 123免登 / 夸克非会员）',
                            style: TextStyle(
                              fontSize: DesignSystem.textSm,
                              fontWeight: DesignSystem.weightSemibold,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (QuarkProxyServer.isMobilePlatform)
                                ChoiceChip(
                                  label: const Text('移动端推荐 (512KB / 32线程)'),
                                  selected: _auth.guestChunkSizeKb == 512 &&
                                      _auth.guestConcurrency == 32,
                                  onSelected: (_) => _applyGuestPreset(512, 32),
                                ),
                              ChoiceChip(
                                label: const Text('极速10M+ (256KB / 112线程)'),
                                selected: _auth.guestChunkSizeKb == 256 &&
                                    _auth.guestConcurrency == 112,
                                onSelected: (_) => _applyGuestPreset(256, 112),
                              ),
                              if (!QuarkProxyServer.isMobilePlatform)
                                ChoiceChip(
                                  label: const Text('超强12M+ (256KB / 144线程)'),
                                  selected: _auth.guestChunkSizeKb == 256 &&
                                      _auth.guestConcurrency == 144,
                                  onSelected: (_) =>
                                      _applyGuestPreset(256, 144),
                                ),
                              ChoiceChip(
                                label: const Text('免登均衡 (512KB / 48线程)'),
                                selected: _auth.guestChunkSizeKb == 512 &&
                                    _auth.guestConcurrency == 48,
                                onSelected: (_) => _applyGuestPreset(512, 48),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _guestChunkCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onSubmitted: (_) => _saveCustomAccelConfig(),
                                  decoration: const InputDecoration(
                                    labelText: '免登分片大小 (KB)',
                                    helperText: '建议 256 或 512 KB',
                                    suffixText: 'KB',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: DesignSystem.space3),
                              Expanded(
                                child: TextField(
                                  controller: _guestConcurrencyCtrl,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onSubmitted: (_) => _saveCustomAccelConfig(),
                                  decoration: const InputDecoration(
                                    labelText: '免登并发线程数',
                                    helperText: '范围 1 ~ 160 线程',
                                    suffixText: '线程',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: DesignSystem.space4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              onPressed: _saveCustomAccelConfig,
                              icon: const Icon(Icons.save_rounded, size: 18),
                              label: const Text('保存并实时生效'),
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
