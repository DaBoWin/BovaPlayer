import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../services/cloud_drive_services.dart';
import '../services/quark_auth_service.dart';
import '../widgets/qr_matrix_widget.dart';

class UcLoginDialog extends StatefulWidget {
  const UcLoginDialog({super.key});

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (_) => const UcLoginDialog(),
    );
  }

  @override
  State<UcLoginDialog> createState() => _UcLoginDialogState();
}

class _UcLoginDialogState extends State<UcLoginDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _cookieCtrl = TextEditingController();
  final _auth = UcAuthService.instance;

  String? _qrUrl;
  String _qrStatusText = '正在生成 UC 网盘登录二维码...';
  bool _isLoadingQr = true;
  bool _isSubmittingCookie = false;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _initQrLogin();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tabController.dispose();
    _cookieCtrl.dispose();
    super.dispose();
  }

  Future<void> _initQrLogin() async {
    _pollTimer?.cancel();
    setState(() {
      _isLoadingQr = true;
      _error = null;
      _qrStatusText = '正在生成 UC 网盘登录二维码...';
    });
    try {
      final session = await _auth.startQrLogin();
      if (!mounted) return;
      setState(() {
        _qrUrl = session.qrUrl;
        _isLoadingQr = false;
        _qrStatusText = '请使用手机「UC 浏览器 App」扫码并确认登录';
      });
      _startPolling(session);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingQr = false;
        _qrStatusText = '二维码获取失败：$e';
      });
    }
  }

  void _startPolling(QuarkQrSession session) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted) return;
      final res = await _auth.pollQrLogin(session);
      if (!mounted) return;
      switch (res.status) {
        case QuarkQrPollStatus.waiting:
          break;
        case QuarkQrPollStatus.scanned:
          setState(() => _qrStatusText = '已扫码，请在手机上确认登录...');
          break;
        case QuarkQrPollStatus.confirmed:
          _pollTimer?.cancel();
          Navigator.of(context).pop(true);
          break;
        case QuarkQrPollStatus.expired:
          _pollTimer?.cancel();
          setState(() => _qrStatusText = '二维码已过期，请点击刷新');
          break;
        case QuarkQrPollStatus.error:
          _pollTimer?.cancel();
          setState(
              () => _qrStatusText = res.message ?? '扫码登录失败，可改用 Cookie 登录');
          break;
      }
    });
  }

  Future<void> _submitCookie() async {
    setState(() {
      _isSubmittingCookie = true;
      _error = null;
    });
    try {
      await _auth.validateAndSaveCookie(_cookieCtrl.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmittingCookie = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
      title: const Text('登录 UC 网盘'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: '扫码登录'),
                Tab(text: 'Cookie 登录'),
              ],
            ),
            const SizedBox(height: DesignSystem.space4),
            SizedBox(
              height: 270,
              child: TabBarView(
                controller: _tabController,
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isLoadingQr)
                        CircularProgressIndicator(color: scheme.primary)
                      else if (_qrUrl != null)
                        QrMatrixWidget(
                          data: _qrUrl!,
                          size: 176,
                        )
                      else
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: 96,
                          color: scheme.onSurface.withValues(alpha: 0.4),
                        ),
                      const SizedBox(height: DesignSystem.space3),
                      Text(
                        _qrStatusText,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          color: scheme.onSurface.withValues(alpha: 0.7),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _initQrLogin,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('刷新二维码'),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '在浏览器登录 drive.uc.cn 后，打开开发者工具复制请求头中的 Cookie 粘贴到下方：',
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      TextField(
                        controller: _cookieCtrl,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'UC 网盘 Cookie',
                          hintText: '__pus=...; ...',
                          alignLabelWithHint: true,
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.error,
                            fontSize: DesignSystem.textXs,
                          ),
                        ),
                      ],
                      const Spacer(),
                      FilledButton(
                        onPressed: _isSubmittingCookie ? null : _submitCookie,
                        child: Text(_isSubmittingCookie ? '验证中...' : '验证并登录'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class Pan123LoginDialog extends StatefulWidget {
  const Pan123LoginDialog({super.key});

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (_) => const Pan123LoginDialog(),
    );
  }

  @override
  State<Pan123LoginDialog> createState() => _Pan123LoginDialogState();
}

class _Pan123LoginDialogState extends State<Pan123LoginDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _passportCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _auth = Pan123AuthService.instance;

  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _passportCtrl.dispose();
    _passwordCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      await _auth.loginWithPassword(
        passport: _passportCtrl.text,
        password: _passwordCtrl.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _submitToken() async {
    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      await _auth.validateAndSaveToken(_tokenCtrl.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
      title: const Text('登录 123 云盘'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: '账号密码登录'),
                Tab(text: 'Token 登录'),
              ],
            ),
            const SizedBox(height: DesignSystem.space4),
            SizedBox(
              height: 260,
              child: TabBarView(
                controller: _tabController,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _passportCtrl,
                        decoration: const InputDecoration(
                          labelText: '手机号 / 邮箱',
                          hintText: '输入 123 云盘登录账号',
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: '登录密码',
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.error,
                            fontSize: DesignSystem.textXs,
                          ),
                        ),
                      ],
                      const Spacer(),
                      FilledButton(
                        onPressed: _isSubmitting ? null : _submitPassword,
                        child: Text(_isSubmitting ? '登录中...' : '登录 123 云盘'),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '在浏览器登录 www.123pan.com 后，复制请求头中的 Authorization (Bearer ...) 粘贴到下方：',
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      TextField(
                        controller: _tokenCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Authorization Token',
                          hintText: 'eyJhbGciOi...',
                          alignLabelWithHint: true,
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.error,
                            fontSize: DesignSystem.textXs,
                          ),
                        ),
                      ],
                      const Spacer(),
                      FilledButton(
                        onPressed: _isSubmitting ? null : _submitToken,
                        child: Text(_isSubmitting ? '验证中...' : '验证并保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
