import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../core/widgets/bova_button.dart';
import '../../../../../core/widgets/bova_text_field.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../pages/pricing_page.dart';
import '../../providers/auth_provider.dart';
import 'account_theme.dart';

/// Cloud sync card — shows sync status and enable button.
class AccountSyncCard extends StatelessWidget {
  const AccountSyncCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);

    return Consumer<AuthProvider>(
      builder: (context, authProvider, _) {
        final user = authProvider.user;
        if (user == null) return const SizedBox.shrink();

        final isSyncEnabled = authProvider.isSyncEnabled;
        final isPro = user.isPro;

        final subtitle = isSyncEnabled
            ? l.accountSyncEnabledDesc
            : (isPro
                ? l.accountSyncDisabledProDesc
                : l.accountSyncDisabledFreeDesc);

        final proBadgeColor =
            c.isDark ? DesignSystem.accent400 : DesignSystem.accent700;
        final successColor =
            c.isDark ? const Color(0xFF34D399) : DesignSystem.success;

        return AccountSurfacePanel(
          boxShadow: c.isDark ? const [] : DesignSystem.shadowSm,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AccountSectionHeader(
                icon: isSyncEnabled
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_outlined,
                title: l.accountSyncTitle,
                subtitle: subtitle,
                iconColor: isSyncEnabled ? successColor : c.accent,
                iconBackground: isSyncEnabled
                    ? successColor.withValues(
                        alpha: c.isDark ? 0.16 : 0.12,
                      )
                    : c.accentSoft,
                trailing: isSyncEnabled
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: DesignSystem.space2 + 2,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: successColor.withValues(
                            alpha: c.isDark ? 0.16 : 0.12,
                          ),
                          borderRadius:
                              BorderRadius.circular(DesignSystem.radiusFull),
                        ),
                        child: Text(
                          l.accountSyncEnabled,
                          style: TextStyle(
                            fontSize: DesignSystem.textXs,
                            fontWeight: DesignSystem.weightSemibold,
                            color: successColor,
                          ),
                        ),
                      )
                    : (!isPro
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: DesignSystem.space2 + 2,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: DesignSystem.accent500.withValues(
                                alpha: c.isDark ? 0.18 : 0.14,
                              ),
                              borderRadius: BorderRadius.circular(
                                DesignSystem.radiusFull,
                              ),
                            ),
                            child: Text(
                              'Pro',
                              style: TextStyle(
                                fontSize: DesignSystem.textXs,
                                fontWeight: DesignSystem.weightSemibold,
                                color: proBadgeColor,
                              ),
                            ),
                          )
                        : null),
              ),
              if (!isSyncEnabled) ...[
                const SizedBox(height: DesignSystem.space4),
                BovaButton(
                  text: isPro ? l.accountEnableSync : l.accountViewUpgrade,
                  icon: isPro
                      ? Icons.lock_open_outlined
                      : Icons.workspace_premium,
                  onPressed: isPro
                      ? () => _showEnableSyncDialog(context, authProvider)
                      : () => _openPricingPage(context),
                  isFullWidth: true,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _openPricingPage(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PricingPage()),
    );
  }

  Future<void> _showEnableSyncDialog(
      BuildContext context, AuthProvider authProvider) async {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final passwordController = TextEditingController();
    bool isSubmitting = false;

    Future<void> submit(
      BuildContext dialogContext,
      StateSetter setDialogState,
    ) async {
      final password = passwordController.text.trim();
      if (password.isEmpty) {
        final scheme = Theme.of(dialogContext).colorScheme;
        ScaffoldMessenger.of(dialogContext).showSnackBar(
          SnackBar(
            content: Text(
              l.accountPasswordRequired,
              style: TextStyle(color: scheme.onError),
            ),
            backgroundColor: scheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      setDialogState(() => isSubmitting = true);
      final success = await authProvider.enableSyncWithPassword(password);
      if (!dialogContext.mounted) return;
      Navigator.pop(dialogContext, success);
    }

    final enabled = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final scheme = Theme.of(context).colorScheme;
            return AlertDialog(
              backgroundColor: c.panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                side: BorderSide(color: c.panelBorder),
              ),
              title: Text(
                l.accountEnableSyncTitle,
                style: TextStyle(
                  color: c.textPrimary,
                  fontWeight: DesignSystem.weightSemibold,
                ),
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.accountEnableSyncMessage,
                        style: TextStyle(
                          fontSize: DesignSystem.textSm,
                          color: c.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      BovaTextField(
                        controller: passwordController,
                        label: l.accountPasswordLabel,
                        hint: l.accountPasswordHint,
                        prefixIcon: Icons.lock_outline,
                        obscureText: true,
                        enabled: !isSubmitting,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) {
                          if (!isSubmitting) {
                            submit(dialogContext, setDialogState);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: Text(
                    l.cancel,
                    style: TextStyle(color: c.textSecondary),
                  ),
                ),
                FilledButton(
                  onPressed: isSubmitting
                      ? null
                      : () => submit(dialogContext, setDialogState),
                  child: isSubmitting
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.onPrimary,
                          ),
                        )
                      : Text(l.accountEnableSyncButton),
                ),
              ],
            );
          },
        );
      },
    );

    passwordController.dispose();
    if (!context.mounted) return;

    final scheme = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    if (enabled == true) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l.accountSyncEnabledSuccess,
            style: TextStyle(color: scheme.onInverseSurface),
          ),
          backgroundColor: scheme.inverseSurface,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else if (enabled == false) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l.accountSyncEnableFailed,
            style: TextStyle(color: scheme.onError),
          ),
          backgroundColor: scheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}
