import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_button.dart';

/// Shared by the first-run, search, saved items and retry screens.
///
/// The artwork is decorative: it is drawn from theme colors so it follows the
/// brand rose accent and dark mode without adding images or network requests.
class DiscoverEmptyState extends StatelessWidget {
  const DiscoverEmptyState({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon = CupertinoIcons.search,
    this.actionKey,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.secondaryLabel,
    this.secondaryIcon,
    this.onSecondary,
    this.secondaryKey,
    this.tone = DiscoverEmptyTone.neutral,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Key? actionKey;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;
  final Key? secondaryKey;
  final DiscoverEmptyTone tone;

  bool get _isWelcome => tone == DiscoverEmptyTone.welcome;

  static const double _minWelcomeWidth = 760;
  static const double _inlineAspect = 1.25;

  /// A rough intrinsic height used when this state is placed inside a
  /// [SliverFillRemaining] (`hasScrollBody: false`).
  ///
  /// The sliver asks its child for [RenderBox.getMaxIntrinsicHeight] before
  /// laying it out, and a [LayoutBuilder] cannot answer that question. This
  /// estimate lets the sliver pick a content extent while the actual layout
  /// still runs through the normal [LayoutBuilder] path.
  static double estimateIntrinsicHeight(double width) {
    if (width <= 0 || !width.isFinite) return 360;
    final inline = width >= _minWelcomeWidth && width > _inlineAspect * 520;
    return inline ? 200 : 360;
  }

  @override
  Widget build(BuildContext context) {
    return _IntrinsicHeightFallback(
      estimate: estimateIntrinsicHeight,
      child: _DiscoverEmptyStateBody(
        title: title,
        subtitle: subtitle,
        icon: icon,
        actionKey: actionKey,
        actionLabel: actionLabel,
        actionIcon: actionIcon,
        onAction: onAction,
        secondaryLabel: secondaryLabel,
        secondaryIcon: secondaryIcon,
        onSecondary: onSecondary,
        secondaryKey: secondaryKey,
        tone: tone,
        isWelcome: _isWelcome,
      ),
    );
  }
}

enum DiscoverEmptyTone { neutral, welcome, error }

/// Reports a finite intrinsic height for children whose layout is driven by
/// [_DiscoverEmptyStateBody]'s [LayoutBuilder], which cannot answer intrinsic
/// queries itself.
class _IntrinsicHeightFallback extends SingleChildRenderObjectWidget {
  const _IntrinsicHeightFallback({
    required this.estimate,
    required super.child,
  });

  final double Function(double width) estimate;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderIntrinsicHeightFallback(estimate);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderIntrinsicHeightFallback renderObject,
  ) {
    renderObject.estimate = estimate;
  }
}

class _RenderIntrinsicHeightFallback extends RenderProxyBox {
  _RenderIntrinsicHeightFallback(this.estimate);

  double Function(double width) estimate;

  @override
  double computeMinIntrinsicHeight(double width) => estimate(width);

  @override
  double computeMaxIntrinsicHeight(double width) => estimate(width);
}

class _DiscoverEmptyStateBody extends StatelessWidget {
  const _DiscoverEmptyStateBody({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.actionKey,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
    required this.secondaryLabel,
    required this.secondaryIcon,
    required this.onSecondary,
    required this.secondaryKey,
    required this.tone,
    required this.isWelcome,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Key? actionKey;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;
  final Key? secondaryKey;
  final DiscoverEmptyTone tone;
  final bool isWelcome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    final scaler = media.textScaler;
    final bottomInset = media.viewPadding.bottom > media.padding.bottom
        ? media.viewPadding.bottom - media.padding.bottom
        : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height =
            constraints.hasBoundedHeight ? constraints.maxHeight : 520.0;
        final compactHeight = height.isFinite && height < 500;
        final narrow = width < 380;
        final inline = width >= DiscoverEmptyState._minWelcomeWidth &&
            width > height * DiscoverEmptyState._inlineAspect;

        final horizontal = width < 360
            ? 16.0
            : narrow
                ? 20.0
                : isWelcome
                    ? (width >= 720 ? 40.0 : 28.0)
                    : (width >= 720 ? 32.0 : 24.0);
        final vertical = compactHeight ? 20.0 : (isWelcome ? 40.0 : 32.0);
        final artSize = isWelcome
            ? (compactHeight
                ? 128.0
                : (width < 330 ? 148.0 : (narrow ? 168.0 : 204.0)))
            : (compactHeight ? 92.0 : (narrow ? 112.0 : 132.0));

        final headingStyle = (isWelcome
                ? theme.textTheme.headlineLarge
                : theme.textTheme.headlineMedium)
            ?.copyWith(
          fontFamily: DesignSystem.displayFontFamily,
          fontWeight: DesignSystem.weightBold,
          letterSpacing: -0.45,
          color: scheme.onSurface,
        );
        final bodyStyle =
            (theme.textTheme.bodyLarge ?? const TextStyle()).copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.45,
        );

        final art = ExcludeSemantics(
          child: _DiscoverEmptyArt(
            icon: icon,
            tone: tone,
            size: artSize,
          ),
        );

        final buttonSize = isWelcome && !compactHeight
            ? BovaButtonSize.large
            : BovaButtonSize.medium;

        final hasPrimaryAction = actionLabel != null && onAction != null;
        final hasSecondaryAction =
            secondaryLabel != null && onSecondary != null;
        final hasActions = hasPrimaryAction || hasSecondaryAction;

        final actions = Wrap(
          alignment: inline ? WrapAlignment.start : WrapAlignment.center,
          runAlignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: [
            if (hasPrimaryAction)
              BovaButton(
                key: actionKey,
                text: actionLabel!,
                icon: actionIcon,
                size: buttonSize,
                onPressed: onAction,
              ),
            if (hasSecondaryAction)
              BovaButton(
                key: secondaryKey,
                text: secondaryLabel!,
                icon: secondaryIcon,
                style: isWelcome
                    ? BovaButtonStyle.secondary
                    : BovaButtonStyle.ghost,
                size: buttonSize,
                onPressed: onSecondary,
              ),
          ],
        );

        final copy = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              inline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: inline ? TextAlign.start : TextAlign.center,
                style: headingStyle,
              ),
            ),
            SizedBox(height: scaler.scale(8)),
            Text(
              subtitle,
              textAlign: inline ? TextAlign.start : TextAlign.center,
              style: bodyStyle,
            ),
          ],
        );

        final content = ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: inline ? 620 : (isWelcome ? 460 : 420),
          ),
          child: inline
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    art,
                    const SizedBox(width: 32),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          copy,
                          if (hasActions) ...[
                            const SizedBox(height: 22),
                            actions,
                          ],
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    art,
                    SizedBox(height: compactHeight ? 14 : 22),
                    copy,
                    if (hasActions) ...[
                      SizedBox(height: compactHeight ? 16 : 24),
                      actions,
                    ],
                  ],
                ),
        );

        return Center(
          child: SingleChildScrollView(
            primary: false,
            physics: const BouncingScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              horizontal,
              vertical,
              horizontal,
              vertical + bottomInset,
            ),
            child: Semantics(
              container: true,
              child: content,
            ),
          ),
        );
      },
    );
  }
}

/// A small, abstract film-ticket illustration built from theme colors.
///
/// It stays flat like a native system glyph but gives the first-run screen a
/// recognizable shape: two slightly misaligned ticket cards with sprocket
/// holes and a soft rose glow, on top of a subtle concentric halo.
class _DiscoverEmptyArt extends StatelessWidget {
  const _DiscoverEmptyArt({
    required this.icon,
    required this.tone,
    required this.size,
  });

  final IconData icon;
  final DiscoverEmptyTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent =
        tone == DiscoverEmptyTone.error ? scheme.error : scheme.primary;
    final onAccent =
        tone == DiscoverEmptyTone.error ? scheme.onError : scheme.onPrimary;
    final isDark = theme.brightness == Brightness.dark;
    final glowAlpha = isDark ? 0.20 : 0.12;
    final shadowAlpha = isDark ? 0.40 : 0.14;

    final cardWidth = size * 0.62;
    final cardHeight = size * 0.72;
    final radius = BorderRadius.circular(size * 0.105);

    Widget sprocketRow({required bool top}) {
      return Positioned(
        left: size * 0.09,
        right: size * 0.09,
        top: top ? size * 0.055 : null,
        bottom: top ? null : size * 0.055,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(
            5,
            (_) => Container(
              width: size * 0.045,
              height: size * 0.032,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.38 : 0.26),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      );
    }

    Widget ticket({
      required double rotate,
      required double opacity,
      required bool primaryCard,
      required bool withSprockets,
    }) {
      return Transform.translate(
        offset: Offset(
          primaryCard ? size * 0.055 : -size * 0.065,
          primaryCard ? size * 0.025 : -size * 0.035,
        ),
        child: Transform.rotate(
          angle: rotate,
          child: Opacity(
            opacity: opacity,
            child: Container(
              width: cardWidth,
              height: cardHeight,
              decoration: BoxDecoration(
                color: primaryCard
                    ? Color.alphaBlend(
                        accent.withValues(alpha: isDark ? 0.16 : 0.08),
                        isDark ? scheme.surfaceContainerHighest : Colors.white,
                      )
                    : accent.withValues(alpha: isDark ? 0.24 : 0.14),
                borderRadius: radius,
                border: Border.all(
                  color: accent.withValues(alpha: primaryCard ? 0.34 : 0.20),
                  width: 1,
                ),
                boxShadow: primaryCard
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: shadowAlpha),
                          blurRadius: size * 0.13,
                          offset: Offset(0, size * 0.055),
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                children: [
                  if (withSprockets) sprocketRow(top: true),
                  if (withSprockets) sprocketRow(top: false),
                  if (withSprockets)
                    Positioned(
                      left: size * 0.17,
                      right: size * 0.17,
                      top: size * 0.17,
                      bottom: size * 0.17,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: accent.withValues(alpha: 0.16),
                            width: 1,
                          ),
                          borderRadius: BorderRadius.circular(size * 0.04),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  accent.withValues(alpha: glowAlpha),
                  accent.withValues(alpha: 0),
                ],
                stops: const [0, 1],
              ),
            ),
            child: SizedBox.square(dimension: size),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: accent.withValues(alpha: isDark ? 0.10 : 0.12),
              ),
            ),
            child: SizedBox.square(dimension: size * 0.80),
          ),
          ticket(
            rotate: -0.16,
            opacity: 0.9,
            primaryCard: false,
            withSprockets: false,
          ),
          ticket(
            rotate: 0.07,
            opacity: 1,
            primaryCard: true,
            withSprockets: true,
          ),
          Container(
            width: size * 0.23,
            height: size * 0.23,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent,
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.35),
                  blurRadius: size * 0.10,
                  offset: Offset(0, size * 0.03),
                ),
              ],
            ),
            child: Icon(
              icon,
              size: size * 0.12,
              color: onAccent,
            ),
          ),
        ],
      ),
    );
  }
}
