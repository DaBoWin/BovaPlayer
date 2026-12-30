import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auth/presentation/pages/pricing_page.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../controllers/danmaku_controller.dart';

/// 弹幕设置面板（与播放器深色影院 HUD 保持统一视觉规范）
class DanmakuSettingsPanel extends StatefulWidget {
  final DanmakuController controller;

  const DanmakuSettingsPanel({
    super.key,
    required this.controller,
  });

  @override
  State<DanmakuSettingsPanel> createState() => _DanmakuSettingsPanelState();
}

class _DanmakuSettingsPanelState extends State<DanmakuSettingsPanel> {
  static const Color _panelSurface = Color(0xFF16161A);
  static const Color _roseFill = DesignSystem.brandPrimary;
  static const Color _roseAccent = Color(0xFFFF4766);

  bool _isPro = false;

  @override
  void initState() {
    super.initState();
    _checkProStatus();
  }

  void _checkProStatus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final authProvider = Provider.of<AuthProvider?>(context, listen: false);
      setState(() {
        _isPro = authProvider?.user?.isPro ?? false;
      });
    });
  }

  void _showUpgradeDialog() {
    final l10n = S.of(context);
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: _panelSurface.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                    width: 0.8,
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: DesignSystem.accent500.withValues(
                                alpha: 0.16,
                              ),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: DesignSystem.accent400.withValues(
                                  alpha: 0.35,
                                ),
                                width: 0.8,
                              ),
                            ),
                            child: const Icon(
                              Icons.star_rounded,
                              color: DesignSystem.accent400,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l10n.danmakuUpgradeToPro,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l10n.danmakuUpgradeDesc,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 13.5,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              style: TextButton.styleFrom(
                                foregroundColor:
                                    Colors.white.withValues(alpha: 0.72),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    DesignSystem.radiusFull,
                                  ),
                                ),
                              ),
                              child: Text(
                                l10n.cancel,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            FilledButton(
                              onPressed: () {
                                Navigator.pop(dialogContext);
                                Navigator.pop(context); // 关闭弹幕设置面板
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const PricingPage(),
                                  ),
                                );
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: DesignSystem.accent500,
                                foregroundColor: _panelSurface,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    DesignSystem.radiusFull,
                                  ),
                                ),
                              ),
                              child: Text(
                                l10n.danmakuViewPlans,
                                style: const TextStyle(
                                  color: _panelSurface,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatDisplayArea(S l10n, double value) {
    if (value >= 0.95) return l10n.danmakuFullScreen;
    if (value >= 0.65) return l10n.danmakuThreeQuarters;
    if (value >= 0.4) return l10n.danmakuHalfScreen;
    return l10n.danmakuQuarterScreen;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 340;
        final horizontalPad = compact ? 14.0 : 18.0;

        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final config = widget.controller.config;
            return ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  decoration: BoxDecoration(
                    color: _panelSurface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                      width: 0.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 32,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 顶部标题栏
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          14,
                          horizontalPad - 4,
                          12,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: _roseFill.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: _roseAccent.withValues(alpha: 0.35),
                                  width: 0.8,
                                ),
                              ),
                              child: const Icon(
                                Icons.tune_rounded,
                                color: _roseAccent,
                                size: 17,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.danmakuSettings,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: MaterialLocalizations.of(context)
                                  .closeButtonTooltip,
                              onPressed: () => Navigator.pop(context),
                              style: IconButton.styleFrom(
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.08),
                                hoverColor:
                                    Colors.white.withValues(alpha: 0.16),
                                focusColor:
                                    Colors.white.withValues(alpha: 0.20),
                                minimumSize: const Size(32, 32),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: Icon(
                                Icons.close_rounded,
                                color: Colors.white.withValues(alpha: 0.78),
                                size: 17,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(
                        height: 1,
                        thickness: 0.8,
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          14,
                          horizontalPad,
                          16,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 弹幕主开关卡片
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.09),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      l10n.danmakuShowDanmaku,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Switch.adaptive(
                                    value: config.enabled,
                                    onChanged: (_) {
                                      if (!_isPro) {
                                        _showUpgradeDialog();
                                      } else {
                                        widget.controller.toggleEnabled();
                                      }
                                    },
                                    activeThumbColor: Colors.white,
                                    activeTrackColor: _roseFill,
                                    inactiveTrackColor:
                                        Colors.white.withValues(alpha: 0.16),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // 分组调节滑块 + 快捷胶囊预设
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.045),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.09),
                                  width: 0.8,
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildSliderPresetSection(
                                    context: context,
                                    label: l10n.danmakuOpacity,
                                    value: config.opacity,
                                    min: 0.0,
                                    max: 1.0,
                                    readout: '${(config.opacity * 100).round()}%',
                                    presets: const [
                                      _DanmakuPreset(0.3, '30%'),
                                      _DanmakuPreset(0.5, '50%'),
                                      _DanmakuPreset(0.8, '80%'),
                                      _DanmakuPreset(1.0, '100%'),
                                    ],
                                    matchTolerance: 0.04,
                                    enabled: _isPro,
                                    onChanged: (value) {
                                      if (_isPro) {
                                        widget.controller.setOpacity(value);
                                      }
                                    },
                                  ),
                                  _buildGroupDivider(),
                                  _buildSliderPresetSection(
                                    context: context,
                                    label: l10n.danmakuFontSize,
                                    value: config.fontSize,
                                    min: 12.0,
                                    max: 48.0,
                                    readout: '${config.fontSize.round()} px',
                                    presets: const [
                                      _DanmakuPreset(18.0, '18'),
                                      _DanmakuPreset(24.0, '24'),
                                      _DanmakuPreset(30.0, '30'),
                                      _DanmakuPreset(38.0, '38'),
                                    ],
                                    matchTolerance: 1.5,
                                    enabled: _isPro,
                                    onChanged: (value) {
                                      if (_isPro) {
                                        widget.controller.setFontSize(value);
                                      }
                                    },
                                  ),
                                  _buildGroupDivider(),
                                  _buildSliderPresetSection(
                                    context: context,
                                    label: l10n.danmakuSpeed,
                                    value: config.speed,
                                    min: 0.5,
                                    max: 2.0,
                                    readout:
                                        '${config.speed.toStringAsFixed(1)}x',
                                    presets: const [
                                      _DanmakuPreset(0.7, '0.7x'),
                                      _DanmakuPreset(1.0, '1.0x'),
                                      _DanmakuPreset(1.3, '1.3x'),
                                      _DanmakuPreset(1.6, '1.6x'),
                                    ],
                                    matchTolerance: 0.06,
                                    enabled: _isPro,
                                    onChanged: (value) {
                                      if (_isPro) {
                                        widget.controller.setSpeed(value);
                                      }
                                    },
                                  ),
                                  _buildGroupDivider(),
                                  _buildSliderPresetSection(
                                    context: context,
                                    label: l10n.danmakuDisplayArea,
                                    value: config.displayArea,
                                    min: 0.25,
                                    max: 1.0,
                                    readout: _formatDisplayArea(
                                      l10n,
                                      config.displayArea,
                                    ),
                                    presets: [
                                      _DanmakuPreset(
                                        0.25,
                                        l10n.danmakuQuarterScreen,
                                      ),
                                      _DanmakuPreset(
                                        0.5,
                                        l10n.danmakuHalfScreen,
                                      ),
                                      _DanmakuPreset(
                                        0.75,
                                        l10n.danmakuThreeQuarters,
                                      ),
                                      _DanmakuPreset(
                                        1.0,
                                        l10n.danmakuFullScreen,
                                      ),
                                    ],
                                    matchTolerance: 0.08,
                                    enabled: _isPro,
                                    onChanged: (value) {
                                      if (_isPro) {
                                        widget.controller.setDisplayArea(value);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),

                            // 当前匹配弹幕信息
                            if (widget.controller.hasDanmaku) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.05),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.09),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.subtitles_outlined,
                                      size: 16,
                                      color:
                                          Colors.white.withValues(alpha: 0.64),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            widget.controller
                                                    .currentVideoTitle ??
                                                l10n.danmakuUnknownVideo,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            l10n.danmakuCount(
                                              widget.controller.danmakuList
                                                  .length,
                                            ),
                                            style: TextStyle(
                                              color: Colors.white
                                                  .withValues(alpha: 0.62),
                                              fontSize: 11.5,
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
                            ],

                            // Pro 升级提示条
                            if (!_isPro) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: DesignSystem.accent500.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: DesignSystem.accent400.withValues(
                                      alpha: 0.36,
                                    ),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      color: DesignSystem.accent400,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        l10n.danmakuUpgradeUnlock,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.92),
                                          fontSize: 12.5,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton(
                                      onPressed: _showUpgradeDialog,
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        backgroundColor:
                                            DesignSystem.accent500,
                                        foregroundColor: _panelSurface,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            DesignSystem.radiusFull,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        l10n.danmakuUpgrade,
                                        style: const TextStyle(
                                          color: _panelSurface,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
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
            );
          },
        );
      },
    );
  }

  Widget _buildGroupDivider() {
    return Divider(
      height: 1,
      thickness: 0.8,
      indent: 14,
      endIndent: 14,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }

  Widget _buildSliderPresetSection({
    required BuildContext context,
    required String label,
    required double value,
    required double min,
    required double max,
    required String readout,
    required List<_DanmakuPreset> presets,
    required double matchTolerance,
    required bool enabled,
    required ValueChanged<double> onChanged,
  }) {
    final duration = DesignSystem.motion(context);
    final clampedValue = value.clamp(min, max).toDouble();

    return Opacity(
      opacity: enabled ? 1.0 : 0.48,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.92),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: enabled
                            ? _roseFill.withValues(alpha: 0.16)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(
                          DesignSystem.radiusFull,
                        ),
                        border: Border.all(
                          color: enabled
                              ? _roseAccent.withValues(alpha: 0.30)
                              : Colors.white.withValues(alpha: 0.10),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        readout,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: enabled
                              ? _roseAccent
                              : Colors.white.withValues(alpha: 0.65),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: presets.map((preset) {
                final selected =
                    (clampedValue - preset.value).abs() <= matchTolerance;
                return Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: enabled
                        ? () => onChanged(preset.value)
                        : _showUpgradeDialog,
                    borderRadius: BorderRadius.circular(
                      DesignSystem.radiusFull,
                    ),
                    hoverColor: Colors.white.withValues(alpha: 0.10),
                    focusColor: Colors.white.withValues(alpha: 0.14),
                    child: AnimatedContainer(
                      duration: duration,
                      curve: DesignSystem.easeOutQuart,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? _roseFill
                            : Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(
                          DesignSystem.radiusFull,
                        ),
                        border: Border.all(
                          color: selected
                              ? Colors.transparent
                              : Colors.white.withValues(alpha: 0.11),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        preset.label,
                        style: TextStyle(
                          color: selected
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.78),
                          fontSize: 11.5,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
            const SizedBox(height: 4),
            Material(
              color: Colors.transparent,
              child: SliderTheme(
                data: SliderThemeData(
                  activeTrackColor: enabled ? _roseFill : Colors.white24,
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
                  thumbColor: enabled ? Colors.white : Colors.white38,
                  overlayColor:
                      (enabled ? _roseFill : Colors.white).withValues(
                    alpha: 0.20,
                  ),
                  trackHeight: 3.5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6.5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 13,
                  ),
                ),
                child: Slider(
                  value: clampedValue,
                  min: min,
                  max: max,
                  onChanged: enabled ? onChanged : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DanmakuPreset {
  final double value;
  final String label;

  const _DanmakuPreset(this.value, this.label);
}
