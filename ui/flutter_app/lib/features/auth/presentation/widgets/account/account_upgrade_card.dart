import 'package:flutter/material.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../core/widgets/bova_button.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../../domain/entities/user.dart';
import '../../pages/pricing_page.dart';
import 'account_theme.dart';

/// Upgrade CTA card — prompts free→pro or pro→lifetime.
class AccountUpgradeCard extends StatefulWidget {
  final User user;
  const AccountUpgradeCard({super.key, required this.user});

  @override
  State<AccountUpgradeCard> createState() => _AccountUpgradeCardState();
}

class _AccountUpgradeCardState extends State<AccountUpgradeCard> {
  bool _hovered = false;

  void _openPricing(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PricingPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final c = AccountColors.of(context);
    final duration = DesignSystem.motion(context);
    final isPro = widget.user.accountType == AccountType.pro;

    final gradient = isPro
        ? (c.isDark
            ? const LinearGradient(
                colors: [Color(0xFF8A3A09), Color(0xFFB45309), Color(0xFFD97706)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : DesignSystem.lifetimeGradient)
        : LinearGradient(
            colors: c.isDark
                ? [
                    c.panel,
                    Color.alphaBlend(
                      c.accent.withValues(alpha: 0.14),
                      c.panel,
                    ),
                  ]
                : [
                    c.panel,
                    Color.alphaBlend(
                      c.accentSoft.withValues(alpha: 0.65),
                      c.panel,
                    ),
                  ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          );

    final borderColor = isPro
        ? DesignSystem.accent300.withValues(alpha: _hovered ? 0.65 : 0.32)
        : _hovered
            ? c.accent.withValues(alpha: 0.45)
            : c.isDark
                ? c.accent.withValues(alpha: 0.24)
                : c.accent.withValues(alpha: 0.2);

    final eyebrowColor =
        isPro ? Colors.white.withValues(alpha: 0.84) : c.accent;
    final titleColor = isPro ? Colors.white : c.textPrimary;
    final descriptionColor =
        isPro ? Colors.white.withValues(alpha: 0.88) : c.textSecondary;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AccountSurfacePanel(
        padding: EdgeInsets.zero,
        backgroundColor: Colors.transparent,
        borderColor: borderColor,
        boxShadow: c.isDark ? const [] : DesignSystem.shadowMd,
        child: AnimatedContainer(
          duration: duration,
          curve: DesignSystem.easeOutQuart,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
          ),
          child: Padding(
            padding: const EdgeInsets.all(DesignSystem.space5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignSystem.space2 + 2,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isPro
                            ? Colors.white.withValues(alpha: 0.18)
                            : c.accentSoft,
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusFull),
                      ),
                      child: Text(
                        l.accountUpgradeTitle,
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          fontWeight: DesignSystem.weightSemibold,
                          color: eyebrowColor,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DesignSystem.space3),
                Text(
                  isPro ? l.accountUpgradeToLifetime : l.accountUpgradeToPro,
                  style: TextStyle(
                    fontFamily: DesignSystem.displayFontFamily,
                    fontSize: DesignSystem.textXl,
                    fontWeight: DesignSystem.weightBold,
                    color: titleColor,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: DesignSystem.space2),
                Text(
                  isPro
                      ? l.accountUpgradeLifetimeDesc
                      : l.accountUpgradeProDesc,
                  style: TextStyle(
                    fontSize: DesignSystem.textSm,
                    color: descriptionColor,
                    height: 1.55,
                  ),
                ),
                const SizedBox(height: DesignSystem.space4),
                if (isPro)
                  _LifetimeUpgradeButton(
                    label: l.accountViewLifetimePlan,
                    onPressed: () => _openPricing(context),
                  )
                else
                  BovaButton(
                    text: l.accountViewProPlan,
                    icon: Icons.upgrade_rounded,
                    onPressed: () => _openPricing(context),
                    isFullWidth: true,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LifetimeUpgradeButton extends StatefulWidget {
  const _LifetimeUpgradeButton({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  State<_LifetimeUpgradeButton> createState() => _LifetimeUpgradeButtonState();
}

class _LifetimeUpgradeButtonState extends State<_LifetimeUpgradeButton> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = DesignSystem.motion(context);
    return ValueListenableBuilder<Set<WidgetState>>(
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
          onPressed: widget.onPressed,
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: Text(widget.label),
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: 0.14),
            foregroundColor: Colors.white,
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.5),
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
    );
  }
}
