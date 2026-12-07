import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../discover/services/tmdb_credentials.dart';
import '../../discover/services/tmdb_service.dart';

/// 设置页里的「TMDB 凭证」区块。
///
/// 每个用户可以填自己的 read access token 或 api key；留空则使用开发者
/// 在 `.env` 里放的默认值。保存后立即生效，不需要重启。
class TmdbCredentialSettings extends StatefulWidget {
  /// 当前 Supabase 用户；凭证按这个 ID 隔离在本机。
  final String? userId;

  /// 保存成功后的回调（发现页据此刷新）。
  final VoidCallback? onSaved;
  final TmdbService? service;

  const TmdbCredentialSettings({
    super.key,
    required this.userId,
    this.onSaved,
    this.service,
  });

  @override
  State<TmdbCredentialSettings> createState() => _TmdbCredentialSettingsState();
}

class _TmdbCredentialSettingsState extends State<TmdbCredentialSettings> {
  final _tokenController = TextEditingController();
  final _apiKeyController = TextEditingController();
  bool _loaded = false;
  bool _saving = false;
  bool _testing = false;
  bool _obscure = true;
  String? _status;

  @override
  void initState() {
    super.initState();
    _hydrate();
  }

  Future<void> _hydrate() async {
    await TmdbCredentials.load(userId: widget.userId);
    if (!mounted) return;
    setState(() {
      _tokenController.text = TmdbCredentials.userReadAccessToken ?? '';
      _apiKeyController.text = TmdbCredentials.userApiKey ?? '';
      _loaded = true;
    });
  }

  @override
  void didUpdateWidget(covariant TmdbCredentialSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _loaded = false;
      _status = null;
      _hydrate();
    }
  }

  @override
  void dispose() {
    _tokenController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _testCredentials() async {
    final l = S.of(context);
    setState(() {
      _testing = true;
      _status = null;
    });
    try {
      // 直接测试输入值，不先保存，避免错误 key 污染用户配置。
      final result = await (widget.service ?? TmdbService()).testCredentials(
        readAccessToken: _tokenController.text,
        apiKey: _apiKeyController.text,
      );
      if (!mounted) return;
      setState(() {
        _status = result == null
            ? l.settingsTmdbTestSuccess
            : _describeTestResult(l, result);
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  String _describeTestResult(S l, String error) {
    switch (error) {
      case 'missing_credentials':
        return l.settingsTmdbTestMissing;
      case 'invalid_credentials':
        return l.settingsTmdbTestInvalid;
      case 'service_unavailable':
        return l.settingsTmdbTestUnavailable;
      case 'network_error':
      case 'timeout':
        return l.settingsTmdbTestNetworkError;
      default:
        if (error.startsWith('http_')) {
          return l.settingsTmdbTestHttpError(error.substring(5));
        }
        return l.settingsTmdbTestUnknown(error);
    }
  }

  Future<void> _save() async {
    final l = S.of(context);
    setState(() {
      _saving = true;
      _status = null;
    });
    try {
      await TmdbCredentials.save(
        readAccessToken: _tokenController.text,
        apiKey: _apiKeyController.text,
        userId: widget.userId,
      );
      if (!mounted) return;
      setState(() {
        _status = TmdbCredentials.isConfigured
            ? l.settingsTmdbSaved
            : l.settingsTmdbCleared;
      });
      widget.onSaved?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = l.settingsTmdbSaveFailed(error.toString()));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clear() async {
    final l = S.of(context);
    _tokenController.clear();
    _apiKeyController.clear();
    setState(() {
      _saving = true;
      _status = null;
    });
    try {
      await TmdbCredentials.clear();
      if (!mounted) return;
      setState(() {
        _status = TmdbCredentials.isConfigured
            ? l.settingsTmdbClearedWithFallback
            : l.settingsTmdbCleared;
      });
      widget.onSaved?.call();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = scheme.onSurface.withValues(alpha: 0.55);
    final l = S.of(context);

    if (!_loaded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: DesignSystem.space4),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.settingsTmdbIntro,
          style: TextStyle(
            fontSize: DesignSystem.textSm,
            color: muted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: DesignSystem.space4),

        // Read Access Token（TMDB v4）
        TextField(
          controller: _tokenController,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontSize: DesignSystem.textSm, height: 1.4),
          decoration: InputDecoration(
            labelText: l.settingsTmdbReadToken,
            hintText: l.settingsTmdbReadTokenHint,
            isDense: true,
            filled: true,
            fillColor: isDark ? scheme.surfaceContainerHighest : Colors.white,
            suffixIcon: IconButton(
              tooltip: _obscure ? '显示' : '隐藏',
              icon: Icon(
                _obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: DesignSystem.space3),

        // API Key（TMDB v3）
        TextField(
          controller: _apiKeyController,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontSize: DesignSystem.textSm, height: 1.4),
          decoration: InputDecoration(
            labelText: l.settingsTmdbApiKey,
            hintText: l.settingsTmdbApiKeyHint,
            isDense: true,
            filled: true,
            fillColor: isDark ? scheme.surfaceContainerHighest : Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
            ),
          ),
        ),

        const SizedBox(height: DesignSystem.space3),
        _StatusLine(
          configured: TmdbCredentials.isConfigured,
          userProvided: TmdbCredentials.isUserProvided,
          maskedToken:
              TmdbCredentials.describe(TmdbCredentials.readAccessToken),
        ),

        if (_status != null) ...[
          const SizedBox(height: DesignSystem.space2),
          Text(
            _status!,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              color: scheme.primary,
            ),
          ),
        ],

        const SizedBox(height: DesignSystem.space3),
        Wrap(
          spacing: DesignSystem.space2,
          runSpacing: DesignSystem.space2,
          alignment: WrapAlignment.end,
          children: [
            OutlinedButton.icon(
              onPressed: (_saving || _testing) ? null : _testCredentials,
              icon: _testing
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering_outlined, size: 17),
              label: Text(
                _testing ? l.settingsTmdbTesting : l.settingsTmdbTestButton,
              ),
            ),
            FilledButton(
              onPressed: (_saving || _testing) ? null : _save,
              child: Text(
                _saving ? l.settingsTmdbSaving : l.settingsTmdbSaveButton,
              ),
            ),
            IconButton(
              tooltip: l.settingsTmdbClearButton,
              onPressed: (_saving || _testing) ? null : _clear,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        const SizedBox(height: DesignSystem.space2),
        Text(
          l.settingsTmdbSecurity,
          style: TextStyle(
            fontSize: DesignSystem.textXs,
            color: muted,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.configured,
    required this.userProvided,
    required this.maskedToken,
  });

  final bool configured;
  final bool userProvided;
  final String maskedToken;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color dot;
    final String text;
    if (!configured) {
      dot = scheme.error;
      text = S.of(context).settingsTmdbNoCredentials;
    } else if (userProvided) {
      dot = const Color(0xFF22A06B);
      text = S.of(context).settingsTmdbPersonalCredential(maskedToken);
    } else {
      dot = scheme.primary;
      text = S.of(context).settingsTmdbDefaultCredential;
    }
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              color: scheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
        ),
      ],
    );
  }
}
