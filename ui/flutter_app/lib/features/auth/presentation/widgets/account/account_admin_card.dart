import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../pages/pricing_admin_page.dart';
import '../../pages/redemption_admin_page.dart';
import 'account_theme.dart';

/// Admin tools card — pricing and redemption code management.
class AccountAdminCard extends StatelessWidget {
  const AccountAdminCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final adminColor =
        c.isDark ? DesignSystem.accent400 : DesignSystem.warning;

    return AccountSurfacePanel(
      boxShadow: c.isDark ? const [] : DesignSystem.shadowSm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AccountSectionHeader(
            icon: Icons.admin_panel_settings_outlined,
            title: l.accountAdminTools,
            subtitle: l.accountAdminDesc,
            iconColor: adminColor,
            iconBackground: adminColor.withValues(
              alpha: c.isDark ? 0.16 : 0.12,
            ),
          ),
          const SizedBox(height: DesignSystem.space4),
          _ActionTile(
            icon: Icons.sell_outlined,
            title: l.accountPricingManagement,
            subtitle: l.accountPricingDesc,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const PricingAdminPage(),
                ),
              );
            },
          ),
          const SizedBox(height: DesignSystem.space3),
          _ActionTile(
            icon: Icons.confirmation_number_outlined,
            title: l.accountRedemptionManagement,
            subtitle: l.accountRedemptionDesc,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const RedemptionAdminPage(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  State<_ActionTile> createState() => _ActionTileState();
}

class _ActionTileState extends State<_ActionTile> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final duration = DesignSystem.motion(context);
    final radius = BorderRadius.circular(DesignSystem.radiusLg);

    final baseFill = c.isDark
        ? Colors.white.withValues(alpha: 0.045)
        : c.colorScheme.onSurface.withValues(alpha: 0.035);
    final effectiveFill = _hovered
        ? Color.alphaBlend(
            c.accent.withValues(alpha: c.isDark ? 0.08 : 0.045),
            baseFill,
          )
        : baseFill;

    return Semantics(
      button: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.99 : 1.0,
            duration: duration,
            curve: DesignSystem.easeOutQuart,
            child: AnimatedContainer(
              duration: duration,
              curve: DesignSystem.easeOutQuart,
              padding: const EdgeInsets.all(DesignSystem.space4),
              decoration: BoxDecoration(
                color: effectiveFill,
                borderRadius: radius,
                border: Border.all(
                  color: _focused
                      ? c.accent
                      : _hovered
                          ? c.accent.withValues(alpha: 0.35)
                          : c.panelBorder.withValues(alpha: 0.7),
                  width: _focused ? 1.5 : 0.75,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _hovered ? c.accentSoft : c.panel,
                      borderRadius: BorderRadius.circular(DesignSystem.radiusMd + 2),
                      border: Border.all(
                        color: _hovered
                            ? c.accent.withValues(alpha: 0.25)
                            : c.panelBorder,
                        width: 0.75,
                      ),
                    ),
                    child: Icon(
                      widget.icon,
                      size: 19,
                      color: _hovered ? c.accent : c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: DesignSystem.textSm,
                            fontWeight: DesignSystem.weightSemibold,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          style: TextStyle(
                            fontSize: DesignSystem.textXs,
                            color: c.textSecondary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space2),
                  AnimatedSlide(
                    offset: _hovered ? const Offset(0.15, 0) : Offset.zero,
                    duration: duration,
                    curve: DesignSystem.easeOutQuart,
                    child: Icon(
                      CupertinoIcons.chevron_right,
                      size: 16,
                      color: _hovered ? c.accent : c.textTertiary,
                    ),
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
