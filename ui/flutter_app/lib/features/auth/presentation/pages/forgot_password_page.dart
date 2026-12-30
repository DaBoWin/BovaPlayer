import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/design_system.dart';
import '../../../../core/widgets/bova_button.dart';
import '../../../../core/widgets/bova_text_field.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_workspace_shell.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _emailController = TextEditingController();
  bool _emailSent = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _handleSendResetEmail() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showSnackBar(S.of(context).authInvalidEmail);
      return;
    }

    setState(() => _isLoading = true);
    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.sendPasswordResetEmail(email);

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      setState(() => _emailSent = true);
    } else {
      _showSnackBar(
          authProvider.errorMessage ?? S.of(context).authForgotSendFailed);
    }
  }

  void _showSnackBar(String message) {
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
          borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
        ),
        margin: const EdgeInsets.all(DesignSystem.space4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    return AuthWorkspaceScaffold(
      title: _emailSent ? l10n.authForgotEmailSentTitle : l10n.authForgotTitle,
      subtitle: _emailSent
          ? l10n.authForgotEmailSentDesc(_emailController.text)
          : l10n.authForgotFormDesc,
      icon: _emailSent
          ? Icons.mark_email_read_outlined
          : Icons.lock_reset_rounded,
      child: _emailSent ? _buildSuccessState() : _buildFormState(),
    );
  }

  Widget _buildFormState() {
    final l10n = S.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BovaTextField(
          controller: _emailController,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _handleSendResetEmail(),
          autocorrect: false,
          label: l10n.authEmailLabel,
          hint: 'your@email.com',
          prefixIcon: Icons.email_outlined,
          keyboardType: TextInputType.emailAddress,
          enabled: !_isLoading,
        ),
        const SizedBox(height: DesignSystem.space5),
        BovaButton(
          text: l10n.authForgotSendLink,
          onPressed: _isLoading ? null : _handleSendResetEmail,
          isLoading: _isLoading,
          isFullWidth: true,
          size: BovaButtonSize.large,
        ),
        const SizedBox(height: DesignSystem.space5),
        AuthWorkspaceFooterLink(
          label: l10n.authForgotRemembered,
          action: l10n.authForgotBackToLogin,
          enabled: !_isLoading,
          onTap: () => Navigator.pop(context),
        ),
      ],
    );
  }

  Widget _buildSuccessState() {
    final l10n = S.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BovaButton(
          text: l10n.authForgotReturnLogin,
          onPressed: () => Navigator.pop(context),
          isFullWidth: true,
          size: BovaButtonSize.large,
        ),
        const SizedBox(height: DesignSystem.space3),
        BovaButton(
          text: l10n.authForgotResend,
          onPressed: () => setState(() => _emailSent = false),
          style: BovaButtonStyle.secondary,
          isFullWidth: true,
        ),
      ],
    );
  }
}
