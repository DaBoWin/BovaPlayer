import 'dart:async';

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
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

class _UcLoginDialogState extends State<UcLoginDialog> {
  final _cookieCtrl = TextEditingController();
  final _auth = UcAuthService.instance;

  int _activeTab = 0;
  String? _qrUrl;
  String _qrStatusText = '正在生成 UC 网盘登录二维码...';
  QuarkQrPollStatus? _qrPollStatus;
  bool _isLoadingQr = true;
  bool _isSubmittingCookie = false;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _initQrLogin();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cookieCtrl.dispose();
    super.dispose();
  }

  Future<void> _initQrLogin() async {
    _pollTimer?.cancel();
    setState(() {
      _isLoadingQr = true;
      _error = null;
      _qrPollStatus = null;
      _qrStatusText = '正在生成 UC 网盘登录二维码...';
    });
    try {
      final session = await _auth.startQrLogin();
      if (!mounted) return;
      setState(() {
        _qrUrl = session.qrUrl;
        _isLoadingQr = false;
        _qrPollStatus = QuarkQrPollStatus.waiting;
        _qrStatusText = '请使用手机「UC 浏览器 App」扫码并确认登录';
      });
      _startPolling(session);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingQr = false;
        _qrPollStatus = QuarkQrPollStatus.error;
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
          setState(() {
            _qrPollStatus = QuarkQrPollStatus.scanned;
            _qrStatusText = '已扫码，请在手机上确认登录...';
          });
          break;
        case QuarkQrPollStatus.confirmed:
          _pollTimer?.cancel();
          Navigator.of(context).pop(true);
          break;
        case QuarkQrPollStatus.expired:
          _pollTimer?.cancel();
          setState(() {
            _qrPollStatus = QuarkQrPollStatus.expired;
            _qrStatusText = '二维码已过期，请点击刷新';
          });
          break;
        case QuarkQrPollStatus.error:
          _pollTimer?.cancel();
          setState(() {
            _qrPollStatus = QuarkQrPollStatus.error;
            _qrStatusText = res.message ?? '扫码登录失败，可改用 Cookie 登录';
          });
          break;
      }
    });
  }

  Future<void> _submitCookie() async {
    if (_isSubmittingCookie) return;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);

    return _CloudDialogFrame(
      icon: CupertinoIcons.cloud_bolt_fill,
      accentColor: accent,
      title: '登录 UC 网盘',
      subtitle: '可选绑定个人 UC 账号，支持网盘转存与会员高速直连',
      selectedTab: _activeTab,
      tabs: const [
        (CupertinoIcons.qrcode, '扫码登录'),
        (CupertinoIcons.doc_text, 'Cookie 登录'),
      ],
      onTabChanged: (idx) => setState(() {
        _activeTab = idx;
        _error = null;
      }),
      onClose: () => Navigator.of(context).pop(false),
      child: _activeTab == 0
          ? _buildQrTab(context)
          : _buildCookieTab(context),
    );
  }

  Widget _buildQrTab(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isScanned = _qrPollStatus == QuarkQrPollStatus.scanned;
    final isIssue = _qrPollStatus == QuarkQrPollStatus.expired ||
        _qrPollStatus == QuarkQrPollStatus.error;

    final statusColor = isScanned
        ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
        : isIssue
            ? scheme.error
            : scheme.onSurfaceVariant;
    final statusIcon = isScanned
        ? CupertinoIcons.checkmark_circle_fill
        : isIssue
            ? CupertinoIcons.exclamationmark_triangle_fill
            : CupertinoIcons.qrcode_viewfinder;

    return Column(
      key: const ValueKey('uc_qr_tab'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 204,
          height: 204,
          decoration: BoxDecoration(
            color: _qrUrl != null && !_isLoadingQr
                ? Colors.white
                : scheme.surface,
            borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
            border: Border.all(
              color: isScanned
                  ? statusColor
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : scheme.outlineVariant.withValues(alpha: 0.8)),
              width: isScanned ? 1.8 : 1,
            ),
            boxShadow: isDark ? null : DesignSystem.shadowSm,
          ),
          alignment: Alignment.center,
          child: _isLoadingQr
              ? const CupertinoActivityIndicator(radius: 14)
              : _qrUrl != null
                  ? Stack(
                      alignment: Alignment.center,
                      children: [
                        QrMatrixWidget(
                          data: _qrUrl!,
                          size: 184,
                        ),
                        if (_qrPollStatus == QuarkQrPollStatus.expired)
                          Positioned.fill(
                            child: Material(
                              color: Colors.black.withValues(alpha: 0.68),
                              borderRadius: BorderRadius.circular(14),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: _initQrLogin,
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      CupertinoIcons.refresh_circled_solid,
                                      color: Colors.white,
                                      size: 32,
                                    ),
                                    SizedBox(height: 6),
                                    Text(
                                      '二维码已过期，点击刷新',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    )
                  : Icon(
                      CupertinoIcons.qrcode,
                      size: 72,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                    ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: isDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: statusColor.withValues(alpha: isDark ? 0.30 : 0.22),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(statusIcon, size: 14, color: statusColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _qrStatusText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isScanned ? statusColor : scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const _GuidanceCard(
          steps: [
            '打开手机「UC 浏览器 App」，进入扫一扫',
            '扫描上方二维码并在手机端点击确认登录',
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _isLoadingQr ? null : _initQrLogin,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            minimumSize: const Size(0, 38),
          ),
          icon: const Icon(CupertinoIcons.refresh, size: 15),
          label: const Text('刷新二维码'),
        ),
      ],
    );
  }

  Widget _buildCookieTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('uc_cookie_tab'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GuidanceCard(
          steps: [
            '在浏览器访问并登录 drive.uc.cn',
            '打开开发者工具（Network），复制请求头中的 Cookie 粘贴到下方',
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _cookieCtrl,
          maxLines: 4,
          minLines: 3,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submitCookie(),
          style: const TextStyle(fontSize: 13, height: 1.45),
          decoration: _dialogInputDecoration(
            context,
            labelText: 'UC 网盘 Cookie',
            hintText: '__pus=...; ...',
            alignLabelWithHint: true,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _isSubmittingCookie ? null : _submitCookie,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            minimumSize: const Size.fromHeight(44),
          ),
          child: _isSubmittingCookie
              ? _LoadingButtonLabel(
                  label: '验证中...',
                  color: scheme.onPrimary,
                )
              : const Text('验证并登录'),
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

class _Pan123LoginDialogState extends State<Pan123LoginDialog> {
  final _passportCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _passwordFocus = FocusNode();
  final _auth = Pan123AuthService.instance;

  int _activeTab = 0;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _error;

  @override
  void dispose() {
    _passportCtrl.dispose();
    _passwordCtrl.dispose();
    _tokenCtrl.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    if (_isSubmitting) return;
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
    if (_isSubmitting) return;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1);

    return _CloudDialogFrame(
      icon: CupertinoIcons.cloud_download_fill,
      accentColor: accent,
      title: '登录 123 云盘',
      subtitle: '可选绑定个人账号，解锁会员高速通道与完整配额',
      selectedTab: _activeTab,
      tabs: const [
        (CupertinoIcons.person, '账号密码登录'),
        (CupertinoIcons.lock_shield, 'Token 登录'),
      ],
      onTabChanged: (idx) => setState(() {
        _activeTab = idx;
        _error = null;
      }),
      onClose: () => Navigator.of(context).pop(false),
      child: _activeTab == 0
          ? _buildPasswordTab(context)
          : _buildTokenTab(context),
    );
  }

  Widget _buildPasswordTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('pan123_password_tab'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _passportCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          onSubmitted: (_) => _passwordFocus.requestFocus(),
          decoration: _dialogInputDecoration(
            context,
            labelText: '手机号 / 邮箱',
            hintText: '输入 123 云盘登录账号',
            prefixIcon: const Icon(CupertinoIcons.person, size: 18),
          ),
        ),
        const SizedBox(height: DesignSystem.space3),
        TextField(
          controller: _passwordCtrl,
          focusNode: _passwordFocus,
          obscureText: _obscurePassword,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submitPassword(),
          decoration: _dialogInputDecoration(
            context,
            labelText: '登录密码',
            prefixIcon: const Icon(CupertinoIcons.lock, size: 18),
            suffixIcon: IconButton(
              tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? CupertinoIcons.eye
                    : CupertinoIcons.eye_slash,
                size: 18,
              ),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _isSubmitting ? null : _submitPassword,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            minimumSize: const Size.fromHeight(44),
          ),
          child: _isSubmitting
              ? _LoadingButtonLabel(
                  label: '登录中...',
                  color: scheme.onPrimary,
                )
              : const Text('登录 123 云盘'),
        ),
      ],
    );
  }

  Widget _buildTokenTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('pan123_token_tab'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GuidanceCard(
          steps: [
            '在浏览器访问并登录 www.123pan.com',
            '打开开发者工具，复制请求头中的 Authorization (Bearer ...) 粘贴到下方',
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _tokenCtrl,
          maxLines: 3,
          minLines: 2,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submitToken(),
          style: const TextStyle(fontSize: 13, height: 1.45),
          decoration: _dialogInputDecoration(
            context,
            labelText: 'Authorization Token',
            hintText: 'eyJhbGciOi...',
            alignLabelWithHint: true,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _isSubmitting ? null : _submitToken,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            minimumSize: const Size.fromHeight(44),
          ),
          child: _isSubmitting
              ? _LoadingButtonLabel(
                  label: '验证中...',
                  color: scheme.onPrimary,
                )
              : const Text('验证并保存'),
        ),
      ],
    );
  }
}

InputDecoration _dialogInputDecoration(
  BuildContext context, {
  required String labelText,
  String? hintText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool alignLabelWithHint = false,
}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    alignLabelWithHint: alignLabelWithHint,
    isDense: true,
    filled: true,
    fillColor: scheme.onSurface.withValues(alpha: isDark ? 0.065 : 0.045),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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

class _CloudDialogFrame extends StatelessWidget {
  const _CloudDialogFrame({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.selectedTab,
    required this.tabs,
    required this.onTabChanged,
    required this.onClose,
    required this.child,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final int selectedTab;
  final List<(IconData icon, String label)> tabs;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final panelColor =
        theme.cardTheme.color ?? scheme.surfaceContainerHighest;
    final shape = theme.cardTheme.shape;
    final borderColor =
        shape is RoundedRectangleBorder && shape.side != BorderSide.none
            ? shape.side.color
            : scheme.outlineVariant.withValues(alpha: isDark ? 0.85 : 0.7);

    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 448, maxHeight: maxHeight),
        child: Material(
          color: panelColor,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
            side: BorderSide(color: borderColor, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(
                          alpha: isDark ? 0.16 : 0.11,
                        ),
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusLg),
                      ),
                      child: Icon(icon, color: accentColor, size: 19),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: onClose,
                      icon: Icon(
                        CupertinoIcons.xmark,
                        size: 17,
                        color: scheme.onSurfaceVariant,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 0.8,
                color: scheme.outlineVariant
                    .withValues(alpha: isDark ? 0.65 : 0.55),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                child: _DialogSegmentedControl(
                  selectedIndex: selectedTab,
                  items: tabs,
                  onChanged: onTabChanged,
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                  child: AnimatedSwitcher(
                    duration: DesignSystem.motion(context),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: child,
                  ),
                ),
              ),
              Divider(
                height: 1,
                thickness: 0.8,
                color: scheme.outlineVariant
                    .withValues(alpha: isDark ? 0.65 : 0.55),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onClose,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 38),
                    ),
                    child: const Text('关闭'),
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

class _GuidanceCard extends StatelessWidget {
  const _GuidanceCard({required this.steps});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) const SizedBox(height: 5),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 17,
                  height: 17,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${i + 1}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    steps[i],
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(
          color: scheme.error.withValues(alpha: 0.25),
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 16,
            color: scheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingButtonLabel extends StatelessWidget {
  const _LoadingButtonLabel({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2, color: color),
        ),
        const SizedBox(width: 8),
        Text(label),
      ],
    );
  }
}

class _DialogSegmentedControl extends StatelessWidget {
  const _DialogSegmentedControl({
    required this.selectedIndex,
    required this.items,
    required this.onChanged,
  });

  final int selectedIndex;
  final List<(IconData icon, String label)> items;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.7 : 0.6),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: _SegmentPillItem(
                icon: items[i].$1,
                label: items[i].$2,
                selected: i == selectedIndex,
                onTap: () => onChanged(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentPillItem extends StatefulWidget {
  const _SegmentPillItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SegmentPillItem> createState() => _SegmentPillItemState();
}

class _SegmentPillItemState extends State<_SegmentPillItem> {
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
        onTap: widget.onTap,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        child: AnimatedContainer(
          duration: DesignSystem.motion(context),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: widget.selected
                ? scheme.primary
                : (_hovered
                    ? scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.05)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
            border: Border.all(
              color: _focused ? scheme.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 14.5,
                color: widget.selected
                    ? scheme.onPrimary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                    color: widget.selected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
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
