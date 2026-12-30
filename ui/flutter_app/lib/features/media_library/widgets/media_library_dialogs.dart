import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/bova_icons.dart';
import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_text_field.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/media_source.dart';

class EmbySourceFormData {
  final String name;
  final String url;
  final String username;
  final String password;

  const EmbySourceFormData({
    required this.name,
    required this.url,
    required this.username,
    required this.password,
  });
}

class NetworkSourceFormData {
  final String name;
  final String host;
  final int port;
  final String username;
  final String password;
  final String shareName;
  final String workgroup;
  final bool savePassword;

  const NetworkSourceFormData({
    required this.name,
    required this.host,
    required this.port,
    required this.username,
    required this.password,
    required this.shareName,
    required this.workgroup,
    required this.savePassword,
  });
}

Color _protocolColor(SourceType type, Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return switch (type) {
    SourceType.emby =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
    SourceType.smb =>
      isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
    SourceType.ftp =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
  };
}

String _protocolShortLabel(SourceType type) {
  return switch (type) {
    SourceType.emby => 'EMBY',
    SourceType.smb => 'SMB',
    SourceType.ftp => 'FTP',
  };
}

IconData _protocolIcon(SourceType type) {
  return switch (type) {
    SourceType.emby => BovaIcons.cloudOutline,
    SourceType.smb => BovaIcons.folderOutline,
    SourceType.ftp => BovaIcons.uploadOutline,
  };
}

RoundedRectangleBorder _dialogShape(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  return RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(20),
    side: BorderSide(
      color: scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.7),
      width: 0.5,
    ),
  );
}

Color _dialogSurface(BuildContext context) {
  final theme = Theme.of(context);
  return theme.cardTheme.color ?? theme.colorScheme.surfaceContainerHighest;
}

Future<void> showAddSourcePickerSheet(
  BuildContext context, {
  required ValueChanged<SourceType> onSelected,
}) async {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _dialogSurface(context),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      side: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: isDark ? 0.5 : 0.65),
        width: 0.5,
      ),
    ),
    builder: (sheetContext) {
      final sheetTheme = Theme.of(sheetContext);
      final sheetScheme = sheetTheme.colorScheme;
      final l = S.of(sheetContext);
      return SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  DesignSystem.space5,
                  DesignSystem.space3,
                  DesignSystem.space5,
                  DesignSystem.space5,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: sheetScheme.onSurface.withValues(alpha: 0.18),
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusFull),
                      ),
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    Text(
                      l.mediaSourceAdd,
                      style: sheetTheme.textTheme.titleLarge?.copyWith(
                        fontWeight: DesignSystem.weightSemibold,
                        color: sheetScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l.mediaSourceSelectProtocol,
                      textAlign: TextAlign.center,
                      style: sheetTheme.textTheme.bodySmall?.copyWith(
                        color: sheetScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: DesignSystem.space5),
                    _SheetTile(
                      icon: _protocolIcon(SourceType.emby),
                      accent: _protocolColor(
                        SourceType.emby,
                        sheetTheme.brightness,
                      ),
                      title: l.addEmbyServer,
                      subtitle: l.mediaSourceEmbyDesc,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        onSelected(SourceType.emby);
                      },
                    ),
                    _SheetTile(
                      icon: _protocolIcon(SourceType.smb),
                      accent: _protocolColor(
                        SourceType.smb,
                        sheetTheme.brightness,
                      ),
                      title: l.addSmbShare,
                      subtitle: l.mediaSourceSmbDesc,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        onSelected(SourceType.smb);
                      },
                    ),
                    _SheetTile(
                      icon: _protocolIcon(SourceType.ftp),
                      accent: _protocolColor(
                        SourceType.ftp,
                        sheetTheme.brightness,
                      ),
                      title: l.addFtpServer,
                      subtitle: l.mediaSourceFtpDesc,
                      isLast: true,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        onSelected(SourceType.ftp);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<void> showSourceOptionsSheet(
  BuildContext context, {
  required MediaSource source,
  required VoidCallback onEdit,
  required VoidCallback onDelete,
}) async {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _dialogSurface(context),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      side: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: isDark ? 0.5 : 0.65),
        width: 0.5,
      ),
    ),
    builder: (sheetContext) {
      final sheetTheme = Theme.of(sheetContext);
      final sheetScheme = sheetTheme.colorScheme;
      final sheetDark = sheetTheme.brightness == Brightness.dark;
      final accent = _protocolColor(source.type, sheetTheme.brightness);
      final l = S.of(sheetContext);

      return SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  DesignSystem.space5,
                  DesignSystem.space3,
                  DesignSystem.space5,
                  DesignSystem.space5,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: sheetScheme.onSurface.withValues(alpha: 0.18),
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusFull),
                      ),
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            source.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sheetTheme.textTheme.titleLarge?.copyWith(
                              fontWeight: DesignSystem.weightSemibold,
                              color: sheetScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _DialogProtocolChip(
                          label: _protocolShortLabel(source.type),
                          color: accent,
                          isDark: sheetDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    _ActionTile(
                      icon: BovaIcons.editOutline,
                      title: l.mediaSourceEdit,
                      color: sheetScheme.onSurface,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        onEdit();
                      },
                    ),
                    _ActionTile(
                      icon: BovaIcons.deleteOutline,
                      title: l.mediaSourceDelete,
                      color: sheetScheme.error,
                      isDestructive: true,
                      isLast: true,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        onDelete();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<EmbySourceFormData?> showEmbySourceDialog(
  BuildContext context, {
  MediaSource? initialSource,
  required Future<String?> Function({
    required String url,
    required String username,
    required String password,
  }) onTestConnection,
}) {
  return showDialog<EmbySourceFormData>(
    context: context,
    builder: (_) => _EmbySourceDialog(
      initialSource: initialSource,
      onTestConnection: onTestConnection,
    ),
  );
}

/// The form owns its controllers for exactly the lifetime of the dialog route.
class _EmbySourceDialog extends StatefulWidget {
  const _EmbySourceDialog({
    required this.initialSource,
    required this.onTestConnection,
  });

  final MediaSource? initialSource;
  final Future<String?> Function({
    required String url,
    required String username,
    required String password,
  }) onTestConnection;

  @override
  State<_EmbySourceDialog> createState() => _EmbySourceDialogState();
}

class _EmbySourceDialogState extends State<_EmbySourceDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  bool _testing = false;
  bool? _testSucceeded;
  String? _testMessage;

  bool get _isEdit => widget.initialSource != null;

  @override
  void initState() {
    super.initState();
    final source = widget.initialSource;
    _nameController = TextEditingController(text: source?.name ?? '');
    _urlController = TextEditingController(text: source?.url ?? 'https://');
    _usernameController = TextEditingController(text: source?.username ?? '');
    _passwordController = TextEditingController(text: source?.password ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final url = _urlController.text.trim();
    final username = _usernameController.text.trim();
    if (url.isEmpty || username.isEmpty) {
      _showInlineError(context, S.of(context).mediaSourceFillRequired);
      return;
    }
    setState(() {
      _testing = true;
      _testMessage = null;
    });
    try {
      final error = await widget.onTestConnection(
        url: url,
        username: username,
        password: _passwordController.text,
      );
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testSucceeded = error == null;
        _testMessage = error == null
            ? S.of(context).mediaSourceTestConnectionSuccess
            : S.of(context).mediaSourceTestConnectionFailed(error);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testSucceeded = false;
        _testMessage = S.of(context).mediaSourceTestConnectionFailed(
              error.toString().replaceFirst('Exception: ', ''),
            );
      });
    }
  }

  void _save() {
    final name = _nameController.text.trim();
    final url = _urlController.text.trim();
    final username = _usernameController.text.trim();
    if (name.isEmpty || url.isEmpty || username.isEmpty) {
      _showInlineError(context, S.of(context).mediaSourceFillRequired);
      return;
    }
    Navigator.pop(
      context,
      EmbySourceFormData(
        name: name,
        url: url,
        username: username,
        password: _passwordController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = _protocolColor(SourceType.emby, theme.brightness);
    final successColor =
        isDark ? const Color(0xFF34D399) : DesignSystem.success;
    final l = S.of(context);

    return AlertDialog(
      backgroundColor: _dialogSurface(context),
      surfaceTintColor: Colors.transparent,
      shape: _dialogShape(context),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(BovaIcons.cloudOutline, size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isEdit ? l.embyEditServer : l.embyAddServer,
              style: theme.textTheme.titleLarge?.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogField(
                _nameController,
                l.embyServerName,
                l.embyServerNameHint,
              ),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(
                _urlController,
                l.embyServerAddress,
                'https://your-server:8096',
              ),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(_usernameController, l.embyUsername, ''),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(
                _passwordController,
                l.embyPassword,
                '',
                obscure: true,
              ),
              const SizedBox(height: DesignSystem.space3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(
                      CupertinoIcons.info_circle,
                      size: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l.mediaSourceSaveWithoutTesting,
                      style: TextStyle(
                        fontSize: DesignSystem.textXs,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              if (_testMessage != null) ...[
                const SizedBox(height: DesignSystem.space3),
                _StatusFeedbackChip(
                  message: _testMessage!,
                  succeeded: _testSucceeded == true,
                  successColor: successColor,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _testing ? null : _testConnection,
          icon: _testing
              ? CupertinoActivityIndicator(radius: 7, color: scheme.primary)
              : const Icon(CupertinoIcons.wifi, size: 16),
          label: Text(
            _testing
                ? l.mediaSourceTestingConnection
                : l.mediaSourceTestConnection,
          ),
        ),
        TextButton(
          onPressed: _testing ? null : () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _testing ? null : _save,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          ),
          child: Text(_isEdit ? l.save : l.add),
        ),
      ],
    );
  }
}

Future<NetworkSourceFormData?> showNetworkSourceDialog(
  BuildContext context, {
  required SourceType type,
  MediaSource? initialSource,
}) {
  return showDialog<NetworkSourceFormData>(
    context: context,
    builder: (_) => _NetworkSourceDialog(
      type: type,
      initialSource: initialSource,
    ),
  );
}

class _NetworkSourceDialog extends StatefulWidget {
  const _NetworkSourceDialog({
    required this.type,
    required this.initialSource,
  });

  final SourceType type;
  final MediaSource? initialSource;

  @override
  State<_NetworkSourceDialog> createState() => _NetworkSourceDialogState();
}

class _NetworkSourceDialogState extends State<_NetworkSourceDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _shareNameCtrl;
  late final TextEditingController _workgroupCtrl;
  late bool _savePassword;

  bool get _isEdit => widget.initialSource != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSource;
    final parsedUri = initial != null ? Uri.tryParse(initial.url) : null;
    _nameCtrl = TextEditingController(text: initial?.name ?? '');
    _hostCtrl = TextEditingController(text: parsedUri?.host ?? '');
    _portCtrl = TextEditingController(
      text: parsedUri?.port.toString() ??
          (widget.type == SourceType.ftp ? '21' : '445'),
    );
    _userCtrl = TextEditingController(text: initial?.username ?? '');
    _passCtrl = TextEditingController(text: initial?.password ?? '');
    _shareNameCtrl = TextEditingController(
      text: widget.type == SourceType.smb ? (initial?.shareName ?? '') : '',
    );
    _workgroupCtrl = TextEditingController(
      text: widget.type == SourceType.smb
          ? (initial?.workgroup ?? 'WORKGROUP')
          : 'WORKGROUP',
    );
    _savePassword = initial?.password.isNotEmpty ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _shareNameCtrl.dispose();
    _workgroupCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim());
    if (name.isEmpty || host.isEmpty || port == null) {
      _showInlineError(context, S.of(context).mediaSourceFillRequired);
      return;
    }
    if (widget.type == SourceType.smb && _shareNameCtrl.text.trim().isEmpty) {
      _showInlineError(context, S.of(context).mediaSourceEnterShareName);
      return;
    }
    Navigator.pop(
      context,
      NetworkSourceFormData(
        name: name,
        host: host,
        port: port,
        username: _userCtrl.text.trim(),
        password: _savePassword ? _passCtrl.text : '',
        shareName: _shareNameCtrl.text.trim(),
        workgroup: _workgroupCtrl.text.trim(),
        savePassword: _savePassword,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = _protocolColor(widget.type, theme.brightness);
    final l = S.of(context);

    return AlertDialog(
      backgroundColor: _dialogSurface(context),
      surfaceTintColor: Colors.transparent,
      shape: _dialogShape(context),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(_protocolIcon(widget.type), size: 18, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isEdit ? l.mediaSourceEdit : l.mediaSourceAdd,
              style: theme.textTheme.titleLarge?.copyWith(
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          _DialogProtocolChip(
            label: _protocolShortLabel(widget.type),
            color: accent,
            isDark: isDark,
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogField(_nameCtrl, l.embyServerName, l.mediaSourceNameHint),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(_hostCtrl, l.mediaSourceHostAddress, '192.168.1.100'),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(
                _portCtrl,
                l.mediaSourcePort,
                widget.type == SourceType.ftp ? '21' : '445',
                isNumber: true,
              ),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(_userCtrl, l.embyUsername, ''),
              const SizedBox(height: DesignSystem.space4),
              _dialogField(_passCtrl, l.embyPassword, '', obscure: true),
              if (widget.type == SourceType.smb) ...[
                const SizedBox(height: DesignSystem.space4),
                _dialogField(
                  _shareNameCtrl,
                  l.mediaSourceShareName,
                  l.mediaSourceShareNameHint,
                ),
                const SizedBox(height: DesignSystem.space4),
                _dialogField(
                  _workgroupCtrl,
                  l.mediaSourceWorkgroup,
                  'WORKGROUP',
                ),
              ],
              const SizedBox(height: DesignSystem.space3),
              Material(
                color: scheme.onSurface.withValues(
                  alpha: isDark ? 0.05 : 0.035,
                ),
                borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                clipBehavior: Clip.antiAlias,
                child: CheckboxListTile(
                  value: _savePassword,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: DesignSystem.space2,
                  ),
                  activeColor: scheme.primary,
                  checkColor: scheme.onPrimary,
                  title: Text(
                    l.mediaSourceSavePassword,
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      fontWeight: DesignSystem.weightMedium,
                      color: scheme.onSurface,
                    ),
                  ),
                  onChanged: (value) {
                    setState(() => _savePassword = value ?? true);
                  },
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          ),
          child: Text(_isEdit ? l.save : l.add),
        ),
      ],
    );
  }
}

Future<bool> showDeleteSourceDialog(
  BuildContext context,
  MediaSource source,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final scheme = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final l = S.of(ctx);

      return AlertDialog(
        backgroundColor: _dialogSurface(ctx),
        surfaceTintColor: Colors.transparent,
        shape: _dialogShape(ctx),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: scheme.error.withValues(alpha: isDark ? 0.18 : 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(
                CupertinoIcons.trash,
                size: 17,
                color: scheme.error,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l.confirm,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          l.mediaSourceDeleteConfirm(source.name),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            child: Text(l.delete),
          ),
        ],
      );
    },
  );
  return result == true;
}

Widget _dialogField(
  TextEditingController controller,
  String label,
  String hint, {
  bool obscure = false,
  bool isNumber = false,
}) {
  if (obscure) {
    return _PasswordField(controller: controller, label: label, hint: hint);
  }
  return BovaTextField(
    controller: controller,
    label: label,
    hint: hint,
    keyboardType: isNumber ? TextInputType.number : TextInputType.text,
  );
}

void _showInlineError(BuildContext context, String message) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: TextStyle(color: scheme.onError),
      ),
      backgroundColor: scheme.error,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
    ),
  );
}

class _DialogProtocolChip extends StatelessWidget {
  final String label;
  final Color color;
  final bool isDark;

  const _DialogProtocolChip({
    required this.label,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.30 : 0.22),
          width: 0.5,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.2,
          fontWeight: DesignSystem.weightBold,
          letterSpacing: 0.45,
          color: color,
        ),
      ),
    );
  }
}

class _StatusFeedbackChip extends StatelessWidget {
  final String message;
  final bool succeeded;
  final Color successColor;

  const _StatusFeedbackChip({
    required this.message,
    required this.succeeded,
    required this.successColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final tint = succeeded ? successColor : scheme.error;

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: DesignSystem.space3,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: isDark ? 0.16 : 0.09),
          borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
          border: Border.all(
            color: tint.withValues(alpha: isDark ? 0.36 : 0.24),
            width: 0.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Icon(
                succeeded
                    ? CupertinoIcons.check_mark_circled_solid
                    : CupertinoIcons.exclamationmark_circle_fill,
                size: 16,
                color: tint,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: DesignSystem.textSm,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetTile extends StatefulWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isLast;

  const _SheetTile({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isLast = false,
  });

  @override
  State<_SheetTile> createState() => _SheetTileState();
}

class _SheetTileState extends State<_SheetTile> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(14);
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    return Padding(
      padding: EdgeInsets.only(bottom: widget.isLast ? 0 : 10),
      child: AnimatedScale(
        duration: duration,
        curve: Curves.easeOutCubic,
        scale: _pressed ? 0.985 : 1.0,
        child: Material(
          color: scheme.onSurface.withValues(
            alpha: highlighted
                ? (isDark ? 0.08 : 0.05)
                : (isDark ? 0.045 : 0.025),
          ),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHover: (v) => setState(() => _hovered = v),
            onFocusChange: (v) => setState(() => _focused = v),
            onHighlightChanged: (v) => setState(() => _pressed = v),
            borderRadius: radius,
            child: AnimatedContainer(
              duration: duration,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: _focused
                      ? scheme.primary
                      : highlighted
                          ? widget.accent.withValues(alpha: 0.4)
                          : scheme.outlineVariant
                              .withValues(alpha: isDark ? 0.5 : 0.65),
                  width: _focused ? 2 : (highlighted ? 1 : 0.5),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: widget.accent.withValues(
                        alpha: isDark ? 0.16 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                      border: Border.all(
                        color: widget.accent.withValues(
                          alpha: isDark ? 0.28 : 0.20,
                        ),
                        width: 0.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(widget.icon, color: widget.accent, size: 20),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: DesignSystem.weightSemibold,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space2),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: highlighted
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final Color color;
  final VoidCallback onTap;
  final bool isDestructive;
  final bool isLast;

  const _ActionTile({
    required this.icon,
    required this.title,
    required this.color,
    required this.onTap,
    this.isDestructive = false,
    this.isLast = false,
  });

  @override
  State<_ActionTile> createState() => _ActionTileState();
}

class _ActionTileState extends State<_ActionTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(14);
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);

    final bgColor = widget.isDestructive
        ? scheme.error.withValues(
            alpha: highlighted
                ? (isDark ? 0.18 : 0.12)
                : (isDark ? 0.10 : 0.06),
          )
        : scheme.onSurface.withValues(
            alpha: highlighted
                ? (isDark ? 0.08 : 0.05)
                : (isDark ? 0.045 : 0.025),
          );

    return Padding(
      padding: EdgeInsets.only(bottom: widget.isLast ? 0 : 10),
      child: Material(
        color: bgColor,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (v) => setState(() => _hovered = v),
          onFocusChange: (v) => setState(() => _focused = v),
          borderRadius: radius,
          child: AnimatedContainer(
            duration: duration,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: _focused
                    ? (widget.isDestructive ? scheme.error : scheme.primary)
                    : widget.isDestructive
                        ? scheme.error.withValues(alpha: isDark ? 0.28 : 0.18)
                        : scheme.outlineVariant
                            .withValues(alpha: isDark ? 0.5 : 0.65),
                width: _focused ? 2 : 0.5,
              ),
            ),
            child: Row(
              children: [
                Icon(widget.icon, color: widget.color, size: 19),
                const SizedBox(width: DesignSystem.space3),
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: DesignSystem.weightMedium,
                      color: widget.color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;

  const _PasswordField({
    required this.controller,
    required this.label,
    required this.hint,
  });

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _obscureText = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BovaTextField(
      controller: widget.controller,
      label: widget.label,
      hint: widget.hint,
      obscureText: _obscureText,
      suffixIcon: IconButton(
        icon: Icon(
          _obscureText ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
          color: scheme.onSurfaceVariant,
          size: 19,
        ),
        onPressed: () => setState(() => _obscureText = !_obscureText),
      ),
    );
  }
}
