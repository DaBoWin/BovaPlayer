import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/tmdb_media_item.dart';
import 'discover_bookmark_button.dart';

class DiscoverFeaturedHero extends StatelessWidget {
  const DiscoverFeaturedHero({
    super.key,
    required this.item,
    required this.backdropUrl,
    required this.onPrimaryAction,
    this.compactLayout = false,
    this.onSecondaryAction,
    this.secondaryActive = false,
    this.quickPlayButtons = const [],
  });

  final TmdbMediaItem item;
  final String backdropUrl;
  final VoidCallback onPrimaryAction;
  final bool compactLayout;
  final VoidCallback? onSecondaryAction;
  final bool secondaryActive;
  final List<Widget> quickPlayButtons;

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final mediaLabel = switch (item.mediaType) {
      'tv' => isZh ? '剧集' : 'Series',
      'movie' => isZh ? '电影' : 'Movie',
      _ => item.mediaLabel,
    };
    final meta = [
      mediaLabel,
      if (item.year.isNotEmpty) item.year,
      if (item.voteAverage > 0) '★ ${item.voteAverage.toStringAsFixed(1)}',
    ].join('  ·  ');

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final compact = compactLayout || width < 680;
      final inset = compact ? 20.0 : (width * 0.04).clamp(28.0, 56.0);
      final height = compact
          ? (width * 1.05).clamp(340.0, 420.0)
          : (width * 0.38).clamp(360.0, 510.0);
      final titleSize = compact ? 34.0 : (width * 0.047).clamp(40.0, 58.0);
      final radius = BorderRadius.circular(compact ? 20 : 24);

      return ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: const Color(0xFF17171E),
                child: backdropUrl.isEmpty
                    ? const _HeroFallback()
                    : Image.network(
                        backdropUrl,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0.25, 0),
                        excludeFromSemantics: true,
                        errorBuilder: (_, __, ___) => const _HeroFallback(),
                      ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin:
                        compact ? Alignment.bottomCenter : Alignment.centerLeft,
                    end: compact ? Alignment.topCenter : Alignment.centerRight,
                    stops: const [0, 0.48, 1],
                    colors: const [
                      Color(0xEB07070A),
                      Color(0x9407070A),
                      Color(0x0007070A)
                    ],
                  ),
                ),
              ),
            ),
            if (!compact)
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.center,
                      colors: [Color(0x73000000), Colors.transparent],
                    ),
                  ),
                ),
              ),
            // A minimum rather than fixed height keeps actions reachable with large text.
            Container(
              width: double.infinity,
              constraints: BoxConstraints(minHeight: height),
              padding: EdgeInsets.all(inset),
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: compact ? width : (width * 0.51).clamp(380, 580)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(CupertinoIcons.sparkles,
                            color: Colors.white, size: 16),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(l.discoverFeatured,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                height: 1.3,
                              )),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: DesignSystem.displayFontFamily,
                          color: Colors.white,
                          fontSize: titleSize,
                          height: 1.1,
                          fontWeight: FontWeight.w700,
                          letterSpacing: isZh ? 0 : -0.85,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(meta,
                        style: const TextStyle(
                          color: Color(0xFFF5F5F7),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        )),
                    if (item.overview.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        item.overview,
                        maxLines: compact ? 2 : 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: const Color(0xE6FFFFFF),
                            fontSize: compact ? 14 : 16,
                            height: 1.45),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: onPrimaryAction,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(126, 46),
                            visualDensity: VisualDensity.standard,
                            backgroundColor: Colors.white,
                            foregroundColor: DesignSystem.neutral900,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 22, vertical: 10),
                            textStyle: DesignSystem.buttonText(FontWeight.w600),
                          ),
                          icon: const Icon(CupertinoIcons.play_fill, size: 17),
                          label: Text(
                              compact ? l.discoverOpen : l.discoverExplore),
                        ),
                        if (onSecondaryAction != null)
                          DiscoverBookmarkButton(
                            size: 46,
                            isActive: secondaryActive,
                            onTap: onSecondaryAction!,
                          ),
                      ],
                    ),
                    if (quickPlayButtons.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: quickPlayButtons),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _HeroFallback extends StatelessWidget {
  const _HeroFallback();

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.65, -0.42),
          radius: 1.15,
          colors: [
            accent.withValues(alpha: 0.58),
            const Color(0xFF282033),
            const Color(0xFF15151B)
          ],
        ),
      ),
      child: const Align(
        alignment: Alignment(0.8, -0.62),
        child: Icon(CupertinoIcons.film, color: Color(0x25FFFFFF), size: 148),
      ),
    );
  }
}
