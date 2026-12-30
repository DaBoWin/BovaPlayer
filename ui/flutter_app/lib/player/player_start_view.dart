import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../core/widgets/bova_button.dart';
import '../l10n/generated/app_localizations.dart';

/// Local and network playback share one entry point, regardless of the engine.
class PlayerStartView extends StatelessWidget {
  const PlayerStartView({
    super.key,
    required this.isPicking,
    required this.errorMessage,
    required this.recentFiles,
    required this.onPickFile,
    required this.onOpen,
    this.mobile = false,
  });

  final bool isPicking;
  final String? errorMessage;
  final List<String> recentFiles;
  final VoidCallback onPickFile;
  final ValueChanged<String> onOpen;
  final bool mobile;

  Future<void> _openLink(BuildContext context) async {
    final link = await showDialog<String>(
      context: context,
      builder: (_) => const _OpenLinkDialog(),
    );
    if (context.mounted && link != null) onOpen(link);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = S.of(context);
    final media = MediaQuery.of(context);
    final bottomInset = mobile
        ? media.padding.bottom + media.viewInsets.bottom
        : media.padding.bottom;
    return LayoutBuilder(builder: (context, constraints) {
      // Breakpoints follow the space this view actually receives, not the
      // window: a desktop player pane or a phone in landscape can be narrower
      // than the screen that hosts it.
      final compactHeight = constraints.maxHeight < 480;
      final stackActions = constraints.maxWidth < 400;
      final horizontalPadding = constraints.maxWidth < 360 ? 16.0 : 24.0;
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              horizontalPadding, 24, horizontalPadding, 24 + bottomInset),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(CupertinoIcons.play_rectangle_fill,
                    size: compactHeight ? 56 : 80, color: scheme.primary),
                SizedBox(height: compactHeight ? 8 : 16),
                Text(
                  l.playerNoVideo,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displayMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  l.playerOpenHint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (errorMessage != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      errorMessage!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.error),
                    ),
                  ),
                ],
                SizedBox(height: compactHeight ? 16 : 24),
                _actions(context, l, narrow: stackActions),
                if (recentFiles.isNotEmpty) ...[
                  SizedBox(height: compactHeight ? 24 : 32),
                  Semantics(
                    header: true,
                    child:
                        Text(l.playerRecent, style: theme.textTheme.titleLarge),
                  ),
                  const SizedBox(height: 10),
                  _recentList(context),
                ],
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _actions(BuildContext context, S l, {required bool narrow}) {
    final children = [
      BovaButton(
        text: l.playerSelectFile,
        icon: CupertinoIcons.folder_fill,
        isFullWidth: narrow,
        isLoading: isPicking,
        onPressed: onPickFile,
      ),
      BovaButton(
        text: l.playerOpenLink,
        icon: CupertinoIcons.link,
        isFullWidth: narrow,
        style: BovaButtonStyle.secondary,
        onPressed: isPicking ? null : () => _openLink(context),
      ),
    ];
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            children[i],
          ],
        ],
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      alignment: WrapAlignment.center,
      children: children,
    );
  }

  Widget _recentList(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cardShape = theme.cardTheme.shape;
    final cardSide =
        cardShape is OutlinedBorder && cardShape.side != BorderSide.none
            ? cardShape.side
            : BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
                width: 0.5,
              );
    return Material(
      color: theme.cardTheme.color ?? scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: cardSide,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < recentFiles.length; i++) ...[
            if (i > 0)
              Divider(
                indent: 62,
                height: 1,
                thickness: 0.5,
                color: scheme.onSurface.withValues(alpha: 0.12),
              ),
            _recentTile(context, recentFiles[i]),
          ],
        ],
      ),
    );
  }

  Widget _recentTile(BuildContext context, String target) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = _RecentEntry.from(target);
    return Semantics(
      button: true,
      label: entry.name,
      hint: entry.detail,
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onOpen(target),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                      entry.network ? CupertinoIcons.link : CupertinoIcons.film,
                      size: 17,
                      color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entry.detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(CupertinoIcons.play_circle,
                    size: 22, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether [raw] is a network target the player backends can open.
///
/// Only HTTP, HTTPS, RTSP and RTMP links with a host are accepted. Anything
/// else (a bare path, a file URI, a malformed URL) is a local file or garbage.
bool isPlayerNetworkTarget(String raw) {
  final trimmed = raw.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return false;
  // Uri.host percent-encodes characters that can never appear in a host, so a
  // space or other stray character would otherwise slip through as a host.
  final authority = uri.authority;
  final hostAndPort = authority.split('@').last;
  final hostPart = hostAndPort.startsWith('[')
      ? hostAndPort.split(']').first.substring(1)
      : hostAndPort.split(':').first;
  if (hostPart.isEmpty ||
      hostPart.contains('%') ||
      hostPart.contains(RegExp(r'\s'))) {
    return false;
  }
  switch (uri.scheme.toLowerCase()) {
    case 'http':
    case 'https':
    case 'rtsp':
    case 'rtmp':
      return true;
    default:
      return false;
  }
}

/// Short, safe display name for a playback target.
///
/// Network links never show their query string, fragment or user info; files
/// show their base name. The full target is kept separately for playback.
String playerDisplayName(String raw) {
  final trimmed = raw.trim();
  if (isPlayerNetworkTarget(trimmed)) {
    return _RecentEntry.from(trimmed).name;
  }
  final withoutQuery = trimmed.split(RegExp(r'[?#]')).first;
  final name = withoutQuery.split(RegExp(r'[\\/]')).last;
  return name.isEmpty ? trimmed : name;
}

/// Display name and secondary line for a recent entry, free of query strings,
/// fragments and credentials that a URL may carry.
class _RecentEntry {
  const _RecentEntry({
    required this.name,
    required this.detail,
    required this.network,
  });

  final String name;
  final String detail;
  final bool network;

  factory _RecentEntry.from(String target) {
    final trimmed = target.trim();
    if (isPlayerNetworkTarget(trimmed)) {
      final uri = Uri.parse(trimmed);
      final segment = _lastSegment(uri.pathSegments);
      final name = segment.isEmpty ? uri.host : _decode(segment);
      final scheme = uri.scheme.toLowerCase();
      final defaultPort = switch (scheme) {
        'http' => 80,
        'https' => 443,
        'rtsp' => 554,
        'rtmp' => 1935,
        _ => null,
      };
      final port = uri.hasPort && uri.port != defaultPort ? ':${uri.port}' : '';
      return _RecentEntry(
        name: name,
        detail: '${uri.host}$port',
        network: true,
      );
    }
    // Strip any query/fragment that leaked into a path before taking the name.
    final withoutQuery = trimmed.split(RegExp(r'[?#]')).first;
    final name = withoutQuery.split(RegExp(r'[\\/]')).last;
    return _RecentEntry(
      name: name.isEmpty ? trimmed : name,
      detail: trimmed,
      network: false,
    );
  }

  static String _lastSegment(List<String> segments) {
    for (var i = segments.length - 1; i >= 0; i--) {
      if (segments[i].isNotEmpty) return segments[i];
    }
    return '';
  }

  static String _decode(String value) {
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return value;
    }
  }
}

class _OpenLinkDialog extends StatefulWidget {
  const _OpenLinkDialog();

  @override
  State<_OpenLinkDialog> createState() => _OpenLinkDialogState();
}

class _OpenLinkDialogState extends State<_OpenLinkDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    if (!isPlayerNetworkTarget(value)) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.pop(context, value);
  }

  void _clear() {
    _controller.clear();
    setState(() => _invalid = false);
  }

  void _onChanged(String _) {
    setState(() {
      if (_invalid) _invalid = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = S.of(context);
    final hasText = _controller.text.isNotEmpty;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(20),
      title: Text(l.playerOpenLink),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              style:
                  theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: l.playerLinkHint,
                prefixIcon: Icon(CupertinoIcons.link,
                    size: 20, color: scheme.onSurfaceVariant),
                suffixIcon: hasText
                    ? Semantics(
                        button: true,
                        label: l.cancel,
                        excludeSemantics: true,
                        child: IconButton(
                          onPressed: _clear,
                          tooltip: l.cancel,
                          constraints:
                              const BoxConstraints(minWidth: 44, minHeight: 44),
                          icon: Icon(CupertinoIcons.clear_circled_solid,
                              size: 18, color: scheme.onSurfaceVariant),
                        ),
                      )
                    : null,
              ),
              onChanged: _onChanged,
              onSubmitted: (_) => _submit(),
            ),
            if (_invalid) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(CupertinoIcons.exclamationmark_circle,
                        size: 16, color: scheme.error),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l.playerInvalidLink,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: Text(l.discoverOpen),
        ),
      ],
    );
  }
}
