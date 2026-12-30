import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../core/theme/design_system.dart';

class CustomAppBar extends StatelessWidget implements PreferredSizeWidget {
  final List<Widget>? actions;
  final Widget? leading;
  final String? title;
  final Widget? titleWidget;
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final bool centerTitle;

  const CustomAppBar({
    super.key,
    this.actions,
    this.leading,
    this.title,
    this.titleWidget,
    this.showBackButton = false,
    this.onBackPressed,
    this.centerTitle = true,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

    final backgroundColor =
        theme.appBarTheme.backgroundColor ?? scheme.surface;
    final foregroundColor =
        theme.appBarTheme.foregroundColor ?? scheme.onSurface;
    final titleStyle = theme.appBarTheme.titleTextStyle ??
        theme.textTheme.titleLarge?.copyWith(color: foregroundColor) ??
        TextStyle(
          color: foregroundColor,
          fontSize: DesignSystem.textLg,
          fontWeight: DesignSystem.weightSemibold,
          letterSpacing: 0,
        );

    final resolvedTitle = titleWidget ??
        Text(
          title ?? 'BovaPlayer',
          style: titleStyle,
        );

    return Material(
      color: backgroundColor,
      child: Container(
        decoration: BoxDecoration(
          color: backgroundColor,
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(
                alpha: isDark ? 0.55 : 0.45,
              ),
              width: 0.75,
            ),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: IconTheme(
            data: IconThemeData(color: foregroundColor, size: 20),
            child: SizedBox(
              height: 56,
              child: centerTitle
                  ? Stack(
                      children: [
                        if (isDesktop)
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onPanStart: (_) async {
                                await windowManager.startDragging();
                              },
                              child: const SizedBox.expand(),
                            ),
                          ),
                        Positioned.fill(
                          child: Align(
                            alignment: Alignment.center,
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: isDesktop ? 140 : 88,
                                right: isDesktop ? 140 : 88,
                              ),
                              child: IgnorePointer(
                                child: DefaultTextStyle.merge(
                                  style: titleStyle,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  child: resolvedTitle,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              _LeadingCluster(
                                leading: leading,
                                showBackButton: showBackButton,
                                onBackPressed: onBackPressed,
                                foregroundColor: foregroundColor,
                              ),
                              const Spacer(),
                              if (actions != null) ...actions!,
                            ],
                          ),
                        ),
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          _LeadingCluster(
                            leading: leading,
                            showBackButton: showBackButton,
                            onBackPressed: onBackPressed,
                            foregroundColor: foregroundColor,
                          ),
                          if (leading != null || showBackButton)
                            const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: DefaultTextStyle.merge(
                                style: titleStyle,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                child: resolvedTitle,
                              ),
                            ),
                          ),
                          if (actions != null) ...actions!,
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LeadingCluster extends StatelessWidget {
  final Widget? leading;
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final Color foregroundColor;

  const _LeadingCluster({
    required this.leading,
    required this.showBackButton,
    required this.onBackPressed,
    required this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isDesktop && Platform.isMacOS) const SizedBox(width: 68),
        if (showBackButton)
          _AppBarBackButton(
            foregroundColor: foregroundColor,
            onPressed: onBackPressed ?? () => Navigator.of(context).maybePop(),
          )
        else if (leading != null)
          leading!,
      ],
    );
  }
}

class _AppBarBackButton extends StatefulWidget {
  const _AppBarBackButton({
    required this.foregroundColor,
    required this.onPressed,
  });

  final Color foregroundColor;
  final VoidCallback onPressed;

  @override
  State<_AppBarBackButton> createState() => _AppBarBackButtonState();
}

class _AppBarBackButtonState extends State<_AppBarBackButton> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);
    final tooltip = MaterialLocalizations.of(context).backButtonTooltip;

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hovered = v),
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onPressed();
                return null;
              },
            ),
            ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
              onInvoke: (_) {
                widget.onPressed();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: AnimatedScale(
              scale: _pressed ? 0.94 : 1.0,
              duration: duration,
              curve: DesignSystem.easeOutQuart,
              child: AnimatedContainer(
                duration: duration,
                curve: DesignSystem.easeOutQuart,
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _hovered || _focused
                      ? scheme.onSurface.withValues(
                          alpha: isDark ? 0.1 : 0.06,
                        )
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _focused
                        ? scheme.primary
                        : _hovered
                            ? scheme.outlineVariant.withValues(alpha: 0.45)
                            : Colors.transparent,
                    width: _focused ? 1.5 : 0.75,
                  ),
                ),
                child: Icon(
                  CupertinoIcons.chevron_back,
                  color: _hovered || _focused
                      ? scheme.primary
                      : widget.foregroundColor,
                  size: 21,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
