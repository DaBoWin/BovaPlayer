import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../theme/design_system.dart';

class BovaButton extends StatefulWidget {
  final String text;
  final VoidCallback? onPressed;
  final BovaButtonStyle style;
  final BovaButtonSize size;
  final IconData? icon;
  final bool isLoading;
  final bool isFullWidth;

  const BovaButton({
    super.key,
    required this.text,
    this.onPressed,
    this.style = BovaButtonStyle.primary,
    this.size = BovaButtonSize.medium,
    this.icon,
    this.isLoading = false,
    this.isFullWidth = false,
  });

  @override
  State<BovaButton> createState() => _BovaButtonState();
}

class _BovaButtonState extends State<BovaButton> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (height, padding, fontSize) = switch (widget.size) {
      BovaButtonSize.small => (36.0, 14.0, 13.0),
      BovaButtonSize.medium => (44.0, 20.0, 15.0),
      BovaButtonSize.large => (50.0, 24.0, 17.0),
    };
    final (background, foreground) = switch (widget.style) {
      BovaButtonStyle.primary => (scheme.primary, scheme.onPrimary),
      BovaButtonStyle.secondary => (
          scheme.onSurface.withValues(alpha: 0.08),
          scheme.onSurface,
        ),
      BovaButtonStyle.ghost => (Colors.transparent, scheme.primary),
    };
    return ValueListenableBuilder(
      valueListenable: _states,
      builder: (context, states, child) => AnimatedScale(
        duration: DesignSystem.motion(context),
        curve: Curves.easeOutCubic,
        scale: states.contains(WidgetState.pressed) ? 0.975 : 1,
        child: child,
      ),
      child: SizedBox(
        width: widget.isFullWidth ? double.infinity : null,
        child: FilledButton(
          statesController: _states,
          onPressed: widget.isLoading ? null : widget.onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: background,
            foregroundColor: foreground,
            disabledBackgroundColor: widget.isLoading ? background : null,
            disabledForegroundColor: widget.isLoading ? foreground : null,
            minimumSize: Size(0, height),
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
            textStyle: DesignSystem.buttonText(FontWeight.w600)
                .copyWith(fontSize: fontSize),
            shape: RoundedRectangleBorder(
              borderRadius:
                  BorderRadius.circular(widget.isFullWidth ? 14 : height / 2),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.isLoading || widget.icon != null) ...[
                if (widget.isLoading)
                  CupertinoActivityIndicator(color: foreground, radius: 9)
                else
                  Icon(widget.icon, size: fontSize + 3),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(widget.text,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum BovaButtonStyle { primary, secondary, ghost }

enum BovaButtonSize { small, medium, large }
