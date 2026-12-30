import 'package:flutter/material.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../providers/auth_provider.dart';
import 'account_theme.dart';

/// Logout card with confirmation dialog.
class AccountLogoutCard extends StatefulWidget {
  final AuthProvider authProvider;
  const AccountLogoutCard({super.key, required this.authProvider});

  @override
  State<AccountLogoutCard> createState() => _AccountLogoutCardState();
}

class _AccountLogoutCardState extends State<AccountLogoutCard> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dangerColor = scheme.error;
    final duration = DesignSystem.motion(context);

    return AccountSurfacePanel(
      backgroundColor: c.dangerBackground,
      borderColor: c.dangerBorder,
      boxShadow: c.isDark ? const [] : DesignSystem.shadowSm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AccountSectionHeader(
            icon: Icons.logout_rounded,
            title: l.accountLogout,
            subtitle: l.accountLogoutDesc,
            iconColor: dangerColor,
            iconBackground: dangerColor.withValues(
              alpha: c.isDark ? 0.16 : 0.12,
            ),
          ),
          const SizedBox(height: DesignSystem.space4),
          ValueListenableBuilder<Set<WidgetState>>(
            valueListenable: _states,
            builder: (context, states, child) => AnimatedScale(
              duration: duration,
              curve: DesignSystem.easeOutQuart,
              scale: states.contains(WidgetState.pressed) ? 0.98 : 1.0,
              child: child,
            ),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                statesController: _states,
                onPressed: () => _showLogoutDialog(context),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: Text(l.accountLogoutButton),
                style: OutlinedButton.styleFrom(
                  foregroundColor: dangerColor,
                  backgroundColor: Colors.transparent,
                  side: BorderSide(
                    color: dangerColor.withValues(alpha: c.isDark ? 0.65 : 0.8),
                    width: 1.25,
                  ),
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignSystem.space5,
                    vertical: DesignSystem.space3,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: DesignSystem.buttonText(DesignSystem.weightSemibold)
                      .copyWith(fontSize: 15),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showLogoutDialog(BuildContext context) async {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: c.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
            side: BorderSide(color: c.panelBorder),
          ),
          title: Text(
            l.accountLogoutConfirmTitle,
            style: TextStyle(
              color: c.textPrimary,
              fontWeight: DesignSystem.weightSemibold,
            ),
          ),
          content: Text(
            l.accountLogoutConfirmMessage,
            style: TextStyle(
              color: c.textSecondary,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                l.cancel,
                style: TextStyle(color: c.textSecondary),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              child: Text(l.accountLogoutButton),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    await widget.authProvider.logout();
  }
}
