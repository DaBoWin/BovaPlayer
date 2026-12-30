import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../core/theme/design_system.dart';
import 'player_config.dart';

class PlayerSettingsPage extends StatefulWidget {
  const PlayerSettingsPage({super.key});

  @override
  State<PlayerSettingsPage> createState() => _PlayerSettingsPageState();
}

class _PlayerSettingsPageState extends State<PlayerSettingsPage> {
  final _config = PlayerConfig();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    await _config.load();
    if (!mounted) return;
    setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final horizontalPadding = DesignSystem.isMobile(context)
        ? DesignSystem.space4
        : DesignSystem.space6;

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('播放与音频设置'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(CupertinoIcons.chevron_back, size: 22),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: _isLoading
          ? const Center(child: CupertinoActivityIndicator(radius: 13))
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: DesignSystem.isDesktop(context) ? 640 : 520,
                ),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPadding,
                    DesignSystem.space3,
                    horizontalPadding,
                    DesignSystem.space10,
                  ),
                  children: [
                    _SettingsPanel(
                      icon: CupertinoIcons.play_rectangle,
                      title: '视频解码',
                      subtitle: '控制硬件加速与播放内核路由偏好',
                      children: [
                        if (!kIsWeb && Platform.isMacOS) ...[
                          _SwitchRow(
                            title: '优先使用 MDK 播放器',
                            subtitle:
                                '跳过 macOS 原生 AVPlayer，所有片源直接使用 MDK 解码与渲染字幕',
                            value: _config.preferMdk,
                            onChanged: (value) async {
                              await _config.setPreferMdk(value);
                              if (!mounted) return;
                              setState(() {});
                              _showRestartHint();
                            },
                          ),
                          const _HairlineDivider(),
                        ],
                        _SwitchRow(
                          title: '硬件解码',
                          subtitle: '使用 GPU 加速解码，降低发热与 CPU 占用',
                          value: _config.hardwareDecodeEnabled,
                          onChanged: (value) async {
                            await _config.setHardwareDecode(value);
                            if (!mounted) return;
                            setState(() {});
                            _showRestartHint();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    _SettingsPanel(
                      icon: CupertinoIcons.waveform,
                      title: '音频增强',
                      subtitle: '响度均衡、频段调音与多声道混音输出',
                      children: [
                        _SwitchRow(
                          title: '响度归一化',
                          subtitle: '自动平衡对白与场景响度，避免片源音量忽大忽小',
                          value: _config.loudnessNormEnabled,
                          onChanged: (value) async {
                            await _config.setLoudnessNorm(value);
                            if (!mounted) return;
                            setState(() {});
                            _showRestartHint();
                          },
                        ),
                        const _HairlineDivider(),
                        _SwitchRow(
                          title: '均衡器 (EQ)',
                          subtitle: '按听感偏好微调 10 段音频增益',
                          value: _config.eqEnabled,
                          onChanged: (value) async {
                            await _config.setEq(value);
                            if (!mounted) return;
                            setState(() {});
                            _showRestartHint();
                          },
                        ),
                        if (_config.eqEnabled) ...[
                          const _HairlineDivider(),
                          _PillChoiceRow(
                            title: 'EQ 预设',
                            value: _config.eqPreset,
                            items: PlayerConfig.eqPresets,
                            onChanged: (value) async {
                              await _config.setEq(true, preset: value);
                              if (!mounted) return;
                              setState(() {});
                              _showRestartHint();
                            },
                          ),
                          if (_config.eqPreset == 'custom') ...[
                            const _HairlineDivider(),
                            _buildCustomEqSection(context),
                          ],
                        ],
                        const _HairlineDivider(),
                        _PillChoiceRow(
                          title: '声道输出',
                          subtitle: '针对立体声耳机或 5.1/7.1 家庭影院优化混音',
                          value: _config.audioChannels,
                          items: PlayerConfig.channelConfigs,
                          onChanged: (value) async {
                            await _config.setAudioChannels(value);
                            if (!mounted) return;
                            setState(() {});
                            _showRestartHint();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    _buildInfoBanner(context),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildCustomEqSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const frequencies = [
      '60Hz',
      '170Hz',
      '310Hz',
      '600Hz',
      '1kHz',
      '3kHz',
      '6kHz',
      '12kHz',
      '14kHz',
      '16kHz',
    ];
    final hasOffset = _config.eqBands.any((v) => v.abs() > 0.05);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '自定义 10 段均衡器',
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: !hasOffset
                    ? null
                    : () async {
                        final flat = List<double>.filled(10, 0.0);
                        setState(() => _config.eqBands = flat);
                        await _config.setEq(true, bands: flat);
                        _showRestartHint();
                      },
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('重置平坦'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var index = 0; index < frequencies.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Text(
                      frequencies[index],
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                      ),
                      child: Slider(
                        value: _config.eqBands[index],
                        min: -12.0,
                        max: 12.0,
                        divisions: 48,
                        label:
                            '${_config.eqBands[index] >= 0 ? '+' : ''}${_config.eqBands[index].toStringAsFixed(1)} dB',
                        activeColor: scheme.primary,
                        inactiveColor:
                            scheme.onSurface.withValues(alpha: 0.14),
                        onChanged: (value) {
                          setState(() => _config.eqBands[index] = value);
                        },
                        onChangeEnd: (_) async {
                          await _config.setEq(true, bands: _config.eqBands);
                          _showRestartHint();
                        },
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${_config.eqBands[index] > 0 ? '+' : ''}${_config.eqBands[index].toStringAsFixed(1)}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: _config.eqBands[index].abs() > 0.05
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInfoBanner(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            CupertinoIcons.info_circle,
            color: scheme.primary,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '修改解码或音频增强设置后需重新打开视频生效；响度归一化、均衡器与声道配置在 macOS / Windows (MDK) 与 Android (MPV) 均自动同步。',
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRestartHint() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('设置已保存，重新打开视频后生效'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
          ),
        ),
      );
  }
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final panelColor = theme.cardTheme.color ?? scheme.surfaceContainerHighest;

    return Material(
      color: panelColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 18, color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const _HairlineDivider(),
          ...children,
        ],
      ),
    );
  }
}

class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.8,
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile.adaptive(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: scheme.onSurface,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.4,
          color: scheme.onSurfaceVariant,
        ),
      ),
      value: value,
      onChanged: onChanged,
      activeTrackColor: scheme.primary,
    );
  }
}

class _PillChoiceRow extends StatelessWidget {
  const _PillChoiceRow({
    required this.title,
    this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final String value;
  final List<Map<String, String>> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = DesignSystem.motion(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((item) {
              final id = item['id']!;
              final label = item['name']!;
              final selected = id == value;
              return Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => onChanged(id),
                  borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius:
                          BorderRadius.circular(DesignSystem.radiusFull),
                      border: Border.all(
                        color: selected
                            ? Colors.transparent
                            : scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}
