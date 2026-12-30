import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../discover/services/tmdb_credentials.dart';
import '../../discover/services/tmdb_service.dart';

/// Settings block for TMDB credentials.
///
/// Each user can enter a personal read access token or API key; leaving both
/// blank keeps the developer defaults from `.env`. Saving takes effect
/// immediately without restarting the app.
class TmdbCredentialSettings extends StatefulWidget {
  /// Current Supabase user; credentials are isolated per user on this device.
  final String? userId;

  /// Called after a successful save or clear (the Discover page refreshes).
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
  final _tokenFocus = FocusNode();
  final _apiKeyFocus = FocusNode();
  bool _loaded = false;
  bool _saving = false;
  bool _testing = false;
  bool _obscure = true;
  bool _obscureApiKey = true;
  _CredentialFeedback? _feedback;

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
      _feedback = null;
      _hydrate();
    }
  }

  @override
  void dispose() {
    _tokenController.dispose();
    _apiKeyController.dispose();
    _tokenFocus.dispose();
    _apiKeyFocus.dispose();
    super.dispose();
  }

  Future<void> _testCredentials() async {
    final l = S.of(context);
    setState(() {
      _testing = true;
      _feedback = null;
    });
    try {
      // Test the entered values without saving first so a bad key never
      // replaces the stored credential.
      final result = await (widget.service ?? TmdbService()).testCredentials(
        readAccessToken: _tokenController.text,
        apiKey: _apiKeyController.text,
      );
      if (!mounted) return;
      setState(() {
        _feedback = _CredentialFeedback(
          result == null
              ? l.settingsTmdbTestSuccess
              : _describeTestResult(l, result),
          tone: result == null ? _FeedbackTone.success : _FeedbackTone.error,
        );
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
      _feedback = null;
    });
    try {
      await TmdbCredentials.save(
        readAccessToken: _tokenController.text,
        apiKey: _apiKeyController.text,
        userId: widget.userId,
      );
      if (!mounted) return;
      setState(() {
        _feedback = _CredentialFeedback(
          TmdbCredentials.isConfigured
              ? l.settingsTmdbSaved
              : l.settingsTmdbCleared,
          tone: _FeedbackTone.success,
        );
      });
      widget.onSaved?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() => _feedback = _CredentialFeedback(
            l.settingsTmdbSaveFailed(error.toString()),
            tone: _FeedbackTone.error,
          ));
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
      _feedback = null;
    });
    try {
      await TmdbCredentials.clear();
      if (!mounted) return;
      setState(() {
        _feedback = _CredentialFeedback(
          TmdbCredentials.isConfigured
              ? l.settingsTmdbClearedWithFallback
              : l.settingsTmdbCleared,
          tone: _FeedbackTone.success,
        );
      });
      widget.onSaved?.call();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _onApiKeySubmitted() {
    _apiKeyFocus.unfocus();
    // If a credential was entered, submit it right away from the keyboard;
    // an empty pair only clears the fields, so Save keeps its explicit role.
    final hasInput = _tokenController.text.trim().isNotEmpty ||
        _apiKeyController.text.trim().isNotEmpty;
    if (hasInput && !_saving && !_testing) {
      _save();
    }
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    required String hint,
    Widget? suffixIcon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InputDecoration(
      hintText: hint,
      hintMaxLines: 2,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: DesignSystem.space3,
      ),
      filled: true,
      fillColor: scheme.onSurface.withValues(alpha: 0.055),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        borderSide: BorderSide(
          color: scheme.onSurface.withValues(alpha: 0.10),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    );
  }

  Widget _visibilityButton({
    required bool obscured,
    required VoidCallback onPressed,
    String? tooltip,
  }) {
    final l = S.of(context);
    return IconButton(
      tooltip: tooltip ??
          (obscured ? l.settingsTmdbShowToken : l.settingsTmdbHideToken),
      onPressed: onPressed,
      icon: Icon(
        obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        size: 20,
      ),
      constraints: const BoxConstraints(
        minWidth: DesignSystem.touchTargetMin,
        minHeight: DesignSystem.touchTargetMin,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final l = S.of(context);

    if (!_loaded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: DesignSystem.space4),
        child: Center(
          child: CupertinoActivityIndicator(
            radius: 10,
            color: muted,
          ),
        ),
      );
    }

    final busy = _saving || _testing;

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

        // Read Access Token (TMDB v4)
        _FieldLabel(text: l.settingsTmdbReadToken),
        const SizedBox(height: DesignSystem.space1),
        TextField(
          controller: _tokenController,
          focusNode: _tokenFocus,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _apiKeyFocus.requestFocus(),
          style: const TextStyle(
            fontSize: DesignSystem.textBase,
            height: 1.4,
          ),
          decoration: _fieldDecoration(
            context,
            hint: l.settingsTmdbReadTokenHint,
            suffixIcon: _visibilityButton(
              obscured: _obscure,
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: DesignSystem.space2),

        // API Key (TMDB v3)
        _FieldLabel(text: l.settingsTmdbApiKey),
        const SizedBox(height: DesignSystem.space1),
        TextField(
          controller: _apiKeyController,
          focusNode: _apiKeyFocus,
          obscureText: _obscureApiKey,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _onApiKeySubmitted(),
          style: const TextStyle(
            fontSize: DesignSystem.textBase,
            height: 1.4,
          ),
          decoration: _fieldDecoration(
            context,
            hint: l.settingsTmdbApiKeyHint,
            suffixIcon: _visibilityButton(
              obscured: _obscureApiKey,
              tooltip:
                  '${_obscureApiKey ? l.settingsTmdbShowToken : l.settingsTmdbHideToken} · ${l.settingsTmdbApiKey}',
              onPressed: () =>
                  setState(() => _obscureApiKey = !_obscureApiKey),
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

        if (_feedback != null) ...[
          const SizedBox(height: DesignSystem.space3),
          _FeedbackBanner(feedback: _feedback!),
        ],

        const SizedBox(height: DesignSystem.space4),
        Wrap(
          spacing: DesignSystem.space2,
          runSpacing: DesignSystem.space2,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _testCredentials,
              icon: _testing
                  ? CupertinoActivityIndicator(
                      radius: 8,
                      color: muted,
                    )
                  : const Icon(Icons.wifi_tethering_outlined, size: 17),
              label: Text(
                _testing ? l.settingsTmdbTesting : l.settingsTmdbTestButton,
              ),
            ),
            FilledButton(
              onPressed: busy ? null : _save,
              child: Text(
                _saving ? l.settingsTmdbSaving : l.settingsTmdbSaveButton,
              ),
            ),
            IconButton(
              tooltip: l.settingsTmdbClearButton,
              onPressed: busy ? null : _clear,
              icon: const Icon(Icons.delete_outline),
              constraints: const BoxConstraints(
                minWidth: DesignSystem.touchTargetMin,
                minHeight: DesignSystem.touchTargetMin,
              ),
            ),
          ],
        ),
        const SizedBox(height: DesignSystem.space3),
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

enum _FeedbackTone { success, error }

class _CredentialFeedback {
  const _CredentialFeedback(this.message, {required this.tone});

  final String message;
  final _FeedbackTone tone;
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: DesignSystem.textSm,
          fontWeight: DesignSystem.weightSemibold,
          color: Theme.of(context).colorScheme.onSurface,
          height: 1.3,
        ),
      ),
    );
  }
}

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({required this.feedback});

  final _CredentialFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isError = feedback.tone == _FeedbackTone.error;
    final color = isError ? scheme.error : DesignSystem.success;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: DesignSystem.space2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: DesignSystem.space2),
          Expanded(
            child: Text(
              feedback.message,
              style: TextStyle(
                fontSize: DesignSystem.textSm,
                color: scheme.onSurface,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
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
      dot = DesignSystem.success;
      text = S.of(context).settingsTmdbPersonalCredential(maskedToken);
    } else {
      dot = scheme.primary;
      text = S.of(context).settingsTmdbDefaultCredential;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
