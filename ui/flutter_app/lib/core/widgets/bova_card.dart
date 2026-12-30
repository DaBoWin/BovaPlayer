import 'package:flutter/material.dart';

import '../theme/design_system.dart';

/// BovaPlayer 卡片组件
///
/// 特点：
/// - 遵循 `Theme.of(context).cardTheme` 表面色与圆角
/// - 使用 `colorScheme.outlineVariant` 细线边框
/// - 可交互卡片支持悬停微动效、按压缩放与键盘焦点环，并尊重 `DesignSystem.motion(context)`
class BovaCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final Color? backgroundColor;
  final bool showShadow;
  final double? width;
  final double? height;
  final BorderRadiusGeometry? borderRadius;
  final Color? borderColor;

  const BovaCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.backgroundColor,
    this.showShadow = true,
    this.width,
    this.height,
    this.borderRadius,
    this.borderColor,
  });

  @override
  State<BovaCard> createState() => _BovaCardState();
}

class _BovaCardState extends State<BovaCard> {
  bool _isHovered = false;
  bool _isFocused = false;
  bool _isPressed = false;

  void _setHovered(bool value) {
    if (_isHovered == value) return;
    setState(() => _isHovered = value);
  }

  void _setFocused(bool value) {
    if (_isFocused == value) return;
    setState(() => _isFocused = value);
  }

  void _setPressed(bool value) {
    if (_isPressed == value) return;
    setState(() => _isPressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cardTheme = theme.cardTheme;
    final isDark = theme.brightness == Brightness.dark;
    final isInteractive = widget.onTap != null;
    final duration = DesignSystem.motion(context);

    final roundedShape = cardTheme.shape is RoundedRectangleBorder
        ? cardTheme.shape as RoundedRectangleBorder
        : null;
    final resolvedRadius = widget.borderRadius ??
        roundedShape?.borderRadius ??
        BorderRadius.circular(DesignSystem.radiusMd);

    final themeSide = roundedShape != null && roundedShape.side != BorderSide.none
        ? roundedShape.side
        : null;

    final baseColor = widget.backgroundColor ??
        cardTheme.color ??
        scheme.surfaceContainerHighest;
    final effectiveColor = isInteractive && _isHovered
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: isDark ? 0.055 : 0.025),
            baseColor,
          )
        : baseColor;

    final baseBorderColor = widget.borderColor ??
        themeSide?.color ??
        scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.5);

    final effectiveBorderColor = isInteractive && _isFocused
        ? scheme.primary
        : isInteractive && _isHovered
            ? Color.lerp(baseBorderColor, scheme.primary, isDark ? 0.55 : 0.45)!
            : baseBorderColor;

    final effectiveBorderWidth = isInteractive && _isFocused
        ? 1.5
        : isInteractive && _isHovered
            ? 1.0
            : (themeSide?.width ?? 0.75);

    final shadows = <BoxShadow>[
      if (isInteractive && _isFocused)
        BoxShadow(
          color: scheme.primary.withValues(alpha: isDark ? 0.28 : 0.16),
          spreadRadius: 2,
          blurRadius: 0,
        ),
      if (widget.showShadow && !isDark)
        BoxShadow(
          color: (cardTheme.shadowColor ?? DesignSystem.neutral900).withValues(
            alpha: isInteractive && _isHovered ? 0.075 : 0.04,
          ),
          blurRadius: isInteractive && _isHovered ? 12 : 6,
          offset: Offset(0, isInteractive && _isHovered ? 4 : 2),
        ),
    ];

    final cardContent = AnimatedContainer(
      duration: duration,
      curve: DesignSystem.easeOutQuart,
      width: widget.width,
      height: widget.height,
      padding: widget.padding ?? const EdgeInsets.all(DesignSystem.space4),
      decoration: BoxDecoration(
        color: effectiveColor,
        borderRadius: resolvedRadius,
        border: Border.all(
          color: effectiveBorderColor,
          width: effectiveBorderWidth,
        ),
        boxShadow: shadows.isEmpty ? null : shadows,
      ),
      child: widget.child,
    );

    if (!isInteractive) {
      return cardContent;
    }

    return Semantics(
      button: true,
      enabled: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: _setHovered,
        onShowFocusHighlight: _setFocused,
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          child: AnimatedScale(
            scale: _isPressed ? 0.99 : 1.0,
            duration: duration,
            curve: DesignSystem.easeOutQuart,
            child: cardContent,
          ),
        ),
      ),
    );
  }
}

/// 媒体卡片（用于视频/音频缩略图）
class BovaMediaCard extends StatelessWidget {
  final String? imageUrl;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? badge;
  final double aspectRatio;

  const BovaMediaCard({
    super.key,
    this.imageUrl,
    required this.title,
    this.subtitle,
    this.onTap,
    this.badge,
    this.aspectRatio = 16 / 9,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cardShape = theme.cardTheme.shape;
    final topRadius = cardShape is RoundedRectangleBorder
        ? cardShape.borderRadius.resolve(Directionality.of(context)).topLeft
        : const Radius.circular(DesignSystem.radiusMd);

    return BovaCard(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: aspectRatio,
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(top: topRadius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl != null)
                    Image.network(
                      imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return _buildPlaceholder(context);
                      },
                    )
                  else
                    _buildPlaceholder(context),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      height: 60,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.6),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (badge != null)
                    Positioned(
                      top: DesignSystem.space2,
                      right: DesignSystem.space2,
                      child: badge!,
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(DesignSystem.space3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: DesignSystem.textBase,
                    fontWeight: DesignSystem.weightSemibold,
                    color: scheme.onSurface,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: DesignSystem.space1),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: DesignSystem.textSm,
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.play_circle_outline,
          size: 48,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
