import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../models/tmdb_media_item.dart';

/// Shared sliver for the wall, search and bookmarks. Size captions using the
/// actual text scaler rather than reserving a fixed desktop-sized row.
class DiscoverPosterGrid extends StatelessWidget {
  const DiscoverPosterGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.hasQuickPlay = true,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final bool hasQuickPlay;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(builder: (context, constraints) {
      final width = constraints.crossAxisExtent;
      final gap = width < 600 ? 12.0 : 18.0;
      final columns = width < 260
          ? 1
          : width < 510
              ? 2
              : (width / 195).round().clamp(3, 10);
      final cardWidth = (width - (columns - 1) * gap) / columns;
      return SliverGrid.builder(
        itemCount: itemCount,
        itemBuilder: itemBuilder,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: gap,
          mainAxisSpacing: 20,
          mainAxisExtent: DiscoverPosterCard.extent(context, cardWidth,
              hasQuickPlay: hasQuickPlay),
        ),
      );
    });
  }
}

class DiscoverPosterCard extends StatefulWidget {
  const DiscoverPosterCard({
    super.key,
    required this.item,
    required this.posterUrl,
    this.width,
    this.onTap,
    this.quickPlayButtons = const [],
    this.overlayAction,
    this.overlayBadge,
    this.overlayActionAlwaysVisible = false,
  });

  final TmdbMediaItem item;
  final String posterUrl;
  final double? width;
  final VoidCallback? onTap;
  final List<Widget> quickPlayButtons;
  final Widget? overlayAction;
  final Widget? overlayBadge;
  final bool overlayActionAlwaysVisible;

  static const aspectRatio = 0.704;

  static double extent(BuildContext context, double width,
      {required bool hasQuickPlay}) {
    final scaler = MediaQuery.textScalerOf(context);
    return width / aspectRatio +
        14 +
        scaler.scale(15) * 1.3 +
        scaler.scale(13) * 1.3 +
        (hasQuickPlay ? 46 : 0);
  }

  @override
  State<DiscoverPosterCard> createState() => _DiscoverPosterCardState();
}

class _DiscoverPosterCardState extends State<DiscoverPosterCard> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isZh = Localizations.localeOf(context).languageCode == 'zh';
    final mediaLabel = switch (widget.item.mediaType) {
      'tv' => isZh ? '剧集' : 'Series',
      'movie' => isZh ? '电影' : 'Movie',
      _ => widget.item.mediaLabel,
    };
    final meta = [if (widget.item.year.isNotEmpty) widget.item.year, mediaLabel]
        .join(' · ');
    final radius = BorderRadius.circular(12);
    final highlighted = _hovered || _focused;
    final duration = DesignSystem.motion(context);
    return SizedBox(
      width: widget.width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onHover: (value) => setState(() => _hovered = value),
              onFocusChange: (value) => setState(() => _focused = value),
              onHighlightChanged: (value) => setState(() => _pressed = value),
              borderRadius: radius,
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedScale(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    scale: _pressed ? 0.975 : 1,
                    child: AnimatedContainer(
                      duration: duration,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: radius,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: highlighted ? 0.20 : 0.09),
                            blurRadius: highlighted ? 16 : 6,
                            offset: Offset(0, highlighted ? 6 : 2),
                          ),
                        ],
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(
                          color: _focused
                              ? scheme.primary
                              : scheme.onSurface.withValues(alpha: 0.10),
                          width: _focused ? 2.5 : 0.5,
                        ),
                      ),
                      child: AspectRatio(
                        aspectRatio: DiscoverPosterCard.aspectRatio,
                        child: ClipRRect(
                          borderRadius: radius,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              AnimatedScale(
                                duration: DesignSystem.motion(
                                    context, DesignSystem.durationNormal),
                                curve: Curves.easeOutCubic,
                                scale: highlighted ? 1.045 : 1,
                                child: widget.posterUrl.isEmpty
                                    ? const _PosterFallback()
                                    : Image.network(
                                        widget.posterUrl,
                                        fit: BoxFit.cover,
                                        excludeFromSemantics: true,
                                        errorBuilder: (_, __, ___) =>
                                            const _PosterFallback(),
                                      ),
                              ),
                              if (widget.overlayBadge != null)
                                Positioned(
                                  left: 8,
                                  right: 8,
                                  bottom: 8,
                                  child: Align(
                                      alignment: Alignment.bottomRight,
                                      child: widget.overlayBadge!),
                                ),
                              if (widget.overlayAction != null)
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: AnimatedOpacity(
                                    duration: duration,
                                    opacity: highlighted ||
                                            widget.overlayActionAlwaysVisible
                                        ? 1
                                        : 0.9,
                                    child: widget.overlayAction!,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    widget.item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          for (final button in widget.quickPlayButtons) ...[
            const SizedBox(height: 8),
            button,
          ],
        ],
      ),
    );
  }
}

class _PosterFallback extends StatelessWidget {
  const _PosterFallback();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: 0.09),
            scheme.onSurface.withValues(alpha: 0.06)
          ],
        ),
      ),
      child:
          Icon(CupertinoIcons.film, color: scheme.onSurfaceVariant, size: 34),
    );
  }
}
