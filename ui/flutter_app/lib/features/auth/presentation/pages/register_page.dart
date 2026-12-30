import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/design_system.dart';
import '../../../../core/widgets/bova_button.dart';
import '../../../../core/widgets/bova_text_field.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_workspace_shell.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  bool _validateInputs() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (email.isEmpty || !email.contains('@')) {
      _showSnackBar(S.of(context).authInvalidEmail, isError: true);
      return false;
    }
    if (password.length < 8) {
      _showSnackBar(S.of(context).authPasswordMinLength, isError: true);
      return false;
    }
    if (password != confirmPassword) {
      _showSnackBar(S.of(context).authPasswordMismatch, isError: true);
      return false;
    }
    return true;
  }

  Future<void> _handleRegister() async {
    if (_isLoading || !_validateInputs()) return;
    setState(() => _isLoading = true);

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.register(
      email: _emailController.text.trim(),
      password: _passwordController.text,
      username: _usernameController.text.trim().isEmpty
          ? null
          : _usernameController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      _showSnackBar(S.of(context).authRegisterSuccess, isError: false);
      Navigator.pop(context);
      return;
    }

    final l10n = S.of(context);
    var errorMessage = authProvider.errorMessage ?? l10n.authRegisterFailed;
    if (errorMessage.contains('45 seconds')) {
      errorMessage = l10n.authRegisterTooFrequent;
    } else if (errorMessage.contains('row-level security')) {
      errorMessage = l10n.authRegisterDbError;
    } else if (errorMessage.contains('already registered')) {
      errorMessage = l10n.authRegisterEmailTaken;
    }
    _showSnackBar(errorMessage, isError: true);
  }

  void _showSnackBar(String message, {required bool isError}) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? scheme.onError : Colors.white,
          ),
        ),
        backgroundColor: isError ? scheme.error : DesignSystem.success,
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
      title: l10n.authRegisterHeading,
      subtitle: l10n.authRegisterDesc,
      icon: Icons.person_add_alt_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BovaTextField(
            controller: _usernameController,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.nickname],
            label: l10n.authUsernameLabel,
            hint: l10n.authUsernameHint,
            prefixIcon: Icons.person_outline,
            enabled: !_isLoading,
          ),
          const SizedBox(height: DesignSystem.space4),
          BovaTextField(
            controller: _emailController,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            label: l10n.authEmailLabel,
            hint: 'your@email.com',
            prefixIcon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            enabled: !_isLoading,
          ),
          const SizedBox(height: DesignSystem.space4),
          BovaTextField(
            controller: _passwordController,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.newPassword],
            autocorrect: false,
            label: l10n.authPasswordLabel,
            hint: l10n.authPasswordHintRegister,
            prefixIcon: Icons.lock_outlined,
            obscureText: _obscurePassword,
            enabled: !_isLoading,
            suffixIcon: IconButton(
              tooltip: _obscurePassword
                  ? l10n.authShowPassword
                  : l10n.authHidePassword,
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
              ),
              onPressed: () {
                setState(() => _obscurePassword = !_obscurePassword);
              },
            ),
          ),
          const SizedBox(height: DesignSystem.space4),
          BovaTextField(
            controller: _confirmPasswordController,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _handleRegister(),
            autofillHints: const [AutofillHints.newPassword],
            autocorrect: false,
            label: l10n.authConfirmPasswordLabel,
            hint: l10n.authConfirmPasswordHint,
            prefixIcon: Icons.lock_outline_rounded,
            obscureText: _obscureConfirmPassword,
            enabled: !_isLoading,
            suffixIcon: IconButton(
              tooltip: _obscureConfirmPassword
                  ? l10n.authShowPassword
                  : l10n.authHidePassword,
              icon: Icon(
                _obscureConfirmPassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
              ),
              onPressed: () {
                setState(
                    () => _obscureConfirmPassword = !_obscureConfirmPassword);
              },
            ),
          ),
          const SizedBox(height: DesignSystem.space5),
          BovaButton(
            text: l10n.authRegisterButton,
            onPressed: _isLoading ? null : _handleRegister,
            isLoading: _isLoading,
            isFullWidth: true,
            size: BovaButtonSize.large,
          ),
          const SizedBox(height: DesignSystem.space5),
          AuthWorkspaceFooterLink(
            label: l10n.authHasAccount,
            action: l10n.authLoginNow,
            enabled: !_isLoading,
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
