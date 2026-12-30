import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'player/player_start_view.dart';
import 'l10n/generated/app_localizations.dart';
import 'player_window/desktop_player_window.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _maxRecent = 6;

  final List<String> _recentFiles = [];
  bool _isPicking = false;
  bool _isOpening = false;
  String? _errorMessage;

  Future<void> _pickAndPlayFile() async {
    if (_isPicking || _isOpening) return;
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
      final filePath = result != null && result.files.isNotEmpty
          ? result.files.first.path
          : null;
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

  Future<void> _openPlayback(String target) async {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return;
    // Never start the same target twice while its launch is still in flight.
    if (_isOpening) return;

    final isNetwork = isPlayerNetworkTarget(trimmed);
    final playbackUrl = isNetwork ? trimmed : Uri.file(trimmed).toString();
    final title = playerDisplayName(trimmed);

    setState(() {
      _isOpening = true;
      _errorMessage = null;
      // Re-opening an entry moves it to the top instead of duplicating it.
      _recentFiles.removeWhere((entry) => entry == trimmed);
      _recentFiles.insert(0, trimmed);
      if (_recentFiles.length > _maxRecent) {
        _recentFiles.removeRange(_maxRecent, _recentFiles.length);
      }
    });

    try {
      await DesktopPlayerLauncher.openPlayer(
        context: context,
        url: playbackUrl,
        title: title.isEmpty ? 'BovaPlayer' : title,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = S.of(context).playerPlayFailed(e.toString());
      });
    } finally {
      if (mounted) {
        setState(() => _isOpening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PlayerStartView(
      isPicking: _isPicking,
      errorMessage: _errorMessage,
      recentFiles: _recentFiles,
      onPickFile: _pickAndPlayFile,
      onOpen: _openPlayback,
      mobile: true,
    );
  }
}
