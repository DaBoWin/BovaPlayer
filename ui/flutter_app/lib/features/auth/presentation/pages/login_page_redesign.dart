import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/design_system.dart';
import '../../../../core/widgets/bova_button.dart';
import '../../../../core/widgets/bova_text_field.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../widgets/auth_workspace_shell.dart';

class LoginPageRedesign extends StatefulWidget {
  const LoginPageRedesign({super.key});

  @override
  State<LoginPageRedesign> createState() => _LoginPageRedesignState();
}

class _LoginPageRedesignState extends State<LoginPageRedesign> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_clearAuthErrorIfNeeded);
    _passwordController.addListener(_clearAuthErrorIfNeeded);
  }

  @override
  void dispose() {
    _emailController.removeListener(_clearAuthErrorIfNeeded);
    _passwordController.removeListener(_clearAuthErrorIfNeeded);
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _clearAuthErrorIfNeeded() {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.errorMessage != null) {
      authProvider.clearError();
    }
  }

  bool _validateInputs() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      _showSnackBar(S.of(context).authInvalidEmail, isError: true);
      return false;
    }
    if (password.isEmpty) {
      _showSnackBar(S.of(context).authEnterPassword, isError: true);
      return false;
    }
    return true;
  }

  Future<void> _handleLogin() async {
    if (_isLoading || !_validateInputs()) return;
    setState(() => _isLoading = true);

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.login(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      _showSnackBar(S.of(context).authLoginSuccess, isError: false);
    } else if (authProvider.errorMessage == null) {
      _showSnackBar(S.of(context).authLoginFailed, isError: true);
    }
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
    final authProvider = context.watch<AuthProvider>();
    final scheme = Theme.of(context).colorScheme;

    final l10n = S.of(context);
    return AuthWorkspaceScaffold(
      showBackButton: false,
      title: l10n.authLoginTitle,
      subtitle: l10n.authLoginSubtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (authProvider.errorMessage != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: DesignSystem.space4,
                vertical: DesignSystem.space3,
              ),
              decoration: BoxDecoration(
                color: scheme.error.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                border: Border.all(
                  color: scheme.error.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: scheme.error,
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Text(
                      authProvider.errorMessage!.replaceFirst(
                        'Exception: ',
                        '',
                      ),
                      style: TextStyle(
                        fontSize: DesignSystem.textSm,
                        color: scheme.onSurface,
                        fontWeight: DesignSystem.weightMedium,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DesignSystem.space4),
          ],
          BovaTextField(
            controller: _emailController,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            label: S.of(context).authEmailLabel,
            hint: 'your@email.com',
            prefixIcon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
            enabled: !_isLoading,
          ),
          const SizedBox(height: DesignSystem.space4),
          BovaTextField(
            controller: _passwordController,
            autocorrect: false,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _handleLogin(),
            label: S.of(context).authPasswordLabel,
            hint: S.of(context).authPasswordHint,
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
          const SizedBox(height: DesignSystem.space2),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _isLoading
                  ? null
                  : () => Navigator.pushNamed(context, '/forgot-password'),
              child: Text(
                S.of(context).authForgotPassword,
                style: const TextStyle(
                  fontSize: DesignSystem.textSm,
                  fontWeight: DesignSystem.weightSemibold,
                ),
              ),
            ),
          ),
          const SizedBox(height: DesignSystem.space2),
          BovaButton(
            text: S.of(context).authLoginButton,
            onPressed: _isLoading ? null : _handleLogin,
            isLoading: _isLoading,
            isFullWidth: true,
            size: BovaButtonSize.large,
          ),
          const SizedBox(height: DesignSystem.space3),
          AuthWorkspaceFooterLink(
            label: S.of(context).authNoAccount,
            action: S.of(context).authRegisterNow,
            enabled: !_isLoading,
            onTap: () => Navigator.pushNamed(context, '/register'),
          ),
        ],
      ),
    );
  }
}
