import 'package:flutter/material.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../../domain/entities/user.dart';
import 'account_theme.dart';

/// Plan card — shows current plan info (free / pro / lifetime).
/// Lifetime gets a signature deep obsidian-indigo & gold cinema card.
class AccountPlanCard extends StatelessWidget {
  final User user;
  const AccountPlanCard({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    if (user.accountType == AccountType.lifetime) {
      return _LifetimePlanCard(user: user);
    }
    return _StandardPlanCard(user: user);
  }
}

// ─── Lifetime premium card ───────────────────────────────────────────

class _LifetimePlanCard extends StatefulWidget {
  final User user;
  const _LifetimePlanCard({required this.user});

  @override
  State<_LifetimePlanCard> createState() => _LifetimePlanCardState();
}

class _LifetimePlanCardState extends State<_LifetimePlanCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final duration = DesignSystem.motion(context);

    const cardIndigo = Color(0xFF171A3C);
    const cardIndigoDeep = Color(0xFF0B0D24);
    const cardText = Color(0xFFF6F2E9);
    const cardMuted = Color(0xFFB1B5D4);
    const goldSurface = Color(0xFFF4E4BD);
    const goldText = Color(0xFF4D3812);
    const goldRim = DesignSystem.accent400;

    final shellColors = c.isDark
        ? [
            Color.alphaBlend(goldRim.withValues(alpha: 0.06), c.panel),
            c.panel,
          ]
        : [
            c.panel,
            Color.alphaBlend(
              DesignSystem.accent200.withValues(alpha: 0.32),
              c.panel,
            ),
          ];

    final isCompact = MediaQuery.sizeOf(context).width < 1080;

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.accountLabelLifetime,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: DesignSystem.weightSemibold,
            color: cardMuted,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: DesignSystem.space2),
        Text(
          l.accountLifetimeRightsTitle,
          style: TextStyle(
            fontFamily: DesignSystem.displayFontFamily,
            fontSize: isCompact ? 24 : 28,
            fontWeight: DesignSystem.weightBold,
            color: cardText,
            letterSpacing: -0.3,
            height: 1.12,
          ),
        ),
        const SizedBox(height: DesignSystem.space3),
        Text(
          l.accountDescLifetime,
          style: const TextStyle(
            fontSize: DesignSystem.textSm,
            fontWeight: DesignSystem.weightMedium,
            color: cardMuted,
            height: 1.5,
          ),
        ),
      ],
    );

    final privilegePill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: DesignSystem.space2,
      ),
      decoration: BoxDecoration(
        color: goldSurface,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            size: 15,
            color: goldText,
          ),
          const SizedBox(width: 6),
          Text(
            l.accountLifetimeChip,
            style: const TextStyle(
              fontSize: DesignSystem.textXs,
              fontWeight: DesignSystem.weightSemibold,
              color: goldText,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AccountSurfacePanel(
        padding: EdgeInsets.zero,
        backgroundColor: Colors.transparent,
        borderColor: _hovered
            ? goldRim.withValues(alpha: c.isDark ? 0.45 : 0.55)
            : c.panelBorder,
        boxShadow: c.isDark ? const [] : DesignSystem.shadowMd,
        child: AnimatedContainer(
          duration: duration,
          curve: DesignSystem.easeOutQuart,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: shellColors,
            ),
          ),
          padding: const EdgeInsets.all(DesignSystem.space4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DesignSystem.radiusXl + 8),
            child: AnimatedContainer(
              duration: duration,
              curve: DesignSystem.easeOutQuart,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [cardIndigo, cardIndigoDeep],
                ),
                borderRadius: BorderRadius.circular(DesignSystem.radiusXl + 8),
                border: Border.all(
                  color: goldRim.withValues(alpha: _hovered ? 0.45 : 0.24),
                ),
              ),
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: CustomPaint(
                      painter: _PremiumWavePatternPainter(),
                    ),
                  ),
                  Positioned(
                    right: 18,
                    top: 12,
                    child: IgnorePointer(
                      child: Text(
                        l.accountVip,
                        style: TextStyle(
                          fontFamily: DesignSystem.displayFontFamily,
                          fontSize: 78,
                          fontWeight: FontWeight.w800,
                          color: goldRim.withValues(alpha: 0.1),
                          letterSpacing: 1,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            goldRim.withValues(alpha: 0.1),
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.03),
                          ],
                          stops: const [0, 0.48, 1],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(DesignSystem.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        privilegePill,
                        const SizedBox(height: DesignSystem.space6),
                        titleBlock,
                      ],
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

// ─── Standard plan card (Free / Pro) ─────────────────────────────────

class _StandardPlanCard extends StatefulWidget {
  final User user;
  const _StandardPlanCard({required this.user});

  @override
  State<_StandardPlanCard> createState() => _StandardPlanCardState();
}

class _StandardPlanCardState extends State<_StandardPlanCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final c = AccountColors.of(context);
    final l = S.of(context);
    final palette = AccountPalette.forType(user.accountType, c);
    final duration = DesignSystem.motion(context);

    final title = switch (user.accountType) {
      AccountType.free => l.accountPlanFree,
      AccountType.pro => l.accountPlanPro,
      AccountType.lifetime => l.accountPlanLifetime,
    };

    final eyebrow = switch (user.accountType) {
      AccountType.free => l.accountLabelFree,
      AccountType.pro => l.accountLabelPro,
      AccountType.lifetime => l.accountLabelLifetime,
    };

    final description = switch (user.accountType) {
      AccountType.free => l.accountDescFree,
      AccountType.pro => l.accountDescPro,
      AccountType.lifetime => l.accountDescLifetime,
    };

    final features = switch (user.accountType) {
      AccountType.free => [
          l.accountFeatureLocalPlayback,
          l.accountFeatureLibraryManagement,
          l.accountFeatureBasicService,
        ],
      AccountType.pro => [
          l.accountFeatureCloudSync,
          l.accountFeatureMoreDevices,
          l.accountFeatureAdvancedWorkspace,
          l.accountFeaturePriorityAccess,
        ],
      AccountType.lifetime => [
          l.accountFeatureCloudSync,
          l.accountFeatureUnlimitedDevices,
          l.accountFeatureLargerQuota,
          l.accountFeatureAdvancedWorkspace,
          l.accountFeaturePriorityAccess,
          l.accountFeatureNoRenewal,
        ],
    };

    final isFree = user.accountType == AccountType.free;

    final gradientColors = c.isDark
        ? [
            c.panel,
            Color.alphaBlend(
              palette.surface.withValues(alpha: 0.65),
              c.panel,
            ),
          ]
        : [
            c.panel,
            Color.alphaBlend(
              palette.surface.withValues(alpha: isFree ? 0.72 : 0.62),
              c.panel,
            ),
          ];

    final borderColor = _hovered
        ? palette.deep.withValues(alpha: c.isDark ? 0.5 : 0.36)
        : c.isDark
            ? palette.deep.withValues(alpha: 0.24)
            : palette.base.withValues(alpha: 0.75);

    final headlineColor = palette.text;
    final iconTileColor = c.isDark
        ? palette.surface
        : Color.alphaBlend(palette.surface.withValues(alpha: 0.9), c.panel);
    final featurePanelColor = c.isDark
        ? Colors.white.withValues(alpha: 0.04)
        : c.overlayWhiteStrong;
    final featureBorderColor = c.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : c.panelBorder;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AccountSurfacePanel(
        padding: EdgeInsets.zero,
        backgroundColor: Colors.transparent,
        borderColor: borderColor,
        boxShadow: c.isDark ? const [] : DesignSystem.shadowSm,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
          child: AnimatedContainer(
            duration: duration,
            curve: DesignSystem.easeOutQuart,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Stack(
              children: [
                if (isFree)
                  Positioned(
                    right: 18,
                    top: 12,
                    child: IgnorePointer(
                      child: Text(
                        'FREE',
                        style: TextStyle(
                          fontFamily: DesignSystem.displayFontFamily,
                          fontSize: 64,
                          fontWeight: FontWeight.w800,
                          color: palette.deep.withValues(
                            alpha: c.isDark ? 0.07 : 0.055,
                          ),
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(DesignSystem.space5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: iconTileColor,
                              borderRadius:
                                  BorderRadius.circular(DesignSystem.radiusLg + 4),
                              border: Border.all(
                                color: palette.deep.withValues(
                                  alpha: c.isDark ? 0.25 : 0.14,
                                ),
                              ),
                            ),
                            child: Icon(
                              palette.icon,
                              color: headlineColor,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: DesignSystem.space3),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: DesignSystem.space2,
                                  runSpacing: DesignSystem.space1,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      eyebrow,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: DesignSystem.weightSemibold,
                                        color: c.textTertiary,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: DesignSystem.space2,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.surface,
                                        borderRadius: BorderRadius.circular(
                                          DesignSystem.radiusFull,
                                        ),
                                        border: Border.all(
                                          color: palette.deep.withValues(
                                            alpha: c.isDark ? 0.3 : 0.22,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        user.accountType.displayName,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight:
                                              DesignSystem.weightSemibold,
                                          color: headlineColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  title,
                                  style: TextStyle(
                                    fontFamily: DesignSystem.displayFontFamily,
                                    fontSize: DesignSystem.text2xl,
                                    fontWeight: DesignSystem.weightBold,
                                    color: c.textPrimary,
                                    letterSpacing: -0.3,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      Text(
                        description,
                        style: TextStyle(
                          fontSize: DesignSystem.textSm,
                          color: c.textSecondary,
                          height: 1.55,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(DesignSystem.space4),
                        decoration: BoxDecoration(
                          color: featurePanelColor,
                          borderRadius:
                              BorderRadius.circular(DesignSystem.radiusXl),
                          border: Border.all(color: featureBorderColor),
                        ),
                        child: Wrap(
                          spacing: DesignSystem.space4,
                          runSpacing: DesignSystem.space2,
                          children: features
                              .map(
                                (feature) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color:
                                            headlineColor.withValues(alpha: 0.85),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: DesignSystem.space2),
                                    Flexible(
                                      child: Text(
                                        feature,
                                        style: TextStyle(
                                          fontSize: DesignSystem.textSm,
                                          fontWeight: DesignSystem.weightMedium,
                                          color: c.textPrimary
                                              .withValues(alpha: 0.85),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      if (user.accountType == AccountType.pro &&
                          user.proExpiresAt != null) ...[
                        const SizedBox(height: DesignSystem.space3),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: DesignSystem.space3,
                            vertical: DesignSystem.space3,
                          ),
                          decoration: BoxDecoration(
                            color: palette.surface,
                            borderRadius:
                                BorderRadius.circular(DesignSystem.radiusLg),
                            border: Border.all(
                              color: palette.deep.withValues(
                                alpha: c.isDark ? 0.3 : 0.2,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.schedule_outlined,
                                size: 17,
                                color: headlineColor,
                              ),
                              const SizedBox(width: DesignSystem.space2),
                              Expanded(
                                child: Text(
                                  l.accountExpiresAt(
                                    formatAccountDate(user.proExpiresAt!),
                                  ),
                                  style: TextStyle(
                                    fontSize: DesignSystem.textSm,
                                    fontWeight: DesignSystem.weightMedium,
                                    color: headlineColor,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Premium wave pattern painter ────────────────────────────────────

class _PremiumWavePatternPainter extends CustomPainter {
  const _PremiumWavePatternPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..color = Colors.white.withValues(alpha: 0.065)
      ..isAntiAlias = true;

    for (var index = 0; index < 12; index++) {
      final y = size.height * 0.12 + index * 18;
      final path = Path()
        ..moveTo(size.width * 0.24, y)
        ..quadraticBezierTo(
          size.width * 0.54,
          y - 24,
          size.width * 1.04,
          y + 12,
        );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
