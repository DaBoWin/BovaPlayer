import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../core/theme/design_system.dart';
import '../core/widgets/bova_card.dart';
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
    setState(() {
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: scheme.surface,
        appBar: AppBar(
          title: const Text('播放与音频设置'),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        body: Center(
          child: CircularProgressIndicator(color: scheme.primary),
        ),
      );
    }

    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        title: const Text('播放与音频设置'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: DesignSystem.isDesktop(context) ? 640 : 520,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              DesignSystem.space4,
              DesignSystem.space3,
              DesignSystem.space4,
              DesignSystem.space8,
            ),
            children: [
              _buildSection(
                context,
                title: '视频设置',
                children: [
                  if (!kIsWeb && Platform.isMacOS)
                    _buildSwitchTile(
                      context,
                      title: '优先使用 MDK 播放器',
                      subtitle: '跳过 macOS 原生 AVPlayer，所有片源直接使用 MDK 解码与渲染字幕',
                      value: _config.preferMdk,
                      onChanged: (value) async {
                        await _config.setPreferMdk(value);
                        setState(() {});
                        _showRestartHint();
                      },
                    ),
                  _buildSwitchTile(
                    context,
                    title: '硬件解码',
                    subtitle: '使用 GPU 加速解码，降低 CPU 占用',
                    value: _config.hardwareDecodeEnabled,
                    onChanged: (value) async {
                      await _config.setHardwareDecode(value);
                      setState(() {});
                      _showRestartHint();
                    },
                  ),
                ],
              ),
              const SizedBox(height: DesignSystem.space4),
              _buildSection(
                context,
                title: '音频设置',
                children: [
                  _buildSwitchTile(
                    context,
                    title: '响度归一化',
                    subtitle: '自动平衡音量，避免片源间音量忽大忽小',
                    value: _config.loudnessNormEnabled,
                    onChanged: (value) async {
                      await _config.setLoudnessNorm(value);
                      setState(() {});
                      _showRestartHint();
                    },
                  ),
                  _buildSwitchTile(
                    context,
                    title: '均衡器',
                    subtitle: '调整音频频段增益',
                    value: _config.eqEnabled,
                    onChanged: (value) async {
                      await _config.setEq(value);
                      setState(() {});
                      _showRestartHint();
                    },
                  ),
                  if (_config.eqEnabled) ...[
                    _buildDropdownTile(
                      context,
                      title: 'EQ 预设',
                      value: _config.eqPreset,
                      items: PlayerConfig.eqPresets,
                      onChanged: (value) async {
                        await _config.setEq(true, preset: value);
                        setState(() {});
                        _showRestartHint();
                      },
                    ),
                    if (_config.eqPreset == 'custom') _buildCustomEqTile(context),
                  ],
                  _buildDropdownTile(
                    context,
                    title: '声道配置',
                    value: _config.audioChannels,
                    items: PlayerConfig.channelConfigs,
                    onChanged: (value) async {
                      await _config.setAudioChannels(value);
                      setState(() {});
                      _showRestartHint();
                    },
                  ),
                ],
              ),
              const SizedBox(height: DesignSystem.space4),
              _buildInfoCard(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSection(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return BovaCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(DesignSystem.space4),
            child: Text(
              title,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: DesignSystem.textBase,
                fontWeight: DesignSystem.weightSemibold,
              ),
            ),
          ),
          const Divider(height: 1),
          ...children,
        ],
      ),
    );
  }

  Widget _buildSwitchTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return SwitchListTile(
      title: Text(title, style: TextStyle(color: scheme.onSurface)),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: scheme.onSurface.withValues(alpha: 0.6),
          fontSize: DesignSystem.textXs,
        ),
      ),
      value: value,
      onChanged: onChanged,
      activeThumbColor: scheme.primary,
    );
  }

  Widget _buildDropdownTile(
    BuildContext context, {
    required String title,
    required String value,
    required List<Map<String, String>> items,
    required ValueChanged<String> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(title, style: TextStyle(color: scheme.onSurface)),
      trailing: DropdownButton<String>(
        value: value,
        dropdownColor: scheme.surfaceContainerHighest,
        style: TextStyle(color: scheme.onSurface, fontSize: DesignSystem.textSm),
        underline: const SizedBox(),
        items: items.map((item) {
          return DropdownMenuItem<String>(
            value: item['id'],
            child: Text(item['name']!),
          );
        }).toList(),
        onChanged: (newValue) {
          if (newValue != null) {
            onChanged(newValue);
          }
        },
      ),
    );
  }

  Widget _buildCustomEqTile(BuildContext context) {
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

    return Padding(
      padding: const EdgeInsets.all(DesignSystem.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '自定义均衡器',
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightSemibold,
            ),
          ),
          const SizedBox(height: DesignSystem.space4),
          ...List.generate(10, (index) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      frequencies[index],
                      style: TextStyle(
                        color: scheme.onSurface.withValues(alpha: 0.65),
                        fontSize: DesignSystem.textXs,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: _config.eqBands[index],
                      min: -12.0,
                      max: 12.0,
                      divisions: 48,
                      label: '${_config.eqBands[index].toStringAsFixed(1)} dB',
                      activeColor: scheme.primary,
                      onChanged: (value) {
                        setState(() {
                          _config.eqBands[index] = value;
                        });
                      },
                      onChangeEnd: (value) async {
                        await _config.setEq(true, bands: _config.eqBands);
                        _showRestartHint();
                      },
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text(
                      _config.eqBands[index].toStringAsFixed(1),
                      style: TextStyle(
                        color: scheme.onSurface,
                        fontSize: DesignSystem.textXs,
                      ),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(DesignSystem.space4),
      decoration: BoxDecoration(
        color: DesignSystem.warning.withValues(alpha: isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(
          color: DesignSystem.warning.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline,
            color: DesignSystem.warning,
            size: 22,
          ),
          const SizedBox(width: DesignSystem.space3),
          Expanded(
            child: Text(
              '修改设置后需要重新打开视频才能生效；响度归一化、均衡器与声道配置在 macOS / Windows (MDK) 与 Android (MPV) 均自动生效。',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: DesignSystem.textSm,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRestartHint() {
    ScaffoldMessenger.of(context).showSnackBar(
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
