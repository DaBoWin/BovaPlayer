import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/design_system.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../providers/auth_provider.dart';

class RedemptionAdminPage extends StatefulWidget {
  const RedemptionAdminPage({super.key});

  @override
  State<RedemptionAdminPage> createState() => _RedemptionAdminPageState();
}

class _RedemptionAdminPageState extends State<RedemptionAdminPage> {
  List<dynamic> _codes = [];
  bool _isLoading = false;
  String _filter = 'all';

  Map<String, String> _buildFilters(S l10n) => {
        'all': l10n.redemptionFilterAll,
        'unused': l10n.redemptionFilterUnused,
        'used': l10n.redemptionFilterUsed,
        'expired': l10n.redemptionFilterExpired,
      };

  @override
  void initState() {
    super.initState();
    _loadCodes();
  }

  Future<void> _loadCodes() async {
    setState(() => _isLoading = true);

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final result = await authProvider.listCodes(filter: _filter);

      if (!mounted) return;
      if (result['success'] == true) {
        setState(() {
          _codes = (result['codes'] as List?) ?? [];
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
        _showError(result['message'] ?? S.of(context).redemptionLoadFailed);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showError(S.of(context).redemptionLoadError(error.toString()));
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

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final filters = _buildFilters(l10n);
    final p = _RedemptionPalette.of(context);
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
          l10n.redemptionTitle,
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
            child: _RedemptionHeaderButton(
              icon: Icons.add_rounded,
              tooltip: l10n.redemptionGenerateTooltip,
              palette: p,
              onPressed: _showGenerateDialog,
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadCodes,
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
                  _buildHero(l10n, p),
                  const SizedBox(height: DesignSystem.space5),
                  _buildFilterBar(filters, p),
                  const SizedBox(height: DesignSystem.space4),
                  if (_isLoading)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 80),
                      child: Center(
                        child: CircularProgressIndicator(color: p.accent),
                      ),
                    )
                  else if (_codes.isEmpty)
                    _buildEmptyState(l10n, p)
                  else
                    ..._codes.map(
                      (code) => Padding(
                        padding:
                            const EdgeInsets.only(bottom: DesignSystem.space3),
                        child: _RedemptionCodeCard(
                          code: code,
                          l10n: l10n,
                          palette: p,
                          formatDate: _formatDate,
                          onCopy: (codeValue) async {
                            await Clipboard.setData(
                              ClipboardData(text: codeValue),
                            );
                            if (!mounted) return;
                            _showSuccess(l10n.redemptionCopied);
                          },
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

  Widget _buildHero(S l10n, _RedemptionPalette p) {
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
                  'Admin Workspace',
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    fontWeight: DesignSystem.weightSemibold,
                    color: p.accent,
                  ),
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              Text(
                l10n.redemptionHeroTitle,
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
                l10n.redemptionHeroDesc,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  color: p.textSecondary,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterBar(
    Map<String, String> filters,
    _RedemptionPalette p,
  ) {
    return _buildPanel(
      p: p,
      padding: const EdgeInsets.all(DesignSystem.space3),
      child: Wrap(
        spacing: DesignSystem.space2,
        runSpacing: DesignSystem.space2,
        children: filters.entries.map((entry) {
          final isActive = _filter == entry.key;
          return _RedemptionFilterPill(
            label: entry.value,
            selected: isActive,
            palette: p,
            onTap: () {
              setState(() => _filter = entry.key);
              _loadCodes();
            },
          );
        }).toList(growable: false),
      ),
    );
  }

  Widget _buildEmptyState(S l10n, _RedemptionPalette p) {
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
                Icons.confirmation_number_outlined,
                color: p.accent,
                size: 28,
              ),
            ),
            const SizedBox(height: DesignSystem.space4),
            Text(
              l10n.redemptionEmpty,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: DesignSystem.textLg,
                fontWeight: DesignSystem.weightSemibold,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: DesignSystem.space2),
            Text(
              l10n.redemptionEmptyHint,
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

  String _formatDate(dynamic dateStr) {
    if (dateStr == null) return '';
    try {
      final date = DateTime.parse(dateStr.toString());
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    } catch (_) {
      return dateStr.toString();
    }
  }

  void _showGenerateDialog() {
    final l10n = S.of(context);
    String selectedType = 'pro';
    final countController = TextEditingController(text: '1');
    final durationController = TextEditingController(text: '30');
    final expiresController = TextEditingController(text: '365');
    final noteController = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final dp = _RedemptionPalette.of(context);
          return AlertDialog(
            backgroundColor: dp.panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
              side: BorderSide(color: dp.panelBorder),
            ),
            title: Text(
              l10n.redemptionGenerateTitle,
              style: TextStyle(
                color: dp.textPrimary,
                fontWeight: DesignSystem.weightSemibold,
              ),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.redemptionGenerateDesc,
                        style: TextStyle(
                          fontSize: DesignSystem.textSm,
                          color: dp.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      Row(
                        children: [
                          Expanded(
                            child: _buildTypeOption(
                              icon: Icons.workspace_premium_outlined,
                              label: l10n.redemptionTypePro,
                              active: selectedType == 'pro',
                              activeColor: dp.accent,
                              palette: dp,
                              onTap: () =>
                                  setDialogState(() => selectedType = 'pro'),
                            ),
                          ),
                          const SizedBox(width: DesignSystem.space3),
                          Expanded(
                            child: _buildTypeOption(
                              icon: Icons.auto_awesome_outlined,
                              label: l10n.redemptionTypeLifetime,
                              active: selectedType == 'lifetime',
                              activeColor: dp.goldAccent,
                              palette: dp,
                              onTap: () => setDialogState(
                                () => selectedType = 'lifetime',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: DesignSystem.space4),
                      _buildInputField(
                        countController,
                        l10n.redemptionGenerateCount,
                        l10n.redemptionGenerateCountHint,
                        palette: dp,
                        isNumber: true,
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      if (selectedType == 'pro') ...[
                        _buildInputField(
                          durationController,
                          l10n.redemptionProDuration,
                          l10n.redemptionProDurationHint,
                          palette: dp,
                          isNumber: true,
                        ),
                        const SizedBox(height: DesignSystem.space3),
                      ],
                      _buildInputField(
                        expiresController,
                        l10n.redemptionCodeExpiry,
                        l10n.redemptionCodeExpiryHint,
                        palette: dp,
                        isNumber: true,
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      _buildInputField(
                        noteController,
                        l10n.redemptionNote,
                        l10n.redemptionNoteHint,
                        palette: dp,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  l10n.cancel,
                  style: TextStyle(color: dp.textSecondary),
                ),
              ),
              FilledButton(
                onPressed: () async {
                  Navigator.pop(dialogContext);
                  await _generateCodes(
                    type: selectedType,
                    count: int.tryParse(countController.text) ?? 1,
                    durationDays: int.tryParse(durationController.text) ?? 30,
                    expiresDays: int.tryParse(expiresController.text) ?? 365,
                    note: noteController.text.trim().isEmpty
                        ? null
                        : noteController.text.trim(),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: dp.accent,
                  foregroundColor: dp.onAccent,
                ),
                child: Text(l10n.redemptionGenerate),
              ),
            ],
          );
        },
      ),
    ).whenComplete(() {
      countController.dispose();
      durationController.dispose();
      expiresController.dispose();
      noteController.dispose();
    });
  }

  Widget _buildTypeOption({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required _RedemptionPalette palette,
    required VoidCallback onTap,
  }) {
    final radius = BorderRadius.circular(DesignSystem.radiusLg);
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: AnimatedContainer(
          duration: DesignSystem.motion(context),
          curve: DesignSystem.easeOutQuart,
          padding: const EdgeInsets.symmetric(
            vertical: DesignSystem.space4,
            horizontal: DesignSystem.space3,
          ),
          decoration: BoxDecoration(
            color: active
                ? activeColor.withValues(alpha: palette.isDark ? 0.16 : 0.1)
                : palette.insetSurface,
            borderRadius: radius,
            border: Border.all(
              color: active ? activeColor : palette.panelBorder,
              width: active ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 24,
                color: active ? activeColor : palette.textSecondary,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  fontWeight: DesignSystem.weightSemibold,
                  color: active ? activeColor : palette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInputField(
    TextEditingController controller,
    String label,
    String hint, {
    required _RedemptionPalette palette,
    bool isNumber = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: TextStyle(
        color: palette.textPrimary,
        fontSize: 14,
        fontFeatures: isNumber ? const [FontFeature.tabularFigures()] : null,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(
          color: palette.textSecondary,
          fontSize: DesignSystem.textSm,
        ),
        hintStyle: TextStyle(
          color: palette.textTertiary,
          fontSize: DesignSystem.textSm,
        ),
        filled: true,
        fillColor: palette.insetSurface,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 12,
          horizontal: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
          borderSide: BorderSide(color: palette.panelBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
          borderSide: BorderSide(color: palette.accent, width: 1.5),
        ),
      ),
    );
  }

  Future<void> _generateCodes({
    required String type,
    required int count,
    required int durationDays,
    required int expiresDays,
    String? note,
  }) async {
    final l10n = S.of(context);
    setState(() => _isLoading = true);

    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final result = await authProvider.generateCodes(
        type: type,
        count: count,
        durationDays: durationDays,
        expiresDays: expiresDays,
        note: note,
      );

      if (!mounted) return;
      if (result['success'] == true) {
        final codes = result['codes'] as List?;
        _showSuccess(l10n.redemptionGenerateSuccess(codes?.length ?? count));

        if (codes != null && codes.length == 1) {
          await Clipboard.setData(ClipboardData(text: codes.first.toString()));
          if (!mounted) return;
          _showSuccess(l10n.redemptionCopiedCode(codes.first.toString()));
        }

        await _loadCodes();
      } else {
        setState(() => _isLoading = false);
        _showError(result['message'] ?? l10n.redemptionGenerateFailed);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showError(l10n.redemptionGenerateError(error.toString()));
    }
  }

  Widget _buildPanel({
    required _RedemptionPalette p,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(DesignSystem.space5),
  }) {
    return Container(
      padding: padding,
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

// ─── Code card with hover polish ────────────────────────────────────

class _RedemptionCodeCard extends StatefulWidget {
  const _RedemptionCodeCard({
    required this.code,
    required this.l10n,
    required this.palette,
    required this.formatDate,
    required this.onCopy,
  });

  final dynamic code;
  final S l10n;
  final _RedemptionPalette palette;
  final String Function(dynamic) formatDate;
  final ValueChanged<String> onCopy;

  @override
  State<_RedemptionCodeCard> createState() => _RedemptionCodeCardState();
}

class _RedemptionCodeCardState extends State<_RedemptionCodeCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final code = widget.code;
    final l10n = widget.l10n;
    final p = widget.palette;

    final isUsed = code['is_used'] == true;
    final isExpired = code['is_expired'] == true;
    final codeType = code['code_type'] as String? ?? 'pro';
    final codeValue = code['code'] as String? ?? '';

    late final Color statusColor;
    late final String statusText;
    late final IconData statusIcon;

    if (isUsed) {
      statusColor = p.textTertiary;
      statusText = l10n.redemptionStatusUsed;
      statusIcon = Icons.check_circle_rounded;
    } else if (isExpired) {
      statusColor = p.error;
      statusText = l10n.redemptionStatusExpired;
      statusIcon = Icons.cancel_rounded;
    } else {
      statusColor = p.success;
      statusText = l10n.redemptionStatusAvailable;
      statusIcon = Icons.radio_button_checked_rounded;
    }

    final typeColor = codeType == 'lifetime' ? p.goldAccent : p.accent;
    final typeBg = codeType == 'lifetime' ? p.goldSoft : p.accentSoft;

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
                ? typeColor.withValues(alpha: p.isDark ? 0.5 : 0.4)
                : p.panelBorder,
          ),
          boxShadow: p.isDark ? null : DesignSystem.shadowSm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: SelectableText(
                    codeValue,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: DesignSystem.weightSemibold,
                      color: isUsed || isExpired
                          ? p.textTertiary
                          : p.textPrimary,
                      letterSpacing: 1.1,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: DesignSystem.space2),
                IconButton(
                  icon: const Icon(Icons.content_copy_rounded, size: 18),
                  style: IconButton.styleFrom(
                    foregroundColor: p.textSecondary,
                    hoverColor: p.accentSoft,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  tooltip: l10n.redemptionCopyTooltip,
                  onPressed: () => widget.onCopy(codeValue),
                ),
              ],
            ),
            const SizedBox(height: DesignSystem.space3),
            Wrap(
              spacing: DesignSystem.space2,
              runSpacing: DesignSystem.space2,
              children: [
                _buildBadge(
                  icon: statusIcon,
                  label: statusText,
                  color: statusColor,
                  background: statusColor.withValues(
                    alpha: p.isDark ? 0.16 : 0.11,
                  ),
                ),
                _buildBadge(
                  icon: codeType == 'lifetime'
                      ? Icons.auto_awesome_outlined
                      : Icons.workspace_premium_outlined,
                  label: codeType == 'lifetime'
                      ? l10n.redemptionTypeLifetime
                      : l10n.redemptionTypePro,
                  color: typeColor,
                  background: typeBg,
                ),
              ],
            ),
            const SizedBox(height: DesignSystem.space4),
            Wrap(
              spacing: DesignSystem.space4,
              runSpacing: DesignSystem.space3,
              children: [
                _buildMeta(
                  l10n.redemptionCreatedAt,
                  widget.formatDate(code['created_at']),
                  p,
                ),
                _buildMeta(
                  l10n.redemptionExpiresAt,
                  widget.formatDate(code['expires_at']),
                  p,
                ),
                if (code['used_by'] != null)
                  _buildMeta(
                    l10n.redemptionUsedBy,
                    code['used_by'].toString(),
                    p,
                  ),
                if (code['used_at'] != null)
                  _buildMeta(
                    l10n.redemptionUsedAt,
                    widget.formatDate(code['used_at']),
                    p,
                  ),
              ],
            ),
            if ((code['note'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: DesignSystem.space4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(DesignSystem.space4),
                decoration: BoxDecoration(
                  color: p.insetSurface,
                  borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                  border: Border.all(color: p.panelBorder),
                ),
                child: Text(
                  code['note'].toString(),
                  style: TextStyle(
                    fontSize: DesignSystem.textSm,
                    color: p.textSecondary,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBadge({
    required IconData icon,
    required String label,
    required Color color,
    required Color background,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: DesignSystem.space1 + 2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              fontWeight: DesignSystem.weightSemibold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeta(String label, String value, _RedemptionPalette p) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 132),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              color: p.textTertiary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value.isEmpty ? '—' : value,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightMedium,
              color: p.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Shared palette & small components ──────────────────────────────

class _RedemptionPalette {
  const _RedemptionPalette({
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
    required this.error,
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
  final Color error;

  factory _RedemptionPalette.of(BuildContext context) {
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

    return _RedemptionPalette(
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
      error: scheme.error,
    );
  }
}

class _RedemptionHeaderButton extends StatefulWidget {
  const _RedemptionHeaderButton({
    required this.icon,
    required this.tooltip,
    required this.palette,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final _RedemptionPalette palette;
  final VoidCallback onPressed;

  @override
  State<_RedemptionHeaderButton> createState() =>
      _RedemptionHeaderButtonState();
}

class _RedemptionHeaderButtonState extends State<_RedemptionHeaderButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Tooltip(
      message: widget.tooltip,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed();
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
                child: Icon(widget.icon, size: 19, color: p.accent),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RedemptionFilterPill extends StatefulWidget {
  const _RedemptionFilterPill({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final _RedemptionPalette palette;
  final VoidCallback onTap;

  @override
  State<_RedemptionFilterPill> createState() => _RedemptionFilterPillState();
}

class _RedemptionFilterPillState extends State<_RedemptionFilterPill> {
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
                color: _focused || widget.selected ? p.accent : p.panelBorder,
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
