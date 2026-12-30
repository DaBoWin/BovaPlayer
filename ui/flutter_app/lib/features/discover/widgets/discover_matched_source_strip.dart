import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../services/discover_library_resolver_service.dart';
import 'discover_latency_indicator.dart';

class DiscoverMatchedSourceStrip extends StatefulWidget {
  const DiscoverMatchedSourceStrip({
    super.key,
    required this.matches,
    required this.onTap,
    this.height = 36,
    this.chipMaxWidth = 188,
  });

  final List<DiscoverLibraryMatch> matches;
  final Future<void> Function(DiscoverLibraryMatch match) onTap;
  final double height;
  final double chipMaxWidth;

  @override
  State<DiscoverMatchedSourceStrip> createState() =>
      _DiscoverMatchedSourceStripState();
}

class _DiscoverMatchedSourceStripState
    extends State<DiscoverMatchedSourceStrip> {
  bool _isCoolingDown = false;
  static const Duration _cooldownDuration = Duration(milliseconds: 1200);

  Future<void> _handleTap(DiscoverLibraryMatch match) async {
    if (_isCoolingDown) return;
    setState(() => _isCoolingDown = true);
    try {
      await widget.onTap(match);
    } finally {
      if (mounted) {
        Future<void>.delayed(_cooldownDuration, () {
          if (!mounted) return;
          setState(() => _isCoolingDown = false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.matches.isEmpty) {
      return const SizedBox.shrink();
    }

    final primaryMatch = widget.matches.first;
    final hasMore = widget.matches.length > 1;

    return SizedBox(
      width: double.infinity,
      height: widget.height,
      child: Opacity(
        opacity: _isCoolingDown ? 0.68 : 1,
        child: Row(
          children: [
            Expanded(
              child: _DiscoverSourceChip(
                label: primaryMatch.source.name,
                latencyMs: primaryMatch.responseTimeMs,
                maxWidth: widget.chipMaxWidth,
                isCoolingDown: _isCoolingDown,
                onTap: () => _handleTap(primaryMatch),
              ),
            ),
            if (hasMore) ...[
              const SizedBox(width: 8),
              _DiscoverSourceMenuButton(
                matches: widget.matches,
                hiddenCount: widget.matches.length - 1,
                isCoolingDown: _isCoolingDown,
                onSelected: _handleTap,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DiscoverSourceChip extends StatelessWidget {
  const _DiscoverSourceChip({
    required this.label,
    required this.latencyMs,
    required this.maxWidth,
    required this.onTap,
    required this.isCoolingDown,
  });

  final String label;
  final int? latencyMs;
  final double maxWidth;
  final VoidCallback onTap;
  final bool isCoolingDown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Material(
        color: scheme.onSurface.withValues(alpha: 0.06),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: isCoolingDown ? null : onTap,
          child: Container(
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Row(
              children: [
                Icon(Icons.play_arrow_rounded, size: 18, color: scheme.primary),
                const SizedBox(width: 4),
                Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall)),
                const SizedBox(width: 4),
                DiscoverLatencyIndicator(latencyMs: latencyMs, compact: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DiscoverSourceMenuButton extends StatelessWidget {
  const _DiscoverSourceMenuButton({
    required this.matches,
    required this.hiddenCount,
    required this.onSelected,
    required this.isCoolingDown,
  });

  final List<DiscoverLibraryMatch> matches;
  final int hiddenCount;
  final Future<void> Function(DiscoverLibraryMatch match) onSelected;
  final bool isCoolingDown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<DiscoverLibraryMatch>(
      enabled: !isCoolingDown,
      tooltip: S.of(context).discoverExpandSources(hiddenCount),
      onSelected: onSelected,
      color: scheme.surface,
      elevation: 6,
      constraints:
          const BoxConstraints(minWidth: 220, maxWidth: 260, maxHeight: 280),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      padding: EdgeInsets.zero,
      itemBuilder: (context) => [
        for (final match in matches)
          PopupMenuItem<DiscoverLibraryMatch>(
            value: match,
            height: 44,
            child: _DiscoverSourceMenuItem(match: match),
          ),
      ],
      child: Container(
        alignment: Alignment.center,
        width: 36,
        decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: 0.06),
            shape: BoxShape.circle),
        child:
            Icon(Icons.more_horiz_rounded, size: 19, color: scheme.onSurface),
      ),
    );
  }
}

class _DiscoverSourceMenuItem extends StatelessWidget {
  const _DiscoverSourceMenuItem({required this.match});

  final DiscoverLibraryMatch match;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final scheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Icon(
          Icons.play_circle_fill_rounded,
          size: 15,
          color: accent,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            match.source.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightSemibold,
              color: scheme.onSurface,
              letterSpacing: 0,
            ),
          ),
        ),
        const SizedBox(width: 8),
        DiscoverLatencyIndicator(
          latencyMs: match.responseTimeMs,
          compact: true,
        ),
      ],
    );
  }
}
