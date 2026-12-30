import 'package:flutter/material.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../../domain/entities/user.dart';
import 'account_theme.dart';

/// Usage statistics card — servers, devices, storage.
class AccountUsageCard extends StatelessWidget {
  final User user;
  const AccountUsageCard({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);

    return AccountSurfacePanel(
      boxShadow: c.isDark ? const [] : DesignSystem.shadowSm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AccountSectionHeader(
            icon: Icons.equalizer_rounded,
            title: l.accountUsage,
            subtitle: l.accountUsageDescription,
          ),
          const SizedBox(height: DesignSystem.space5),
          _UsageLine(
            icon: Icons.dns_outlined,
            label: l.accountUsageServers,
            current: user.usage.serverCount.toDouble(),
            max: user.limits.maxServers.toDouble(),
            unlimitedLabel: l.accountUsageUnlimited,
            formatter: (v) => v.toStringAsFixed(0),
          ),
          const SizedBox(height: DesignSystem.space4),
          _UsageLine(
            icon: Icons.devices_outlined,
            label: l.accountUsageDevices,
            current: user.usage.deviceCount.toDouble(),
            max: user.limits.maxDevices.toDouble(),
            unlimitedLabel: l.accountUsageUnlimited,
            formatter: (v) => v.toStringAsFixed(0),
          ),
          const SizedBox(height: DesignSystem.space4),
          _UsageLine(
            icon: Icons.storage_outlined,
            label: l.accountUsageStorage,
            current: user.usage.storageUsedMb.toDouble(),
            max: user.limits.storageQuotaMb.toDouble(),
            unlimitedLabel: l.accountUsageUnlimited,
            formatter: (v) => '${v.toStringAsFixed(v >= 100 ? 0 : 1)} MB',
          ),
        ],
      ),
    );
  }
}

class _UsageLine extends StatelessWidget {
  final IconData icon;
  final String label;
  final double current;
  final double max;
  final String unlimitedLabel;
  final String Function(double) formatter;

  const _UsageLine({
    required this.icon,
    required this.label,
    required this.current,
    required this.max,
    required this.unlimitedLabel,
    required this.formatter,
  });

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);

    final isUnlimited = max < 0;
    final progress =
        (isUnlimited || max <= 0) ? 0.0 : (current / max).clamp(0.0, 1.0);
    final isNearLimit = !isUnlimited && max > 0 && progress >= 0.8;
    final warningColor =
        c.isDark ? const Color(0xFFFB923C) : DesignSystem.warning;
    final successColor =
        c.isDark ? const Color(0xFF34D399) : DesignSystem.success;
    final barColor = isNearLimit ? warningColor : c.accent;
    final iconBg = isNearLimit
        ? warningColor.withValues(alpha: c.isDark ? 0.16 : 0.12)
        : c.accentSoft;
    final trackColor = c.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : c.panelBorder.withValues(alpha: 0.7);

    final valueText = isUnlimited
        ? formatter(current)
        : '${formatter(current)} / ${formatter(max)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
              ),
              child: Icon(icon, size: 17, color: barColor),
            ),
            const SizedBox(width: DesignSystem.space3),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: DesignSystem.space2,
                runSpacing: 2,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      fontWeight: DesignSystem.weightMedium,
                      color: c.textPrimary,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        valueText,
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          fontWeight: DesignSystem.weightSemibold,
                          color: isNearLimit
                              ? warningColor
                              : c.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (isUnlimited) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: successColor.withValues(
                              alpha: c.isDark ? 0.16 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(
                              DesignSystem.radiusFull,
                            ),
                          ),
                          child: Text(
                            unlimitedLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: DesignSystem.weightSemibold,
                              color: successColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (!isUnlimited) ...[
          const SizedBox(height: DesignSystem.space2),
          ClipRRect(
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: DesignSystem.motion(
                context,
                DesignSystem.durationNormal,
              ),
              curve: DesignSystem.easeOutQuart,
              builder: (context, animatedValue, _) => LinearProgressIndicator(
                value: animatedValue,
                minHeight: 6,
                backgroundColor: trackColor,
                valueColor: AlwaysStoppedAnimation<Color>(barColor),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
