import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'core/theme/design_system.dart';
import 'core/widgets/bova_button.dart';
import 'core/widgets/bova_card.dart';
import 'l10n/generated/app_localizations.dart';
import 'player_window/desktop_player_window.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final List<String> _recentFiles = [];
  bool _isPicking = false;
  String? _errorMessage;

  Future<void> _pickAndPlayFile() async {
    if (_isPicking) return;
    try {
      setState(() {
        _isPicking = true;
        _errorMessage = null;
      });

      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: false,
      );

      if (!mounted) return;
      final filePath =
          result != null && result.files.isNotEmpty ? result.files.first.path : null;
      if (filePath != null && filePath.isNotEmpty) {
        await _openPlayback(filePath);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = S.of(context).playerFilePickError(e.toString());
      });
    } finally {
      if (mounted) {
        setState(() => _isPicking = false);
      }
    }
  }

  Future<void> _openPlayback(String target, {String? customTitle}) async {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return;

    final isNetwork = trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('rtsp://') ||
        trimmed.startsWith('rtmp://');

    final playbackUrl =
        isNetwork ? trimmed : Uri.file(trimmed).toString();
    final fileName = customTitle ??
        (isNetwork
            ? (Uri.tryParse(trimmed)?.pathSegments.lastWhere(
                  (s) => s.isNotEmpty,
                  orElse: () => trimmed,
                ) ??
                trimmed)
            : trimmed.split(Platform.pathSeparator).last);

    setState(() {
      _recentFiles.remove(trimmed);
      _recentFiles.insert(0, trimmed);
      if (_recentFiles.length > 8) {
        _recentFiles.removeLast();
      }
    });

    try {
      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: playbackUrl,
        title: fileName.isEmpty ? 'BovaPlayer' : fileName,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = S.of(context).playerPlayFailed(e.toString());
      });
    }
  }

  Future<void> _showOpenUrlDialog() async {
    final controller = TextEditingController();
    final scheme = Theme.of(context).colorScheme;
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
        ),
        title: const Text('打开网络视频链接'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'https://... 或 rtsp://...',
              prefixIcon: Icon(Icons.link_rounded, color: scheme.primary),
            ),
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(S.of(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(S.of(context).discoverOpen),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url != null && url.trim().isNotEmpty && mounted) {
      await _openPlayback(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = S.of(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(DesignSystem.space6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BovaCard(
                  padding: const EdgeInsets.all(DesignSystem.space8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.primary.withValues(alpha: 0.12),
                        ),
                        child: Icon(
                          Icons.play_circle_outline_rounded,
                          size: 48,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space5),
                      Text(
                        l.playerNoVideo,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: DesignSystem.textXl,
                          fontWeight: DesignSystem.weightSemibold,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space2),
                      Text(
                        '支持本地视频文件与网络流直链，将自动启用双引擎硬解、快捷键与弹幕支持',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: scheme.onSurface.withValues(alpha: 0.6),
                          fontSize: DesignSystem.textSm,
                          height: 1.5,
                        ),
                      ),
                      if (_errorMessage != null) ...[
                        const SizedBox(height: DesignSystem.space4),
                        Container(
                          padding: const EdgeInsets.all(DesignSystem.space3),
                          decoration: BoxDecoration(
                            color: scheme.error.withValues(alpha: 0.1),
                            borderRadius:
                                BorderRadius.circular(DesignSystem.radiusMd),
                          ),
                          child: Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: scheme.error,
                              fontSize: DesignSystem.textSm,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: DesignSystem.space6),
                      Wrap(
                        spacing: DesignSystem.space3,
                        runSpacing: DesignSystem.space3,
                        alignment: WrapAlignment.center,
                        children: [
                          BovaButton(
                            text: l.playerSelectFile,
                            icon: Icons.folder_open_rounded,
                            isLoading: _isPicking,
                            onPressed: _isPicking ? null : _pickAndPlayFile,
                          ),
                          BovaButton(
                            text: '打开网络链接',
                            icon: Icons.link_rounded,
                            style: BovaButtonStyle.secondary,
                            onPressed: _showOpenUrlDialog,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_recentFiles.isNotEmpty) ...[
                  const SizedBox(height: DesignSystem.space5),
                  Text(
                    '最近打开',
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      fontWeight: DesignSystem.weightSemibold,
                      color: scheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(height: DesignSystem.space3),
                  ..._recentFiles.map((item) {
                    final name = item.split(Platform.pathSeparator).last;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: DesignSystem.space2),
                      child: BovaCard(
                        onTap: () => _openPlayback(item),
                        padding: const EdgeInsets.symmetric(
                          horizontal: DesignSystem.space4,
                          vertical: DesignSystem.space3,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.movie_outlined,
                              color: scheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: DesignSystem.space3),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.onSurface,
                                      fontSize: DesignSystem.textSm,
                                      fontWeight: DesignSystem.weightMedium,
                                    ),
                                  ),
                                  Text(
                                    item,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.48),
                                      fontSize: DesignSystem.textXs,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.play_arrow_rounded,
                              color: scheme.onSurface.withValues(alpha: 0.6),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
