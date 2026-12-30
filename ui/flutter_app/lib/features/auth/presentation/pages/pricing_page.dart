import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/config/env_config.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/widgets/bova_button.dart';
import '../../../../core/widgets/bova_text_field.dart';
import '../../../../features/billing/domain/entities/billing_plan.dart';
import '../../../../features/billing/domain/entities/payment_order.dart';
import '../../../../features/billing/domain/entities/payment_status.dart';
import '../../../../features/billing/domain/entities/pricing_config.dart';
import '../../../../features/billing/presentation/providers/billing_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../providers/auth_provider.dart';

class PricingPage extends StatefulWidget {
  const PricingPage({super.key});

  @override
  State<PricingPage> createState() => _PricingPageState();
}

class _PricingPageState extends State<PricingPage> {
  bool _hasRequestedPricingConfigs = false;
  String _selectedPlanId = 'pro_monthly';

  List<_PlanSpec> _buildPlans(
    S l10n,
    BillingProvider billingProvider,
    _PricingPalette p,
  ) {
    final pricingByPlanId = <String, PricingConfig>{
      for (final config in billingProvider.pricingConfigs)
        if (config.isActive) config.planId: config,
    };

    return [
      _buildFreePlan(l10n, p),
      _buildPlanFromConfig(
        l10n,
        pricingByPlanId['pro_monthly'],
        planId: 'pro_monthly',
        fallbackTitle: l10n.pricingPlanPro,
        fallbackPrice: l10n.pricingPlanProPrice,
        fallbackPeriod: l10n.pricingPlanProPeriod,
        fallbackDescription: l10n.pricingPlanProDesc,
        fallbackBadge: l10n.pricingBadgeMostPopular,
        fallbackCta: l10n.pricingPlanProCta,
        fallbackFeatures: [
          l10n.pricingPlanProFeature1,
          l10n.pricingPlanProFeature2,
          l10n.pricingPlanProFeature3,
          l10n.pricingPlanProFeature4,
          l10n.pricingPlanProFeature5,
          l10n.pricingPlanProFeature6,
        ],
        icon: Icons.workspace_premium_outlined,
        accent: p.roseAccent,
        accentSoft: p.roseSoft,
        onAccent: p.onRoseAccent,
        isFeatured: true,
        fallbackMaxServers: -1,
        fallbackMaxDevices: 5,
        fallbackStorageQuotaMb: 1024,
        fallbackSupportsGithubSync: true,
        fallbackSupportsPrioritySupport: true,
        fallbackSupportsLifetimeUpdates: false,
      ),
      _buildPlanFromConfig(
        l10n,
        pricingByPlanId['lifetime'],
        planId: 'lifetime',
        fallbackTitle: l10n.pricingPlanLifetime,
        fallbackPrice: l10n.pricingPlanLifetimePrice,
        fallbackPeriod: l10n.pricingPlanLifetimePeriod,
        fallbackDescription: l10n.pricingPlanLifetimeDesc,
        fallbackBadge: l10n.pricingBadgeBestValue,
        fallbackCta: l10n.pricingPlanLifetimeCta,
        fallbackFeatures: [
          l10n.pricingPlanLifetimeFeature1,
          l10n.pricingPlanLifetimeFeature2,
          l10n.pricingPlanLifetimeFeature3,
          l10n.pricingPlanLifetimeFeature4,
          l10n.pricingPlanLifetimeFeature5,
          l10n.pricingPlanLifetimeFeature6,
          l10n.pricingPlanLifetimeFeature7,
        ],
        icon: Icons.auto_awesome_outlined,
        accent: p.goldAccent,
        accentSoft: p.goldSoft,
        onAccent: p.onGoldAccent,
        isGold: true,
        fallbackMaxServers: -1,
        fallbackMaxDevices: -1,
        fallbackStorageQuotaMb: 5120,
        fallbackSupportsGithubSync: true,
        fallbackSupportsPrioritySupport: true,
        fallbackSupportsLifetimeUpdates: true,
      ),
    ];
  }

  _PlanSpec _buildFreePlan(S l10n, _PricingPalette p) {
    return _PlanSpec(
      id: 'free',
      title: l10n.pricingPlanFree,
      price: l10n.pricingPlanFreePrice,
      period: l10n.pricingPlanFreePeriod,
      badge: l10n.pricingStarter,
      icon: Icons.person_outline,
      accent: p.textSecondary,
      accentSoft: p.neutralSoft,
      onAccent: p.textPrimary,
      description: l10n.pricingPlanFreeDesc,
      cta: l10n.pricingPlanFreeCta,
      features: [
        l10n.pricingPlanFreeFeature1,
        l10n.pricingPlanFreeFeature2,
        l10n.pricingPlanFreeFeature3,
        l10n.pricingPlanFreeFeature4,
        l10n.pricingPlanFreeFeature5,
      ],
      priceValue: 0,
      maxServers: 10,
      maxDevices: 2,
      storageQuotaMb: 100,
      supportsGithubSync: false,
      supportsPrioritySupport: false,
      supportsLifetimeUpdates: false,
    );
  }

  _PlanSpec _buildPlanFromConfig(
    S l10n,
    PricingConfig? config, {
    required String planId,
    required String fallbackTitle,
    required String fallbackPrice,
    required String fallbackPeriod,
    required String fallbackDescription,
    required String fallbackBadge,
    required String fallbackCta,
    required List<String> fallbackFeatures,
    required IconData icon,
    required Color accent,
    required Color accentSoft,
    required Color onAccent,
    bool isFeatured = false,
    bool isGold = false,
    int? fallbackMaxServers,
    int? fallbackMaxDevices,
    int? fallbackStorageQuotaMb,
    bool fallbackSupportsGithubSync = false,
    bool fallbackSupportsPrioritySupport = false,
    bool fallbackSupportsLifetimeUpdates = false,
  }) {
    final effectiveConfig = config;
    return _PlanSpec(
      id: effectiveConfig?.planId ?? planId,
      title: effectiveConfig?.displayName.trim().isNotEmpty == true
          ? effectiveConfig!.displayName
          : fallbackTitle,
      price: effectiveConfig != null
          ? _formatPrice(effectiveConfig.priceCny)
          : fallbackPrice,
      period: effectiveConfig != null
          ? _displayPeriod(effectiveConfig, l10n)
          : fallbackPeriod,
      badge: _badgeForPlanId(effectiveConfig?.planId, fallbackBadge, l10n),
      icon: icon,
      accent: accent,
      accentSoft: accentSoft,
      onAccent: onAccent,
      description: effectiveConfig?.description.trim().isNotEmpty == true
          ? effectiveConfig!.description
          : fallbackDescription,
      cta: fallbackCta,
      features: fallbackFeatures,
      isFeatured: isFeatured,
      isGold: isGold,
      priceValue: effectiveConfig?.priceCny,
      maxServers: effectiveConfig?.maxServers ?? fallbackMaxServers,
      maxDevices: effectiveConfig?.maxDevices ?? fallbackMaxDevices,
      storageQuotaMb: effectiveConfig?.storageQuotaMb ?? fallbackStorageQuotaMb,
      supportsGithubSync:
          effectiveConfig != null ? true : fallbackSupportsGithubSync,
      supportsPrioritySupport:
          effectiveConfig != null ? true : fallbackSupportsPrioritySupport,
      supportsLifetimeUpdates:
          effectiveConfig?.isLifetime ?? fallbackSupportsLifetimeUpdates,
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final l10n = S.of(context);
      final billingProvider = context.read<BillingProvider>();
      if (!_hasRequestedPricingConfigs &&
          !billingProvider.isLoadingPricingConfigs &&
          billingProvider.pricingConfigs.isEmpty) {
        _hasRequestedPricingConfigs = true;
        billingProvider.loadPricingConfigs().catchError((Object error) {
          debugPrint('[BillingUI] loadPricingConfigs error: $error');
          if (!mounted) {
            return <PricingConfig>[];
          }
          _showErrorSnackBar(l10n.pricingLoadConfigsFailed(error.toString()));
          return <PricingConfig>[];
        });
      }
    });
  }

  void _showErrorSnackBar(String message) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(color: scheme.onError)),
        backgroundColor: scheme.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final p = _PricingPalette.of(context);
    final user = context.watch<AuthProvider>().user;
    final currentPlanId = _currentPlanId(user);
    final billingProvider = context.watch<BillingProvider>();
    final plans = _buildPlans(l10n, billingProvider, p);
    final width = MediaQuery.sizeOf(context).width;
    final horizontalPadding = width < DesignSystem.breakpointMobile
        ? DesignSystem.space4
        : DesignSystem.space6;

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: Icon(
            CupertinoIcons.chevron_back,
            color: p.textPrimary,
            size: 22,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          l10n.pricingTitle,
          style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(color: p.textPrimary) ??
              TextStyle(
                fontSize: DesignSystem.textLg,
                fontWeight: DesignSystem.weightSemibold,
                color: p.textPrimary,
              ),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          DesignSystem.space2,
          horizontalPadding,
          DesignSystem.space10,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1160),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHero(l10n, plans, p),
                const SizedBox(height: DesignSystem.space5),
                if (billingProvider.isLoadingPricingConfigs &&
                    billingProvider.pricingConfigs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: DesignSystem.space8,
                    ),
                    child: Center(
                      child: CircularProgressIndicator(color: p.roseAccent),
                    ),
                  )
                else ...[
                  _buildPlanSelectorStrip(plans, p),
                  const SizedBox(height: DesignSystem.space4),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 900) {
                        return _buildDesktopPlans(plans, currentPlanId, l10n, p);
                      }
                      return _buildStackedPlans(plans, currentPlanId, l10n, p);
                    },
                  ),
                  const SizedBox(height: DesignSystem.space5),
                  _buildFeatureComparison(plans, currentPlanId, l10n, p),
                ],
                const SizedBox(height: DesignSystem.space5),
                _buildFAQ(l10n, p),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHero(S l10n, List<_PlanSpec> plans, _PricingPalette p) {
    final paidPlans =
        plans.where((plan) => plan.id != 'free').toList(growable: false);
    final hasUnlimitedDevices =
        paidPlans.any((plan) => (plan.maxDevices ?? 0) < 0);
    final maxDevices = paidPlans
        .map((plan) => plan.maxDevices)
        .whereType<int>()
        .where((v) => v > 0)
        .fold<int>(0, (previous, value) => value > previous ? value : previous);
    final maxStorageMb = paidPlans
        .map((plan) => plan.storageQuotaMb)
        .whereType<int>()
        .fold<int>(0, (previous, value) => value > previous ? value : previous);

    final isCompact = MediaQuery.sizeOf(context).width < 520;

    return _buildPanel(
      p: p,
      padding: EdgeInsets.zero,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
          gradient: LinearGradient(
            colors: p.isDark
                ? [
                    p.panel,
                    Color.alphaBlend(
                      p.roseAccent.withValues(alpha: 0.08),
                      p.panel,
                    ),
                    Color.alphaBlend(
                      p.goldAccent.withValues(alpha: 0.06),
                      p.panel,
                    ),
                  ]
                : [
                    p.panel,
                    Color.alphaBlend(
                      p.roseSoft.withValues(alpha: 0.55),
                      p.panel,
                    ),
                    Color.alphaBlend(
                      p.goldSoft.withValues(alpha: 0.45),
                      p.panel,
                    ),
                  ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(
            isCompact ? DesignSystem.space5 : DesignSystem.space6,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DesignSystem.space3,
                  vertical: DesignSystem.space1,
                ),
                decoration: BoxDecoration(
                  color: p.roseSoft,
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  border: Border.all(
                    color: p.roseAccent.withValues(alpha: p.isDark ? 0.3 : 0.2),
                  ),
                ),
                child: Text(
                  l10n.pricingWorkspace,
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    fontWeight: DesignSystem.weightSemibold,
                    color: p.roseAccent,
                  ),
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              Text(
                l10n.pricingChoosePlan,
                style: TextStyle(
                  fontFamily: DesignSystem.displayFontFamily,
                  fontSize: isCompact ? 26 : 32,
                  fontWeight: DesignSystem.weightBold,
                  color: p.textPrimary,
                  letterSpacing: -0.4,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: DesignSystem.space2),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Text(
                  l10n.pricingHeroDesc,
                  style: TextStyle(
                    fontSize: DesignSystem.textSm,
                    color: p.textSecondary,
                    height: 1.6,
                  ),
                ),
              ),
              const SizedBox(height: DesignSystem.space5),
              Wrap(
                spacing: DesignSystem.space3,
                runSpacing: DesignSystem.space3,
                children: [
                  _HeroStat(
                    label: l10n.pricingCrossDeviceSync,
                    value: l10n.pricingIncluded,
                    palette: p,
                  ),
                  _HeroStat(
                    label: l10n.pricingDeviceQuota,
                    value: hasUnlimitedDevices
                        ? l10n.pricingUnlimited
                        : (maxDevices > 0
                            ? _formatLimit(maxDevices, l10n)
                            : '—'),
                    palette: p,
                  ),
                  _HeroStat(
                    label: l10n.pricingCloudStorage,
                    value:
                        maxStorageMb > 0 ? _formatStorage(maxStorageMb) : '—',
                    palette: p,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlanSelectorStrip(List<_PlanSpec> plans, _PricingPalette p) {
    final duration = DesignSystem.motion(context);

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
          border: Border.all(color: p.panelBorder),
        ),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final plan in plans)
              _PlanSelectorPill(
                label: plan.title,
                price: plan.price,
                isSelected: _selectedPlanId == plan.id,
                accent: plan.id == 'free' ? p.roseAccent : plan.accent,
                onAccent: plan.id == 'free' ? p.onRoseAccent : plan.onAccent,
                palette: p,
                duration: duration,
                onTap: () => setState(() => _selectedPlanId = plan.id),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStackedPlans(
    List<_PlanSpec> plans,
    String currentPlanId,
    S l10n,
    _PricingPalette p,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < plans.length; i++) ...[
          _PricingTierCard(
            plan: plans[i],
            isCurrentPlan: plans[i].id == currentPlanId,
            isSelected: _selectedPlanId == plans[i].id,
            l10n: l10n,
            palette: p,
            stretchHeight: false,
            onSelect: () => setState(() => _selectedPlanId = plans[i].id),
            onPurchase: () => _handlePurchase(context, plans[i].id),
          ),
          if (i != plans.length - 1) const SizedBox(height: DesignSystem.space4),
        ],
      ],
    );
  }

  Widget _buildDesktopPlans(
    List<_PlanSpec> plans,
    String currentPlanId,
    S l10n,
    _PricingPalette p,
  ) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int index = 0; index < plans.length; index++) ...[
            Expanded(
              child: _PricingTierCard(
                plan: plans[index],
                isCurrentPlan: plans[index].id == currentPlanId,
                isSelected: _selectedPlanId == plans[index].id,
                l10n: l10n,
                palette: p,
                stretchHeight: true,
                onSelect: () =>
                    setState(() => _selectedPlanId = plans[index].id),
                onPurchase: () => _handlePurchase(context, plans[index].id),
              ),
            ),
            if (index != plans.length - 1)
              const SizedBox(width: DesignSystem.space4),
          ],
        ],
      ),
    );
  }

  Widget _buildFeatureComparison(
    List<_PlanSpec> plans,
    String currentPlanId,
    S l10n,
    _PricingPalette p,
  ) {
    return _buildPanel(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.table_chart_outlined,
            title: l10n.pricingFeatureComparison,
            subtitle: l10n.pricingFeatureComparisonDesc,
            p: p,
          ),
          const SizedBox(height: DesignSystem.space5),
          LayoutBuilder(
            builder: (context, constraints) {
              const minTableWidth = 540.0;
              final needsScroll = constraints.maxWidth < minTableWidth;
              final tableContent = Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                  border: Border.all(color: p.panelBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    _buildComparisonHeader(plans, currentPlanId, p),
                    _buildComparisonRow(
                      l10n.pricingServerCount,
                      plans
                          .map((plan) => _ComparisonValue.text(
                                _formatLimit(plan.maxServers, l10n),
                                highlight: plan.id == _selectedPlanId,
                                accent: plan.accent,
                              ))
                          .toList(growable: false),
                      p: p,
                    ),
                    _buildComparisonRow(
                      l10n.pricingDeviceCount,
                      plans
                          .map((plan) => _ComparisonValue.text(
                                _formatLimit(plan.maxDevices, l10n),
                                highlight: plan.id == _selectedPlanId,
                                accent: plan.accent,
                              ))
                          .toList(growable: false),
                      p: p,
                    ),
                    _buildComparisonRow(
                      l10n.pricingCloudStorage,
                      plans
                          .map((plan) => _ComparisonValue.text(
                                _formatStorage(plan.storageQuotaMb),
                                highlight: plan.id == _selectedPlanId,
                                accent: plan.accent,
                              ))
                          .toList(growable: false),
                      p: p,
                    ),
                    _buildComparisonRow(
                      l10n.pricingGitHubSync,
                      plans
                          .map((plan) => _ComparisonValue.support(
                                plan.supportsGithubSync,
                                _formatSupport(plan.supportsGithubSync, l10n),
                                accent: plan.accent,
                              ))
                          .toList(growable: false),
                      p: p,
                    ),
                    _buildComparisonRow(
                      l10n.pricingPrioritySupport,
                      plans
                          .map((plan) => _ComparisonValue.support(
                                plan.supportsPrioritySupport,
                                _formatSupport(
                                  plan.supportsPrioritySupport,
                                  l10n,
                                ),
                                accent: plan.accent,
                              ))
                          .toList(growable: false),
                      p: p,
                    ),
                    _buildComparisonRow(
                      l10n.pricingLifetimeUpdates,
                      plans
                          .map((plan) => _ComparisonValue.support(
                                plan.supportsLifetimeUpdates,
                                _formatSupport(
                                  plan.supportsLifetimeUpdates,
                                  l10n,
                                ),
                                accent: plan.accent,
                              ))
                          .toList(growable: false),
                      p: p,
                      isLast: true,
                    ),
                  ],
                ),
              );

              if (!needsScroll) return tableContent;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: minTableWidth, child: tableContent),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonHeader(
    List<_PlanSpec> plans,
    String currentPlanId,
    _PricingPalette p,
  ) {
    return Container(
      color: p.insetSurface,
      padding: const EdgeInsets.symmetric(vertical: DesignSystem.space3),
      child: Row(
        children: [
          const Expanded(flex: 2, child: SizedBox()),
          for (final plan in plans)
            _ComparisonCell(
              text: plan.title,
              emphasized: plan.id == currentPlanId ||
                  plan.id == _selectedPlanId ||
                  plan.isFeatured,
              accent: plan.id == _selectedPlanId ? plan.accent : null,
              palette: p,
            ),
        ],
      ),
    );
  }

  Widget _buildComparisonRow(
    String label,
    List<_ComparisonValue> values, {
    required _PricingPalette p,
    bool isLast = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        border: Border(
          top: BorderSide(color: p.panelBorder.withValues(alpha: 0.7)),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: DesignSystem.space3),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: DesignSystem.space4),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  fontWeight: DesignSystem.weightMedium,
                  color: p.textPrimary,
                ),
              ),
            ),
          ),
          for (final value in values)
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: DesignSystem.space2),
                child: value.isBoolean
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            value.supported
                                ? Icons.check_circle_rounded
                                : Icons.remove_rounded,
                            size: 16,
                            color: value.supported
                                ? (value.accent ?? p.success)
                                : p.textTertiary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              value.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: DesignSystem.textXs,
                                fontWeight: value.supported
                                    ? DesignSystem.weightMedium
                                    : DesignSystem.weightRegular,
                                color: value.supported
                                    ? p.textPrimary
                                    : p.textTertiary,
                              ),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        value.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: DesignSystem.textSm,
                          fontWeight: value.highlight
                              ? DesignSystem.weightSemibold
                              : DesignSystem.weightMedium,
                          color: value.highlight
                              ? (value.accent ?? p.textPrimary)
                              : p.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFAQ(S l10n, _PricingPalette p) {
    return _buildPanel(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            icon: Icons.chat_bubble_outline_rounded,
            title: l10n.pricingFaq,
            subtitle: l10n.pricingFaqDesc,
            p: p,
          ),
          const SizedBox(height: DesignSystem.space5),
          _FaqItem(
            question: l10n.pricingFaqQ1,
            answer: l10n.pricingFaqA1,
            palette: p,
          ),
          const SizedBox(height: DesignSystem.space3),
          _FaqItem(
            question: l10n.pricingFaqQ2,
            answer: l10n.pricingFaqA2,
            palette: p,
          ),
          const SizedBox(height: DesignSystem.space3),
          _FaqItem(
            question: l10n.pricingFaqQ3,
            answer: l10n.pricingFaqA3,
            palette: p,
          ),
        ],
      ),
    );
  }

  Widget _buildPanel({
    required _PricingPalette p,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(DesignSystem.space5),
    Color? backgroundColor,
    Color? borderColor,
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? p.panel,
        borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
        border: Border.all(color: borderColor ?? p.panelBorder),
        boxShadow: p.isDark ? null : DesignSystem.shadowSm,
      ),
      child: child,
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required String title,
    required String subtitle,
    required _PricingPalette p,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: p.roseSoft,
            borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
          ),
          child: Icon(
            icon,
            color: p.roseAccent,
            size: 20,
          ),
        ),
        const SizedBox(width: DesignSystem.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: DesignSystem.textBase,
                  fontWeight: DesignSystem.weightSemibold,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  color: p.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _handlePurchase(BuildContext context, String plan) async {
    final l10n = S.of(context);
    final p = _PricingPalette.of(context);
    final billingProvider =
        Provider.of<BillingProvider>(context, listen: false);
    final planSpec = _buildPlans(l10n, billingProvider, p).firstWhere(
      (item) => item.id == plan,
      orElse: () => _buildFreePlan(l10n, p),
    );
    debugPrint('[BillingUI] _handlePurchase start: plan=$plan');
    final codeController = TextEditingController();

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final dp = _PricingPalette.of(dialogContext);
        return AlertDialog(
          backgroundColor: dp.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
            side: BorderSide(color: dp.panelBorder),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          title: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: planSpec.accentSoft,
                  borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                ),
                child: Icon(
                  Icons.shopping_bag_outlined,
                  color: planSpec.accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: DesignSystem.space3),
              Expanded(
                child: Text(
                  l10n.pricingConfirmPurchase,
                  style: TextStyle(
                    color: dp.textPrimary,
                    fontWeight: DesignSystem.weightSemibold,
                    fontSize: DesignSystem.textLg,
                  ),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${planSpec.title} · ${planSpec.price}${planSpec.period}',
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      fontWeight: DesignSystem.weightMedium,
                      color: dp.textSecondary,
                      height: 1.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space4),
                  Container(
                    padding: const EdgeInsets.all(DesignSystem.space4),
                    decoration: BoxDecoration(
                      color: dp.insetSurface,
                      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                      border: Border.all(color: dp.panelBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.pricingHaveRedemptionCode,
                          style: TextStyle(
                            fontSize: DesignSystem.textSm,
                            fontWeight: DesignSystem.weightSemibold,
                            color: dp.textPrimary,
                          ),
                        ),
                        const SizedBox(height: DesignSystem.space2),
                        BovaTextField(
                          controller: codeController,
                          label: l10n.pricingRedemptionCode,
                          hint: 'BOVA-XXXX-XXXX-XXXX',
                          prefixIcon: Icons.confirmation_number_outlined,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, null),
              child: Text(
                l10n.cancel,
                style: TextStyle(color: dp.textSecondary),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: codeController,
              builder: (context, value, _) {
                final hasCode = value.text.trim().isNotEmpty;
                return FilledButton(
                  onPressed: () {
                    final code = codeController.text.trim();
                    Navigator.pop(
                      dialogContext,
                      code.isNotEmpty ? 'redeem:$code' : 'pay',
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: dp.roseAccent,
                    foregroundColor: dp.onRoseAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(DesignSystem.radiusMd),
                    ),
                  ),
                  child: Text(
                    hasCode ? l10n.pricingRedeem : l10n.pricingGoPay,
                  ),
                );
              },
            ),
          ],
        );
      },
    );

    codeController.dispose();
    debugPrint('[BillingUI] _handlePurchase dialog result: $result');
    if (result == null) {
      debugPrint('[BillingUI] _handlePurchase cancelled by user');
      return;
    }

    if (result.startsWith('redeem:')) {
      debugPrint('[BillingUI] _handlePurchase entering redeem flow');
      await _redeemCode(result.substring(7));
    } else if (result == 'pay') {
      debugPrint('[BillingUI] _handlePurchase entering payment flow');
      await _startPaymentFlow(plan);
    }
  }

  Future<void> _redeemCode(String code) async {
    final l10n = S.of(context);
    _showBlockingLoading();

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final result = await authProvider.redeemCode(code);

      _dismissBlockingLoading();

      if (result['success'] == true) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            final dp = _PricingPalette.of(dialogContext);
            return AlertDialog(
              backgroundColor: dp.panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                side: BorderSide(color: dp.panelBorder),
              ),
              title: Text(
                l10n.pricingRedeemSuccess,
                style: TextStyle(
                  color: dp.textPrimary,
                  fontWeight: DesignSystem.weightSemibold,
                ),
              ),
              content: Text(
                result['message'] ?? l10n.pricingAccountUpdated,
                style: TextStyle(
                  color: dp.textSecondary,
                  height: 1.5,
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  style: FilledButton.styleFrom(
                    backgroundColor: dp.roseAccent,
                    foregroundColor: dp.onRoseAccent,
                  ),
                  child: Text(l10n.pricingOk),
                ),
              ],
            );
          },
        );
        if (mounted) Navigator.pop(context);
      } else {
        if (!mounted) return;
        _showErrorSnackBar(result['message'] ?? l10n.pricingRedeemFailed);
      }
    } catch (error) {
      _dismissBlockingLoading();
      if (!mounted) return;
      _showErrorSnackBar(l10n.pricingRedeemError(error.toString()));
    }
  }

  Future<void> _startPaymentFlow(String planId) async {
    final l10n = S.of(context);
    final billingPlan = BillingPlan.tryParse(planId);
    debugPrint(
      '[BillingUI] _startPaymentFlow start: planId=$planId parsedPlan=${billingPlan?.id} apiBaseUrl=${EnvConfig.apiBaseUrl}',
    );
    if (billingPlan == null || billingPlan == BillingPlan.free) {
      _showErrorSnackBar(l10n.pricingRedeemFailed);
      return;
    }

    final billingProvider =
        Provider.of<BillingProvider>(context, listen: false);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final supabase = Supabase.instance.client;
    final accessToken = supabase.auth.currentSession?.accessToken;
    debugPrint(
      '[BillingUI] session state before createOrder: hasSession=${supabase.auth.currentSession != null} userId=${supabase.auth.currentUser?.id} authState=${authProvider.state.name} accessToken=$accessToken',
    );

    _showBlockingLoading();

    try {
      final order = await billingProvider.createOrder(plan: billingPlan);
      debugPrint(
        '[BillingUI] createOrder success: orderId=${order.id} paymentUrlHost=${Uri.tryParse(order.paymentUrl)?.host} qrCodeUrlHost=${Uri.tryParse(order.qrCodeUrl ?? '')?.host}',
      );

      _dismissBlockingLoading();

      final paymentSheetCompleted = await _showPaymentCheckoutDialog(order);
      debugPrint(
        '[BillingUI] payment checkout dialog completed: completed=$paymentSheetCompleted orderId=${order.id}',
      );
      if (!paymentSheetCompleted) {
        billingProvider.clearState();
        debugPrint('[BillingUI] payment checkout dialog cancelled by user');
        return;
      }

      debugPrint('[BillingUI] waitForPayment start: orderId=${order.id}');
      _showBlockingLoading(message: l10n.pricingWaitingForConfirmation);

      final status = await billingProvider.waitForPayment(orderId: order.id);
      debugPrint(
        '[BillingUI] waitForPayment completed: orderId=${order.id} state=${status.state.name} isPaid=${status.isPaid} message=${status.message}',
      );

      _dismissBlockingLoading();

      if (status.isPaid) {
        await authProvider.refreshUser();
        billingProvider.clearState();
        if (!mounted) return;
        await _showPaymentStatusDialog(
          title: l10n.pricingPaymentSuccessTitle,
          message: status.message?.trim().isNotEmpty == true
              ? status.message!
              : l10n.pricingPaymentSuccessMessage,
          confirmText: l10n.pricingViewAccount,
          onConfirm: _openAccountCenter,
        );
        return;
      }

      if (!mounted) return;
      switch (status.state) {
        case PaymentOrderState.pending:
        case PaymentOrderState.unknown:
          await _showPaymentStatusDialog(
            title: l10n.pricingPaymentPendingTitle,
            message: status.message?.trim().isNotEmpty == true
                ? status.message!
                : l10n.pricingPaymentPendingMessage,
            confirmText: l10n.pricingViewAccount,
            onConfirm: _openAccountCenter,
          );
          break;
        case PaymentOrderState.failed:
          await _showPaymentStatusDialog(
            title: l10n.pricingPaymentFailedTitle,
            message: status.message?.trim().isNotEmpty == true
                ? status.message!
                : l10n.pricingPaymentFailedMessage,
            confirmText: l10n.pricingReopenPayment,
            onConfirm: () => _showPaymentCheckoutDialog(order),
          );
          break;
        case PaymentOrderState.cancelled:
          await _showPaymentStatusDialog(
            title: l10n.pricingPaymentCancelledTitle,
            message: status.message?.trim().isNotEmpty == true
                ? status.message!
                : l10n.pricingPaymentCancelledMessage,
            confirmText: l10n.pricingReopenPayment,
            onConfirm: () => _showPaymentCheckoutDialog(order),
          );
          break;
        case PaymentOrderState.expired:
          await _showPaymentStatusDialog(
            title: l10n.pricingPaymentExpiredTitle,
            message: status.message?.trim().isNotEmpty == true
                ? status.message!
                : l10n.pricingPaymentExpiredMessage,
            confirmText: l10n.pricingAcknowledge,
          );
          break;
        case PaymentOrderState.paid:
          break;
      }

      billingProvider.clearState();
      debugPrint(
        '[BillingUI] payment flow finished with non-paid state, provider state cleared',
      );
    } catch (error) {
      _dismissBlockingLoading();
      billingProvider.clearState();
      debugPrint('[BillingUI] payment flow exception: $error');
      if (!mounted) return;
      await _showPaymentStatusDialog(
        title: l10n.pricingPaymentFlowFailedTitle,
        message: l10n.pricingPaymentFlowFailedMessage(error.toString()),
        confirmText: l10n.pricingAcknowledge,
      );
    }
  }

  String _currentPlanId(dynamic user) {
    if (user == null) return 'free';
    final accountType = user.accountType;
    if ('$accountType'.contains('lifetime')) return 'lifetime';
    if ('$accountType'.contains('pro')) return 'pro_monthly';
    return 'free';
  }

  void _showBlockingLoading({String? message}) {
    final l10n = S.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final dp = _PricingPalette.of(dialogContext);
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: dp.panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
              side: BorderSide(color: dp.panelBorder),
            ),
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: dp.roseAccent,
                  ),
                ),
                const SizedBox(width: DesignSystem.space4),
                Flexible(
                  child: Text(
                    message ?? l10n.pricingProcessing,
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      color: dp.textPrimary,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _dismissBlockingLoading() {
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  Future<void> _showPaymentStatusDialog({
    required String title,
    required String message,
    required String confirmText,
    Future<void> Function()? onConfirm,
  }) async {
    if (!mounted) return;
    final l10n = S.of(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final dp = _PricingPalette.of(dialogContext);
        return AlertDialog(
          backgroundColor: dp.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
            side: BorderSide(color: dp.panelBorder),
          ),
          title: Text(
            title,
            style: TextStyle(
              color: dp.textPrimary,
              fontWeight: DesignSystem.weightSemibold,
            ),
          ),
          content: Text(
            message,
            style: TextStyle(
              color: dp.textSecondary,
              height: 1.5,
            ),
          ),
          actions: [
            if (onConfirm != null)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  l10n.pricingClose,
                  style: TextStyle(color: dp.textSecondary),
                ),
              ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(dialogContext);
                if (onConfirm != null) {
                  await onConfirm();
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: dp.roseAccent,
                foregroundColor: dp.onRoseAccent,
              ),
              child: Text(confirmText),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openAccountCenter() async {
    if (!mounted) return;
    await Navigator.of(context).pushNamed('/account');
  }

  Future<bool> _showPaymentCheckoutDialog(PaymentOrder order) async {
    if (!mounted) return false;

    final l10n = S.of(context);
    final paymentUrl = order.paymentUrl.trim();
    debugPrint(
      '[BillingUI] _showPaymentCheckoutDialog: orderId=${order.id} paymentUrl=$paymentUrl',
    );

    final initialUri = Uri.tryParse(paymentUrl);
    if (initialUri == null ||
        !(initialUri.scheme == 'http' || initialUri.scheme == 'https')) {
      debugPrint(
        '[BillingUI] _showPaymentCheckoutDialog invalid payment url: $paymentUrl',
      );
      return await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) {
              final dp = _PricingPalette.of(dialogContext);
              return AlertDialog(
                backgroundColor: dp.panel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                  side: BorderSide(color: dp.panelBorder),
                ),
                title: Text(
                  l10n.pricingCheckoutUnavailableTitle,
                  style: TextStyle(color: dp.textPrimary),
                ),
                content: SelectableText(
                  paymentUrl.isEmpty
                      ? l10n.pricingCheckoutUnavailableMessage
                      : paymentUrl,
                  style: TextStyle(color: dp.textSecondary, height: 1.5),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(l10n.cancel),
                  ),
                ],
              );
            },
          ) ??
          false;
    }

    final supportsEmbeddedWebView =
        !kIsWeb && (Platform.isMacOS || Platform.isAndroid || Platform.isIOS);

    WebViewController? controller;
    if (supportsEmbeddedWebView) {
      try {
        controller = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setNavigationDelegate(
            NavigationDelegate(
              onNavigationRequest: (request) {
                final uri = Uri.tryParse(request.url);
                final isHttp = uri != null &&
                    (uri.scheme == 'http' || uri.scheme == 'https');
                debugPrint(
                  '[BillingUI] payment webview navigate: ${request.url} isMainFrame=${request.isMainFrame}',
                );
                if (isHttp) {
                  return NavigationDecision.navigate;
                }
                if (uri != null &&
                    const {
                      'weixin',
                      'alipays',
                      'alipay',
                      'upwrp',
                      'wtloginmqq',
                    }.contains(uri.scheme.toLowerCase())) {
                  unawaited(
                    launchUrl(uri, mode: LaunchMode.externalApplication),
                  );
                }
                return NavigationDecision.prevent;
              },
              onWebResourceError: (error) {
                debugPrint(
                  '[BillingUI] payment webview error: code=${error.errorCode} type=${error.errorType} desc=${error.description}',
                );
              },
            ),
          )
          ..loadRequest(initialUri);
      } catch (e) {
        debugPrint(
          '[BillingUI] WebViewController unavailable, fallback to external browser: $e',
        );
        controller = null;
      }
    }

    if (controller == null) {
      unawaited(launchUrl(initialUri, mode: LaunchMode.externalApplication));
    }

    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) {
            final dp = _PricingPalette.of(dialogContext);
            final screenSize = MediaQuery.sizeOf(dialogContext);
            final dialogWidth =
                screenSize.width >= 980 ? 860.0 : screenSize.width - 48;
            final dialogHeight =
                screenSize.height >= 900 ? 760.0 : screenSize.height - 96;

            return AlertDialog(
              backgroundColor: dp.panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                side: BorderSide(color: dp.panelBorder),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
              actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              title: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: dp.roseSoft,
                      borderRadius:
                          BorderRadius.circular(DesignSystem.radiusLg),
                    ),
                    child: Icon(
                      Icons.account_balance_wallet_rounded,
                      color: dp.roseAccent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Text(
                      l10n.pricingCheckoutTitle,
                      style: TextStyle(
                        color: dp.textPrimary,
                        fontWeight: DesignSystem.weightSemibold,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: dialogWidth,
                height: dialogHeight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.pricingCheckoutInstruction,
                      style: TextStyle(
                        color: dp.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    if (controller != null)
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius:
                                BorderRadius.circular(DesignSystem.radiusLg),
                            border: Border.all(color: dp.panelBorder),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: WebViewWidget(controller: controller),
                        ),
                      )
                    else
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(DesignSystem.space5),
                          decoration: BoxDecoration(
                            color: dp.insetSurface,
                            borderRadius:
                                BorderRadius.circular(DesignSystem.radiusLg),
                            border: Border.all(color: dp.panelBorder),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.open_in_browser_rounded,
                                size: 44,
                                color: dp.roseAccent,
                              ),
                              const SizedBox(height: DesignSystem.space3),
                              Text(
                                '已在系统浏览器中打开收银台页面，请完成支付后点击下方「我已完成支付」。',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: dp.textPrimary,
                                  fontSize: DesignSystem.textSm,
                                  height: 1.5,
                                ),
                              ),
                              const SizedBox(height: DesignSystem.space4),
                              OutlinedButton.icon(
                                onPressed: () => unawaited(
                                  launchUrl(
                                    initialUri,
                                    mode: LaunchMode.externalApplication,
                                  ),
                                ),
                                icon: const Icon(Icons.launch_rounded, size: 18),
                                label: const Text('重新在浏览器中打开'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: DesignSystem.space4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(DesignSystem.space4),
                      decoration: BoxDecoration(
                        color: dp.insetSurface,
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusLg),
                        border: Border.all(color: dp.panelBorder),
                      ),
                      child: Wrap(
                        spacing: DesignSystem.space5,
                        runSpacing: DesignSystem.space2,
                        children: [
                          Text(
                            l10n.pricingOrderId(order.id),
                            style: TextStyle(
                              color: dp.textPrimary,
                              fontWeight: DesignSystem.weightMedium,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            l10n.pricingAmountValue(
                              order.amountCny.toStringAsFixed(2),
                            ),
                            style: TextStyle(
                              color: dp.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (order.expiresAt != null)
                            Text(
                              l10n.pricingExpiresAtValue(
                                order.expiresAt!.toLocal().toString(),
                              ),
                              style: TextStyle(
                                color: dp.textSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (controller != null)
                  TextButton.icon(
                    onPressed: () => unawaited(
                      launchUrl(
                        initialUri,
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('浏览器打开'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(
                    l10n.cancel,
                    style: TextStyle(color: dp.textSecondary),
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: dp.roseAccent,
                    foregroundColor: dp.onRoseAccent,
                  ),
                  child: Text(l10n.pricingPaymentCompleted),
                ),
              ],
            );
          },
        ) ??
        false;
  }

  String _formatPrice(double priceCny) {
    if (priceCny == priceCny.roundToDouble()) {
      return '¥${priceCny.toStringAsFixed(0)}';
    }
    return '¥${priceCny.toStringAsFixed(1)}';
  }

  String _displayPeriod(PricingConfig config, S l10n) {
    switch (config.billingPeriod.trim()) {
      case 'month':
        return l10n.pricingPlanProPeriod;
      case 'year':
        return l10n.pricingPeriodYear;
      case 'lifetime':
      case 'one_time':
        return l10n.pricingPlanLifetimePeriod;
      default:
        return config.isLifetime
            ? l10n.pricingPlanLifetimePeriod
            : l10n.pricingPlanProPeriod;
    }
  }

  String _badgeForPlanId(String? planId, String fallbackBadge, S l10n) {
    switch (planId) {
      case 'pro_monthly':
        return l10n.pricingBadgeMostPopular;
      case 'pro_yearly':
        return l10n.pricingBadgeBestForTeams;
      case 'lifetime':
        return l10n.pricingBadgeBestValue;
      default:
        return fallbackBadge;
    }
  }

  String _formatLimit(int? value, S l10n) {
    if (value == null || value == 0) {
      return '—';
    }
    if (value < 0) {
      return l10n.pricingUnlimited;
    }
    return '$value';
  }

  String _formatStorage(int? storageQuotaMb) {
    if (storageQuotaMb == null || storageQuotaMb <= 0) {
      return '—';
    }
    if (storageQuotaMb >= 1024) {
      final storageGb = storageQuotaMb / 1024;
      if (storageGb == storageGb.roundToDouble()) {
        return '${storageGb.toStringAsFixed(0)} GB';
      }
      return '${storageGb.toStringAsFixed(1)} GB';
    }
    return '$storageQuotaMb MB';
  }

  String _formatSupport(bool enabled, S l10n) {
    return enabled ? l10n.pricingIncluded : l10n.pricingUnsupported;
  }
}

// ─── Theme-aware pricing palette ────────────────────────────────────

class _PricingPalette {
  const _PricingPalette({
    required this.isDark,
    required this.canvas,
    required this.panel,
    required this.insetSurface,
    required this.panelBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.roseAccent,
    required this.onRoseAccent,
    required this.roseSoft,
    required this.goldAccent,
    required this.onGoldAccent,
    required this.goldSoft,
    required this.neutralSoft,
    required this.success,
  });

  final bool isDark;
  final Color canvas;
  final Color panel;
  final Color insetSurface;
  final Color panelBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color roseAccent;
  final Color onRoseAccent;
  final Color roseSoft;
  final Color goldAccent;
  final Color onGoldAccent;
  final Color goldSoft;
  final Color neutralSoft;
  final Color success;

  factory _PricingPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final panel = theme.cardTheme.color ?? scheme.surfaceContainerHighest;

    final cardShape = theme.cardTheme.shape;
    final themeSide = cardShape is RoundedRectangleBorder &&
            cardShape.side != BorderSide.none
        ? cardShape.side
        : null;

    final panelBorder = themeSide?.color ??
        scheme.outlineVariant.withValues(alpha: isDark ? 0.7 : 0.55);

    final insetSurface = isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.04), panel)
        : Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.03), panel);

    final goldAccent =
        isDark ? DesignSystem.accent400 : DesignSystem.accent700;

    return _PricingPalette(
      isDark: isDark,
      canvas: scheme.surface,
      panel: panel,
      insetSurface: insetSurface,
      panelBorder: panelBorder,
      textPrimary: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
      textTertiary: scheme.onSurface.withValues(alpha: 0.48),
      roseAccent: scheme.primary,
      onRoseAccent: scheme.onPrimary,
      roseSoft: scheme.primary.withValues(alpha: isDark ? 0.16 : 0.11),
      goldAccent: goldAccent,
      onGoldAccent: isDark ? const Color(0xFF14110B) : Colors.white,
      goldSoft: DesignSystem.accent500.withValues(alpha: isDark ? 0.16 : 0.13),
      neutralSoft: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.06),
      success: isDark ? const Color(0xFF34D399) : DesignSystem.success,
    );
  }
}

// ─── Interactive plan selector pill ─────────────────────────────────

class _PlanSelectorPill extends StatefulWidget {
  const _PlanSelectorPill({
    required this.label,
    required this.price,
    required this.isSelected,
    required this.accent,
    required this.onAccent,
    required this.palette,
    required this.duration,
    required this.onTap,
  });

  final String label;
  final String price;
  final bool isSelected;
  final Color accent;
  final Color onAccent;
  final _PricingPalette palette;
  final Duration duration;
  final VoidCallback onTap;

  @override
  State<_PlanSelectorPill> createState() => _PlanSelectorPillState();
}

class _PlanSelectorPillState extends State<_PlanSelectorPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Semantics(
      button: true,
      selected: widget.isSelected,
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
          child: AnimatedContainer(
            duration: widget.duration,
            curve: DesignSystem.easeOutQuart,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: widget.isSelected
                  ? widget.accent
                  : (_hovered ? p.insetSurface : Colors.transparent),
              borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              border: Border.all(
                color: _focused ? widget.accent : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: DesignSystem.textSm,
                    fontWeight: widget.isSelected
                        ? DesignSystem.weightSemibold
                        : DesignSystem.weightMedium,
                    color: widget.isSelected
                        ? widget.onAccent
                        : p.textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  widget.price,
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    fontWeight: DesignSystem.weightSemibold,
                    color: widget.isSelected
                        ? widget.onAccent.withValues(alpha: 0.88)
                        : p.textTertiary,
                    fontFeatures: const [FontFeature.tabularFigures()],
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

// ─── Interactive tier comparison card ───────────────────────────────

class _PricingTierCard extends StatefulWidget {
  const _PricingTierCard({
    required this.plan,
    required this.isCurrentPlan,
    required this.isSelected,
    required this.l10n,
    required this.palette,
    required this.stretchHeight,
    required this.onSelect,
    required this.onPurchase,
  });

  final _PlanSpec plan;
  final bool isCurrentPlan;
  final bool isSelected;
  final S l10n;
  final _PricingPalette palette;
  final bool stretchHeight;
  final VoidCallback onSelect;
  final VoidCallback onPurchase;

  @override
  State<_PricingTierCard> createState() => _PricingTierCardState();
}

class _PricingTierCardState extends State<_PricingTierCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final p = widget.palette;
    final duration = DesignSystem.motion(context);
    final buttonEnabled = !widget.isCurrentPlan && plan.id != 'free';
    final effectiveAccent = plan.id == 'free' ? p.roseAccent : plan.accent;

    final cardTint = plan.isFeatured
        ? Color.alphaBlend(
            p.roseAccent.withValues(alpha: p.isDark ? 0.08 : 0.035),
            p.panel,
          )
        : plan.isGold
            ? Color.alphaBlend(
                p.goldAccent.withValues(alpha: p.isDark ? 0.08 : 0.045),
                p.panel,
              )
            : p.panel;

    final borderColor = _focused || widget.isSelected
        ? effectiveAccent.withValues(alpha: p.isDark ? 0.85 : 0.75)
        : _hovered
            ? effectiveAccent.withValues(alpha: p.isDark ? 0.45 : 0.38)
            : plan.isFeatured
                ? p.roseAccent.withValues(alpha: p.isDark ? 0.32 : 0.28)
                : plan.isGold
                    ? p.goldAccent.withValues(alpha: p.isDark ? 0.28 : 0.25)
                    : p.panelBorder;

    final borderWidth = _focused || widget.isSelected ? 1.5 : 1.0;

    final shadows = <BoxShadow>[
      if (widget.isSelected)
        BoxShadow(
          color: effectiveAccent.withValues(alpha: p.isDark ? 0.18 : 0.12),
          blurRadius: 18,
          offset: const Offset(0, 8),
        )
      else if (!p.isDark)
        ...DesignSystem.shadowSm,
    ];

    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hovered = v),
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onSelect();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onSelect,
        child: AnimatedContainer(
          duration: duration,
          curve: DesignSystem.easeOutQuart,
          padding: const EdgeInsets.all(DesignSystem.space5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cardTint, p.panel],
            ),
            border: Border.all(color: borderColor, width: borderWidth),
            boxShadow: shadows.isEmpty ? null : shadows,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: plan.accentSoft,
                      borderRadius:
                          BorderRadius.circular(DesignSystem.radiusLg),
                      border: Border.all(
                        color: plan.accent.withValues(
                          alpha: p.isDark ? 0.25 : 0.15,
                        ),
                      ),
                    ),
                    child: Icon(plan.icon, size: 21, color: plan.accent),
                  ),
                  const SizedBox(width: DesignSystem.space3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: DesignSystem.space2,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              plan.title,
                              style: TextStyle(
                                fontSize: DesignSystem.textLg,
                                fontWeight: DesignSystem.weightSemibold,
                                color: p.textPrimary,
                              ),
                            ),
                            if (plan.isFeatured)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: p.roseAccent,
                                  borderRadius: BorderRadius.circular(
                                    DesignSystem.radiusFull,
                                  ),
                                ),
                                child: Text(
                                  widget.l10n.pricingRecommended,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: DesignSystem.weightSemibold,
                                    color: p.onRoseAccent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: DesignSystem.space2,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: plan.accentSoft,
                            borderRadius: BorderRadius.circular(
                              DesignSystem.radiusFull,
                            ),
                          ),
                          child: Text(
                            plan.badge,
                            style: TextStyle(
                              fontSize: DesignSystem.textXs,
                              fontWeight: DesignSystem.weightSemibold,
                              color: plan.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DesignSystem.space5),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    plan.price,
                    style: TextStyle(
                      fontFamily: DesignSystem.displayFontFamily,
                      fontSize: 38,
                      fontWeight: DesignSystem.weightBold,
                      color: plan.id == 'free' ? p.textPrimary : plan.accent,
                      letterSpacing: -0.8,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: DesignSystem.space2),
                  Flexible(
                    child: Text(
                      plan.period,
                      style: TextStyle(
                        fontSize: DesignSystem.textSm,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DesignSystem.space3),
              Text(
                plan.description,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  color: p.textSecondary,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              Divider(height: 1, color: p.panelBorder.withValues(alpha: 0.7)),
              const SizedBox(height: DesignSystem.space4),
              ...plan.features.map(
                (feature) => Padding(
                  padding: const EdgeInsets.only(bottom: DesignSystem.space3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        margin: const EdgeInsets.only(top: 1),
                        decoration: BoxDecoration(
                          color: plan.accentSoft,
                          borderRadius:
                              BorderRadius.circular(DesignSystem.radiusFull),
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: plan.accent,
                        ),
                      ),
                      const SizedBox(width: DesignSystem.space3),
                      Expanded(
                        child: Text(
                          feature,
                          style: TextStyle(
                            fontSize: DesignSystem.textSm,
                            color: p.textPrimary.withValues(alpha: 0.9),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.stretchHeight) const Spacer(),
              const SizedBox(height: DesignSystem.space3),
              if (plan.isGold && buttonEnabled)
                _GoldActionButton(
                  text: plan.cta,
                  icon: plan.icon,
                  background: p.goldAccent,
                  foreground: p.onGoldAccent,
                  onPressed: widget.onPurchase,
                )
              else
                BovaButton(
                  text: widget.isCurrentPlan
                      ? widget.l10n.pricingCurrentPlan
                      : plan.cta,
                  icon: widget.isCurrentPlan ? Icons.check_rounded : plan.icon,
                  onPressed: buttonEnabled ? widget.onPurchase : null,
                  style: plan.isFeatured
                      ? BovaButtonStyle.primary
                      : BovaButtonStyle.secondary,
                  isFullWidth: true,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoldActionButton extends StatefulWidget {
  const _GoldActionButton({
    required this.text,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String text;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onPressed;

  @override
  State<_GoldActionButton> createState() => _GoldActionButtonState();
}

class _GoldActionButtonState extends State<_GoldActionButton> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<WidgetState>>(
      valueListenable: _states,
      builder: (context, states, child) => AnimatedScale(
        duration: DesignSystem.motion(context),
        curve: DesignSystem.easeOutQuart,
        scale: states.contains(WidgetState.pressed) ? 0.975 : 1.0,
        child: child,
      ),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          statesController: _states,
          onPressed: widget.onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: widget.background,
            foregroundColor: widget.foreground,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            textStyle: DesignSystem.buttonText(FontWeight.w600)
                .copyWith(fontSize: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.text,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.label,
    required this.value,
    required this.palette,
  });

  final String label;
  final String value;
  final _PricingPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 144),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: DesignSystem.space3,
      ),
      decoration: BoxDecoration(
        color: palette.isDark
            ? Colors.white.withValues(alpha: 0.05)
            : palette.panel.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(color: palette.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              color: palette.textTertiary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightSemibold,
              color: palette.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ComparisonValue {
  const _ComparisonValue._({
    required this.label,
    required this.isBoolean,
    required this.supported,
    required this.highlight,
    this.accent,
  });

  factory _ComparisonValue.text(
    String label, {
    bool highlight = false,
    Color? accent,
  }) =>
      _ComparisonValue._(
        label: label,
        isBoolean: false,
        supported: false,
        highlight: highlight,
        accent: accent,
      );

  factory _ComparisonValue.support(
    bool supported,
    String label, {
    Color? accent,
  }) =>
      _ComparisonValue._(
        label: label,
        isBoolean: true,
        supported: supported,
        highlight: false,
        accent: accent,
      );

  final String label;
  final bool isBoolean;
  final bool supported;
  final bool highlight;
  final Color? accent;
}

class _ComparisonCell extends StatelessWidget {
  const _ComparisonCell({
    required this.text,
    required this.palette,
    this.emphasized = false,
    this.accent,
  });

  final String text;
  final _PricingPalette palette;
  final bool emphasized;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: DesignSystem.space2),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: DesignSystem.textSm,
            fontWeight: emphasized
                ? DesignSystem.weightSemibold
                : DesignSystem.weightMedium,
            color: accent ??
                (emphasized ? palette.textPrimary : palette.textSecondary),
          ),
        ),
      ),
    );
  }
}

class _FaqItem extends StatelessWidget {
  const _FaqItem({
    required this.question,
    required this.answer,
    required this.palette,
  });

  final String question;
  final String answer;
  final _PricingPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DesignSystem.space4),
      decoration: BoxDecoration(
        color: palette.insetSurface,
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(color: palette.panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            question,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightSemibold,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: DesignSystem.space2),
          Text(
            answer,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              color: palette.textSecondary,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanSpec {
  const _PlanSpec({
    required this.id,
    required this.title,
    required this.price,
    required this.period,
    required this.badge,
    required this.icon,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.description,
    required this.cta,
    required this.features,
    this.isFeatured = false,
    this.isGold = false,
    this.priceValue,
    this.maxServers,
    this.maxDevices,
    this.storageQuotaMb,
    this.supportsGithubSync = false,
    this.supportsPrioritySupport = false,
    this.supportsLifetimeUpdates = false,
  });

  final String id;
  final String title;
  final String price;
  final String period;
  final String badge;
  final IconData icon;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final String description;
  final String cta;
  final List<String> features;
  final bool isFeatured;
  final bool isGold;
  final double? priceValue;
  final int? maxServers;
  final int? maxDevices;
  final int? storageQuotaMb;
  final bool supportsGithubSync;
  final bool supportsPrioritySupport;
  final bool supportsLifetimeUpdates;
}
