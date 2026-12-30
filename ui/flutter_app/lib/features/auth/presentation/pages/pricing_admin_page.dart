import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/design_system.dart';
import '../../../../features/billing/domain/entities/pricing_config.dart';
import '../../../../features/billing/presentation/providers/billing_provider.dart';
import '../../../../l10n/generated/app_localizations.dart';

class PricingAdminPage extends StatefulWidget {
  const PricingAdminPage({super.key});

  @override
  State<PricingAdminPage> createState() => _PricingAdminPageState();
}

class _PricingAdminPageState extends State<PricingAdminPage> {
  String _filter = 'all';
  bool _hasRequested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadPricingConfigs(force: true);
    });
  }

  Future<void> _loadPricingConfigs({bool force = false}) async {
    final billingProvider = context.read<BillingProvider>();
    if (!force && (billingProvider.isLoadingPricingConfigs || _hasRequested)) {
      return;
    }

    _hasRequested = true;
    try {
      await billingProvider.loadPricingConfigs(includeInactive: true);
    } catch (error) {
      if (!mounted) return;
      _showError(S.of(context).pricingAdminLoadFailed(error.toString()));
    }
  }

  void _showError(String message) {
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(color: scheme.onError)),
        backgroundColor: scheme.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.white)),
        backgroundColor: DesignSystem.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<PricingConfig> _filterConfigs(List<PricingConfig> configs) {
    final sorted = [...configs]
      ..sort((a, b) {
        final orderCompare = a.sortOrder.compareTo(b.sortOrder);
        if (orderCompare != 0) return orderCompare;
        return a.planId.compareTo(b.planId);
      });

    switch (_filter) {
      case 'active':
        return sorted.where((item) => item.isActive).toList(growable: false);
      case 'inactive':
        return sorted.where((item) => !item.isActive).toList(growable: false);
      default:
        return sorted;
    }
  }

  String _formatPrice(double price) {
    if (price == price.roundToDouble()) {
      return '¥${price.toStringAsFixed(0)}';
    }
    return '¥${price.toStringAsFixed(1)}';
  }

  String _formatStorage(int storageQuotaMb) {
    if (storageQuotaMb <= 0) {
      return '—';
    }
    if (storageQuotaMb >= 1024) {
      final gb = storageQuotaMb / 1024;
      if (gb == gb.roundToDouble()) {
        return '${gb.toStringAsFixed(0)} GB';
      }
      return '${gb.toStringAsFixed(1)} GB';
    }
    return '$storageQuotaMb MB';
  }

  String _formatPeriod(PricingConfig config) {
    final l10n = S.of(context);
    switch (config.billingPeriod.trim()) {
      case 'month':
      case 'monthly':
        return l10n.pricingAdminPeriodMonth;
      case 'year':
      case 'yearly':
        return l10n.pricingAdminPeriodYear;
      case 'lifetime':
      case 'one_time':
        return l10n.pricingAdminPeriodOneTime;
      default:
        return config.billingPeriod;
    }
  }

  String _formatLimit(int limit) {
    if (limit < 0) {
      return S.of(context).pricingUnlimited;
    }
    return '$limit';
  }

  Color _planColor(PricingConfig config, _AdminPalette p) {
    if (config.planId == 'lifetime') {
      return p.goldAccent;
    }
    if (config.isActive) {
      return p.accent;
    }
    return p.textTertiary;
  }

  Future<void> _showEditDialog(PricingConfig config) async {
    final updated = await showDialog<PricingConfig>(
      context: context,
      builder: (_) => _PricingConfigEditorDialog(config: config),
    );

    if (updated == null || !mounted) {
      return;
    }

    final billingProvider = context.read<BillingProvider>();
    final l10n = S.of(context);
    try {
      await billingProvider.updatePricingConfig(config: updated);
      if (!mounted) return;
      _showSuccess(l10n.pricingAdminUpdateSuccess(updated.displayName));
    } catch (error) {
      if (!mounted) return;
      _showError(l10n.pricingAdminUpdateFailed(error.toString()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final billingProvider = context.watch<BillingProvider>();
    final configs = _filterConfigs(billingProvider.pricingConfigs);
    final l10n = S.of(context);
    final p = _AdminPalette.of(context);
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
          l10n.pricingAdminTitle,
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
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: DesignSystem.space3),
            child: _AdminActionIconButton(
              icon: Icons.refresh_rounded,
              tooltip: l10n.pricingAdminRefreshTooltip,
              palette: p,
              isLoading: billingProvider.isLoadingPricingConfigs,
              onPressed: billingProvider.isLoadingPricingConfigs
                  ? null
                  : () => _loadPricingConfigs(force: true),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadPricingConfigs(force: true),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            DesignSystem.space2,
            horizontalPadding,
            DesignSystem.space10,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHero(billingProvider, p),
                  const SizedBox(height: DesignSystem.space5),
                  _buildFilterBar(p),
                  const SizedBox(height: DesignSystem.space4),
                  if (billingProvider.isLoadingPricingConfigs &&
                      billingProvider.pricingConfigs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 80),
                      child: Center(
                        child: CircularProgressIndicator(color: p.accent),
                      ),
                    )
                  else if (configs.isEmpty)
                    _buildEmptyState(p)
                  else
                    ...configs.map(
                      (config) => Padding(
                        padding:
                            const EdgeInsets.only(bottom: DesignSystem.space3),
                        child: _PricingConfigCard(
                          config: config,
                          accent: _planColor(config, p),
                          palette: p,
                          priceText: _formatPrice(config.priceCny),
                          periodText: _formatPeriod(config),
                          serversText: _formatLimit(config.maxServers),
                          devicesText: _formatLimit(config.maxDevices),
                          storageText: _formatStorage(config.storageQuotaMb),
                          isUpdating: billingProvider.isUpdatingPricingConfig,
                          onEdit: () => _showEditDialog(config),
                        ),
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

  Widget _buildHero(BillingProvider billingProvider, _AdminPalette p) {
    final totalPlans = billingProvider.pricingConfigs.length;
    final activePlans =
        billingProvider.pricingConfigs.where((item) => item.isActive).length;
    final highestPrice = billingProvider.pricingConfigs.isEmpty
        ? '—'
        : _formatPrice(
            billingProvider.pricingConfigs
                .map((item) => item.priceCny)
                .reduce((a, b) => a > b ? a : b),
          );
    final l10n = S.of(context);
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
                    Color.alphaBlend(p.accent.withValues(alpha: 0.08), p.panel),
                    Color.alphaBlend(
                      p.goldAccent.withValues(alpha: 0.05),
                      p.panel,
                    ),
                  ]
                : [
                    p.panel,
                    Color.alphaBlend(
                      p.accentSoft.withValues(alpha: 0.55),
                      p.panel,
                    ),
                    Color.alphaBlend(
                      p.goldSoft.withValues(alpha: 0.35),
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
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  border: Border.all(
                    color: p.accent.withValues(alpha: p.isDark ? 0.3 : 0.2),
                  ),
                ),
                child: Text(
                  l10n.pricingAdminWorkspace,
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    fontWeight: DesignSystem.weightSemibold,
                    color: p.accent,
                  ),
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              Text(
                l10n.pricingAdminHeadline,
                style: TextStyle(
                  fontFamily: DesignSystem.displayFontFamily,
                  fontSize: isCompact ? 24 : 30,
                  fontWeight: DesignSystem.weightBold,
                  color: p.textPrimary,
                  letterSpacing: -0.35,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: DesignSystem.space2),
              Text(
                l10n.pricingAdminDescription,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  color: p.textSecondary,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: DesignSystem.space5),
              Wrap(
                spacing: DesignSystem.space3,
                runSpacing: DesignSystem.space3,
                children: [
                  _StatChip(
                    label: l10n.pricingAdminStatTotalPlans,
                    value: '$totalPlans',
                    palette: p,
                  ),
                  _StatChip(
                    label: l10n.pricingAdminStatActivePlans,
                    value: '$activePlans',
                    palette: p,
                  ),
                  _StatChip(
                    label: l10n.pricingAdminStatHighestPrice,
                    value: highestPrice,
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

  Widget _buildFilterBar(_AdminPalette p) {
    final l10n = S.of(context);
    final filters = <String, String>{
      'all': l10n.pricingAdminFilterAll,
      'active': l10n.pricingAdminFilterActive,
      'inactive': l10n.pricingAdminFilterInactive,
    };

    return _buildPanel(
      p: p,
      padding: const EdgeInsets.all(DesignSystem.space3),
      child: Wrap(
        spacing: DesignSystem.space2,
        runSpacing: DesignSystem.space2,
        children: filters.entries.map((entry) {
          final isActive = _filter == entry.key;
          return _FilterPill(
            label: entry.value,
            selected: isActive,
            palette: p,
            onTap: () => setState(() => _filter = entry.key),
          );
        }).toList(growable: false),
      ),
    );
  }

  Widget _buildEmptyState(_AdminPalette p) {
    final l10n = S.of(context);

    return _buildPanel(
      p: p,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 56),
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
              ),
              child: Icon(
                Icons.sell_outlined,
                color: p.accent,
                size: 28,
              ),
            ),
            const SizedBox(height: DesignSystem.space4),
            Text(
              l10n.pricingAdminEmptyTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: DesignSystem.textLg,
                fontWeight: DesignSystem.weightSemibold,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: DesignSystem.space2),
            Text(
              l10n.pricingAdminEmptyHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: DesignSystem.textSm,
                color: p.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPanel({
    required _AdminPalette p,
    required Widget child,
    EdgeInsetsGeometry? padding,
  }) {
    return Container(
      padding: padding ?? const EdgeInsets.all(DesignSystem.space5),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
        border: Border.all(color: p.panelBorder),
        boxShadow: p.isDark ? null : DesignSystem.shadowSm,
      ),
      child: child,
    );
  }
}

// ─── Config card with hover polish ──────────────────────────────────

class _PricingConfigCard extends StatefulWidget {
  const _PricingConfigCard({
    required this.config,
    required this.accent,
    required this.palette,
    required this.priceText,
    required this.periodText,
    required this.serversText,
    required this.devicesText,
    required this.storageText,
    required this.isUpdating,
    required this.onEdit,
  });

  final PricingConfig config;
  final Color accent;
  final _AdminPalette palette;
  final String priceText;
  final String periodText;
  final String serversText;
  final String devicesText;
  final String storageText;
  final bool isUpdating;
  final VoidCallback onEdit;

  @override
  State<_PricingConfigCard> createState() => _PricingConfigCardState();
}

class _PricingConfigCardState extends State<_PricingConfigCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final p = widget.palette;
    final config = widget.config;
    final accent = widget.accent;
    final statusColor = config.isActive ? p.success : p.textTertiary;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: DesignSystem.motion(context),
        curve: DesignSystem.easeOutQuart,
        padding: const EdgeInsets.all(DesignSystem.space5),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
          border: Border.all(
            color: _hovered
                ? accent.withValues(alpha: p.isDark ? 0.5 : 0.4)
                : p.panelBorder,
          ),
          boxShadow: p.isDark ? null : DesignSystem.shadowSm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.start,
                spacing: DesignSystem.space3,
                runSpacing: DesignSystem.space3,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: DesignSystem.space2,
                          runSpacing: DesignSystem.space2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              config.displayName,
                              style: TextStyle(
                                fontSize: DesignSystem.textLg,
                                fontWeight: DesignSystem.weightSemibold,
                                color: p.textPrimary,
                              ),
                            ),
                            _Badge(
                              label: config.planId,
                              color: accent,
                              background: accent.withValues(
                                alpha: p.isDark ? 0.16 : 0.11,
                              ),
                            ),
                            _Badge(
                              label: config.isActive
                                  ? l10n.pricingAdminStatusActive
                                  : l10n.pricingAdminStatusInactive,
                              color: statusColor,
                              background: statusColor.withValues(
                                alpha: p.isDark ? 0.16 : 0.11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: DesignSystem.space2),
                        Text(
                          config.description,
                          style: TextStyle(
                            fontSize: DesignSystem.textSm,
                            color: p.textSecondary,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: widget.isUpdating ? null : widget.onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: Text(l10n.edit),
                    style: FilledButton.styleFrom(
                      foregroundColor: accent,
                      backgroundColor: accent.withValues(
                        alpha: p.isDark ? 0.16 : 0.11,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: DesignSystem.space4,
                        vertical: DesignSystem.space2 + 2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: DesignSystem.space4),
            Wrap(
              spacing: DesignSystem.space5,
              runSpacing: DesignSystem.space3,
              children: [
                _MetaItem(
                  label: l10n.pricingAdminPriceLabel,
                  value: widget.priceText,
                  palette: p,
                  valueColor: accent,
                ),
                _MetaItem(
                  label: l10n.pricingAdminPeriodLabel,
                  value: widget.periodText,
                  palette: p,
                ),
                _MetaItem(
                  label: l10n.pricingAdminServersLabel,
                  value: widget.serversText,
                  palette: p,
                ),
                _MetaItem(
                  label: l10n.pricingAdminDevicesLabel,
                  value: widget.devicesText,
                  palette: p,
                ),
                _MetaItem(
                  label: l10n.pricingAdminStorageLabel,
                  value: widget.storageText,
                  palette: p,
                ),
                _MetaItem(
                  label: l10n.pricingAdminSortLabel,
                  value: '${config.sortOrder}',
                  palette: p,
                ),
              ],
            ),
            const SizedBox(height: DesignSystem.space4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(DesignSystem.space4),
              decoration: BoxDecoration(
                color: p.insetSurface,
                borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                border: Border.all(color: p.panelBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.pricingAdminPaymentCopyTitle,
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      fontWeight: DesignSystem.weightSemibold,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space2),
                  Text(
                    l10n.pricingAdminPaymentSubject(config.subject),
                    style: TextStyle(
                      fontSize: DesignSystem.textXs,
                      color: p.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space1),
                  Text(
                    l10n.pricingAdminPaymentBody(config.body),
                    style: TextStyle(
                      fontSize: DesignSystem.textXs,
                      color: p.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Editor dialog ──────────────────────────────────────────────────

class _PricingConfigEditorDialog extends StatefulWidget {
  const _PricingConfigEditorDialog({required this.config});

  final PricingConfig config;

  @override
  State<_PricingConfigEditorDialog> createState() =>
      _PricingConfigEditorDialogState();
}

class _PricingConfigEditorDialogState
    extends State<_PricingConfigEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _displayNameController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _priceController;
  late final TextEditingController _subjectController;
  late final TextEditingController _bodyController;
  late final TextEditingController _durationController;
  late final TextEditingController _maxServersController;
  late final TextEditingController _maxDevicesController;
  late final TextEditingController _storageController;
  late final TextEditingController _sortOrderController;

  late String _billingPeriod;
  late String _accountType;
  late String _subscriptionType;
  late bool _isActive;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final config = widget.config;
    _displayNameController = TextEditingController(text: config.displayName);
    _descriptionController = TextEditingController(text: config.description);
    _priceController = TextEditingController(text: config.priceCny.toString());
    _subjectController = TextEditingController(text: config.subject);
    _bodyController = TextEditingController(text: config.body);
    _durationController = TextEditingController(
      text: config.durationDays?.toString() ?? '',
    );
    _maxServersController = TextEditingController(text: '${config.maxServers}');
    _maxDevicesController = TextEditingController(text: '${config.maxDevices}');
    _storageController =
        TextEditingController(text: '${config.storageQuotaMb}');
    _sortOrderController = TextEditingController(text: '${config.sortOrder}');
    _billingPeriod = config.billingPeriod;
    _accountType = config.accountType;
    _subscriptionType = config.subscriptionType;
    _isActive = config.isActive;
  }

  @override
  void dispose() {
    _displayNameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _subjectController.dispose();
    _bodyController.dispose();
    _durationController.dispose();
    _maxServersController.dispose();
    _maxDevicesController.dispose();
    _storageController.dispose();
    _sortOrderController.dispose();
    super.dispose();
  }

  int? _parseOptionalInt(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed);
  }

  int _parseRequiredInt(String value, {int fallback = 0}) {
    return int.tryParse(value.trim()) ?? fallback;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSaving = true);

    final nextConfig = widget.config.copyWith(
      displayName: _displayNameController.text.trim(),
      description: _descriptionController.text.trim(),
      priceCny: double.parse(_priceController.text.trim()),
      billingPeriod: _billingPeriod,
      subject: _subjectController.text.trim(),
      body: _bodyController.text.trim(),
      subscriptionType: _subscriptionType,
      accountType: _accountType,
      durationDays: _parseOptionalInt(_durationController.text),
      maxServers: _parseRequiredInt(_maxServersController.text),
      maxDevices: _parseRequiredInt(_maxDevicesController.text),
      storageQuotaMb: _parseRequiredInt(_storageController.text),
      isActive: _isActive,
      sortOrder: _parseRequiredInt(_sortOrderController.text),
    );

    if (!mounted) return;
    Navigator.of(context).pop(nextConfig);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final p = _AdminPalette.of(context);
    final isNarrow = MediaQuery.sizeOf(context).width < 520;

    return AlertDialog(
      backgroundColor: p.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
        side: BorderSide(color: p.panelBorder),
      ),
      title: Text(
        l10n.pricingAdminEditPlanTitle(widget.config.planId),
        style: TextStyle(
          color: p.textPrimary,
          fontWeight: DesignSystem.weightSemibold,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SizedBox(
          width: double.maxFinite,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTextField(
                    controller: _displayNameController,
                    label: l10n.pricingAdminFieldDisplayName,
                  ),
                  _buildTextField(
                    controller: _descriptionController,
                    label: l10n.pricingAdminFieldDescription,
                    maxLines: 3,
                  ),
                  _buildTextField(
                    controller: _priceController,
                    label: l10n.pricingAdminFieldPriceCny,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    validator: (value) {
                      final parsed = double.tryParse((value ?? '').trim());
                      if (parsed == null || parsed < 0) {
                        return l10n.pricingAdminInvalidPrice;
                      }
                      return null;
                    },
                  ),
                  if (isNarrow) ...[
                    _buildDropdown<String>(
                      label: l10n.pricingAdminFieldBillingPeriod,
                      initialValue: _billingPeriod,
                      items: const ['month', 'year', 'lifetime', 'one_time'],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _billingPeriod = value);
                        }
                      },
                    ),
                    const SizedBox(height: DesignSystem.space3),
                    _buildDropdown<String>(
                      label: l10n.pricingAdminFieldAccountType,
                      initialValue: _accountType,
                      items: const ['pro', 'lifetime', 'free'],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _accountType = value);
                        }
                      },
                    ),
                  ] else
                    Row(
                      children: [
                        Expanded(
                          child: _buildDropdown<String>(
                            label: l10n.pricingAdminFieldBillingPeriod,
                            initialValue: _billingPeriod,
                            items: const [
                              'month',
                              'year',
                              'lifetime',
                              'one_time',
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _billingPeriod = value);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: DesignSystem.space3),
                        Expanded(
                          child: _buildDropdown<String>(
                            label: l10n.pricingAdminFieldAccountType,
                            initialValue: _accountType,
                            items: const ['pro', 'lifetime', 'free'],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _accountType = value);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: DesignSystem.space3),
                  _buildDropdown<String>(
                    label: l10n.pricingAdminFieldSubscriptionType,
                    initialValue: _subscriptionType,
                    items: const ['subscription', 'one_time'],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _subscriptionType = value);
                      }
                    },
                  ),
                  const SizedBox(height: DesignSystem.space3),
                  _buildTextField(
                    controller: _durationController,
                    label: l10n.pricingAdminFieldDurationDaysOptional,
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      final trimmed = (value ?? '').trim();
                      if (trimmed.isEmpty) return null;
                      if (int.tryParse(trimmed) == null) {
                        return l10n.pricingAdminInvalidInteger;
                      }
                      return null;
                    },
                  ),
                  _buildTextField(
                    controller: _maxServersController,
                    label: l10n.pricingAdminFieldMaxServers,
                    keyboardType: TextInputType.number,
                    validator: _validateLimitInt,
                  ),
                  _buildTextField(
                    controller: _maxDevicesController,
                    label: l10n.pricingAdminFieldMaxDevices,
                    keyboardType: TextInputType.number,
                    validator: _validateLimitInt,
                  ),
                  _buildTextField(
                    controller: _storageController,
                    label: l10n.pricingAdminFieldStorageQuotaMb,
                    keyboardType: TextInputType.number,
                    validator: _validateRequiredInt,
                  ),
                  _buildTextField(
                    controller: _sortOrderController,
                    label: l10n.pricingAdminFieldSortOrder,
                    keyboardType: TextInputType.number,
                    validator: _validateRequiredInt,
                  ),
                  _buildTextField(
                    controller: _subjectController,
                    label: l10n.pricingAdminFieldPaymentSubject,
                  ),
                  _buildTextField(
                    controller: _bodyController,
                    label: l10n.pricingAdminFieldPaymentBody,
                    maxLines: 3,
                  ),
                  const SizedBox(height: DesignSystem.space2),
                  SwitchListTile.adaptive(
                    value: _isActive,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      l10n.pricingAdminEnablePlan,
                      style: TextStyle(color: p.textPrimary),
                    ),
                    subtitle: Text(
                      l10n.pricingAdminEnablePlanHint,
                      style: TextStyle(color: p.textSecondary),
                    ),
                    onChanged: (value) => setState(() => _isActive = value),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel, style: TextStyle(color: p.textSecondary)),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: p.onAccent,
                  ),
                )
              : Text(l10n.save),
        ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DesignSystem.space3),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        validator: validator ??
            (value) {
              if ((value ?? '').trim().isEmpty) {
                return S.of(context).pricingAdminRequired;
              }
              return null;
            },
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: maxLines > 1,
        ),
      ),
    );
  }

  Widget _buildDropdown<T>({
    required String label,
    required T initialValue,
    required List<T> items,
    required ValueChanged<T?> onChanged,
  }) {
    final normalizedItems = _normalizedDropdownItems(items);
    final normalizedInitialValue = _normalizeDropdownValue(initialValue);
    final effectiveInitialValue =
        normalizedItems.contains(normalizedInitialValue)
            ? normalizedInitialValue
            : normalizedItems.isNotEmpty
                ? normalizedItems.first
                : null;

    return DropdownButtonFormField<T>(
      initialValue: effectiveInitialValue,
      decoration: InputDecoration(labelText: label),
      items: normalizedItems
          .map(
            (item) => DropdownMenuItem<T>(
              value: item,
              child: Text(_formatDropdownItem(item)),
            ),
          )
          .toList(growable: false),
      onChanged: (value) {
        if (value == null) {
          onChanged(null);
          return;
        }
        onChanged(_normalizeDropdownValue(value));
      },
    );
  }

  List<T> _normalizedDropdownItems<T>(List<T> items) {
    final result = <T>[];
    final seen = <String>{};

    for (final item in items) {
      final normalized = _normalizeDropdownValue(item);
      final key = normalized.toString();
      if (seen.add(key)) {
        result.add(normalized);
      }
    }

    return result;
  }

  T _normalizeDropdownValue<T>(T value) {
    if (value is String) {
      switch (value) {
        case 'monthly':
          return 'month' as T;
        case 'yearly':
          return 'year' as T;
        case 'pro_monthly':
        case 'pro_yearly':
          return 'subscription' as T;
        case 'lifetime':
          return 'one_time' as T;
      }
    }

    return value;
  }

  String _formatDropdownItem<T>(T item) {
    final l10n = S.of(context);
    final value = item.toString();
    switch (value) {
      case 'month':
        return l10n.pricingAdminPeriodMonth;
      case 'year':
        return l10n.pricingAdminPeriodYear;
      case 'lifetime':
        return l10n.pricingPlanLifetime;
      case 'one_time':
        return l10n.pricingAdminPeriodOneTime;
      case 'pro':
        return l10n.pricingPlanPro;
      case 'free':
        return l10n.pricingPlanFree;
      case 'subscription':
        return l10n.pricingStarter;
      default:
        return value;
    }
  }

  String? _validateLimitInt(String? value) {
    final parsed = int.tryParse((value ?? '').trim());
    if (parsed == null || parsed < -1) {
      return S.of(context).pricingAdminInvalidInteger;
    }
    return null;
  }

  String? _validateRequiredInt(String? value) {
    final parsed = int.tryParse((value ?? '').trim());
    if (parsed == null || parsed < 0) {
      return S.of(context).pricingAdminInvalidNonNegativeInteger;
    }
    return null;
  }
}

// ─── Shared palette & small components ──────────────────────────────

class _AdminPalette {
  const _AdminPalette({
    required this.isDark,
    required this.canvas,
    required this.panel,
    required this.insetSurface,
    required this.panelBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.goldAccent,
    required this.goldSoft,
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
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color goldAccent;
  final Color goldSoft;
  final Color success;

  factory _AdminPalette.of(BuildContext context) {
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

    return _AdminPalette(
      isDark: isDark,
      canvas: scheme.surface,
      panel: panel,
      insetSurface: insetSurface,
      panelBorder: panelBorder,
      textPrimary: scheme.onSurface,
      textSecondary: scheme.onSurfaceVariant,
      textTertiary: scheme.onSurface.withValues(alpha: 0.48),
      accent: scheme.primary,
      onAccent: scheme.onPrimary,
      accentSoft: scheme.primary.withValues(alpha: isDark ? 0.16 : 0.11),
      goldAccent: isDark ? DesignSystem.accent400 : DesignSystem.accent700,
      goldSoft: DesignSystem.accent500.withValues(alpha: isDark ? 0.16 : 0.13),
      success: isDark ? const Color(0xFF34D399) : DesignSystem.success,
    );
  }
}

class _AdminActionIconButton extends StatefulWidget {
  const _AdminActionIconButton({
    required this.icon,
    required this.tooltip,
    required this.palette,
    required this.onPressed,
    this.isLoading = false,
  });

  final IconData icon;
  final String tooltip;
  final _AdminPalette palette;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  State<_AdminActionIconButton> createState() => _AdminActionIconButtonState();
}

class _AdminActionIconButtonState extends State<_AdminActionIconButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Tooltip(
      message: widget.tooltip,
      child: FocusableActionDetector(
        mouseCursor: widget.onPressed != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: AnimatedContainer(
          duration: DesignSystem.motion(context),
          curve: DesignSystem.easeOutQuart,
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: _hovered
                ? Color.alphaBlend(p.accent.withValues(alpha: 0.08), p.panel)
                : p.panel,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: _focused
                  ? p.accent
                  : _hovered
                      ? p.accent.withValues(alpha: 0.45)
                      : p.panelBorder,
              width: _focused ? 1.5 : 1,
            ),
            boxShadow: p.isDark ? null : DesignSystem.shadowSm,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onPressed,
              child: Center(
                child: widget.isLoading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.accent,
                        ),
                      )
                    : Icon(widget.icon, size: 18, color: p.accent),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatefulWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final _AdminPalette palette;
  final VoidCallback onTap;

  @override
  State<_FilterPill> createState() => _FilterPillState();
}

class _FilterPillState extends State<_FilterPill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Semantics(
      button: true,
      selected: widget.selected,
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
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: DesignSystem.motion(context),
            curve: DesignSystem.easeOutQuart,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: widget.selected
                  ? p.accent
                  : (_hovered ? p.insetSurface : Colors.transparent),
              borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
              border: Border.all(
                color: _focused || widget.selected
                    ? p.accent
                    : p.panelBorder,
                width: _focused ? 1.5 : 1,
              ),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: DesignSystem.textSm,
                fontWeight: widget.selected
                    ? DesignSystem.weightSemibold
                    : DesignSystem.weightMedium,
                color: widget.selected ? p.onAccent : p.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.palette,
  });

  final String label;
  final String value;
  final _AdminPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 120),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space4,
        vertical: DesignSystem.space3,
      ),
      decoration: BoxDecoration(
        color: palette.isDark
            ? Colors.white.withValues(alpha: 0.05)
            : palette.panel.withValues(alpha: 0.9),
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
          const SizedBox(height: DesignSystem.space1),
          Text(
            value,
            style: TextStyle(
              fontSize: DesignSystem.textLg,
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

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space2 + 2,
        vertical: DesignSystem.space1,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: DesignSystem.textXs,
          fontWeight: DesignSystem.weightSemibold,
          color: color,
        ),
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  const _MetaItem({
    required this.label,
    required this.value,
    required this.palette,
    this.valueColor,
  });

  final String label;
  final String value;
  final _AdminPalette palette;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 84),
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
          const SizedBox(height: DesignSystem.space1),
          Text(
            value,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightSemibold,
              color: valueColor ?? palette.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
