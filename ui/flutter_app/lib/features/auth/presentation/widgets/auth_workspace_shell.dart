import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/widgets/bova_brand_mark.dart';
import '../../../../l10n/generated/app_localizations.dart';

class AuthWorkspaceScaffold extends StatelessWidget {
  const AuthWorkspaceScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.icon,
    this.showBackButton = true,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final IconData? icon;
  final bool showBackButton;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    final narrow = MediaQuery.sizeOf(context).width < 540;
    final panel = theme.cardTheme.color ?? scheme.surface;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: !isDesktop && showBackButton
          ? AppBar(backgroundColor: scheme.surface, leading: const BackButton())
          : null,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.55),
            radius: 0.95,
            colors: [
              Color.alphaBlend(
                  scheme.primary.withValues(alpha: 0.07), scheme.surface),
              scheme.surface
            ],
          ),
        ),
        child: Column(
          children: [
            if (isDesktop)
              _AuthDesktopWindowBar(showBackButton: showBackButton),
            Expanded(
              child: Stack(
                children: [
                  if (isDesktop)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onPanStart: (_) => windowManager.startDragging(),
                        onDoubleTap: () async {
                          if (await windowManager.isMaximized()) {
                            await windowManager.unmaximize();
                          } else {
                            await windowManager.maximize();
                          }
                        },
                      ),
                    ),
                  SafeArea(
                    top: !isDesktop && !showBackButton,
                    child: Center(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                            narrow ? 22 : 32, 20, narrow ? 22 : 32, 40),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: DesignSystem.motion(
                              context, DesignSystem.durationSlow),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) =>
                              Transform.translate(
                            offset: Offset(0, 10 * (1 - value)),
                            child: Opacity(opacity: value, child: child),
                          ),
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 440),
                            padding: narrow
                                ? EdgeInsets.zero
                                : const EdgeInsets.fromLTRB(36, 34, 36, 22),
                            decoration: narrow
                                ? null
                                : BoxDecoration(
                                    borderRadius: BorderRadius.circular(28),
                                    color: panel,
                                    border: Border.all(
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.07),
                                        width: 0.5),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                            alpha: scheme.brightness ==
                                                    Brightness.dark
                                                ? 0.20
                                                : 0.07),
                                        blurRadius: 36,
                                        offset: const Offset(0, 14),
                                      )
                                    ],
                                  ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: icon == null
                                      ? const BovaBrandMark(size: 80)
                                      : Icon(icon,
                                          size: 48, color: scheme.primary),
                                ),
                                const SizedBox(height: 16),
                                Text(title,
                                    style: theme.textTheme.displayMedium,
                                    textAlign: TextAlign.center),
                                const SizedBox(height: 6),
                                Text(subtitle,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                        color: scheme.onSurfaceVariant)),
                                const SizedBox(height: 26),
                                AutofillGroup(child: child),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthDesktopWindowBar extends StatefulWidget {
  const _AuthDesktopWindowBar({required this.showBackButton});

  final bool showBackButton;

  @override
  State<_AuthDesktopWindowBar> createState() => _AuthDesktopWindowBarState();
}

class _AuthDesktopWindowBarState extends State<_AuthDesktopWindowBar>
    with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _syncWindowState();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() {
    _setMaximized(true);
  }

  @override
  void onWindowUnmaximize() {
    _setMaximized(false);
  }

  Future<void> _syncWindowState() async {
    final isMaximized = await windowManager.isMaximized();
    _setMaximized(isMaximized);
  }

  void _setMaximized(bool value) {
    if (!mounted || _isMaximized == value) {
      return;
    }
    setState(() {
      _isMaximized = value;
    });
  }

  Future<void> _toggleMaximize() async {
    if (_isMaximized) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMacOS = !kIsWeb && Platform.isMacOS;
    final showWindowControls =
        !kIsWeb && (Platform.isWindows || Platform.isLinux);

    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) async {
                await windowManager.startDragging();
              },
              onDoubleTap: _toggleMaximize,
              child: Padding(
                padding: EdgeInsets.only(
                  left: isMacOS ? 76 : 16,
                  right: 16,
                ),
                child: Row(
                  children: [
                    if (widget.showBackButton) const BackButton(),
                  ],
                ),
              ),
            ),
          ),
          if (showWindowControls) ...[
            _AuthDesktopWindowControls(
              isMaximized: _isMaximized,
              onToggleMaximize: _toggleMaximize,
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _AuthDesktopWindowControls extends StatelessWidget {
  const _AuthDesktopWindowControls({
    required this.isMaximized,
    required this.onToggleMaximize,
  });

  final bool isMaximized;
  final Future<void> Function() onToggleMaximize;

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isCyberpunk = isDark && scheme.primary == AppTheme.cyberNeon;
    final isSweetie = !isDark && scheme.primary == AppTheme.sweetieHotPink;
    final isSpecial = isCyberpunk || isSweetie;
    final specialAccent =
        isSweetie ? AppTheme.sweetieHotPink : AppTheme.cyberNeon;

    final iconColor = isSpecial
        ? specialAccent.withValues(alpha: 0.6)
        : isDark
            ? const Color(0xFF8888A0)
            : DesignSystem.neutral700;
    final hoverBg = isSpecial
        ? specialAccent.withValues(alpha: 0.1)
        : isDark
            ? const Color(0xFF2A2A30)
            : const Color(0xFFF4F5F7);
    final hoverIconColor = isSpecial
        ? specialAccent
        : isDark
            ? const Color(0xFFF0F0F2)
            : DesignSystem.neutral900;
    final closeColor = isCyberpunk
        ? AppTheme.cyberPink
        : isSweetie
            ? AppTheme.sweetieHotPink
            : scheme.primary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _AuthWindowActionButton(
          icon: Icons.minimize_rounded,
          tooltip: l.windowMinimize,
          iconColor: iconColor,
          hoverColor: hoverBg,
          hoverIconColor: hoverIconColor,
          onPressed: () => windowManager.minimize(),
        ),
        const SizedBox(width: 8),
        _AuthWindowActionButton(
          icon: isMaximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          tooltip: isMaximized ? l.windowRestore : l.windowMaximize,
          iconColor: iconColor,
          hoverColor: hoverBg,
          hoverIconColor: hoverIconColor,
          onPressed: onToggleMaximize,
        ),
        const SizedBox(width: 8),
        _AuthWindowActionButton(
          icon: Icons.close_rounded,
          tooltip: l.windowClose,
          hoverColor: closeColor,
          iconColor: closeColor,
          hoverIconColor: Colors.white,
          onPressed: () => windowManager.close(),
        ),
      ],
    );
  }
}

class _AuthWindowActionButton extends StatefulWidget {
  const _AuthWindowActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.iconColor,
    required this.hoverColor,
    required this.hoverIconColor,
  });

  final IconData icon;
  final String tooltip;
  final Future<void> Function() onPressed;
  final Color iconColor;
  final Color hoverColor;
  final Color hoverIconColor;

  @override
  State<_AuthWindowActionButton> createState() =>
      _AuthWindowActionButtonState();
}

class _AuthWindowActionButtonState extends State<_AuthWindowActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: widget.tooltip,
        child: Material(
          color: _hovered ? widget.hoverColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: widget.onPressed,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(
                widget.icon,
                size: 18,
                color: _hovered ? widget.hoverIconColor : widget.iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AuthWorkspaceFooterLink extends StatelessWidget {
  const AuthWorkspaceFooterLink({
    super.key,
    required this.label,
    required this.action,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final String action;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: DesignSystem.space1,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: DesignSystem.textSm,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        TextButton(
          onPressed: enabled ? onTap : null,
          style: TextButton.styleFrom(
            padding:
                const EdgeInsets.symmetric(horizontal: DesignSystem.space2),
            minimumSize: const Size(44, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(
            action,
            style: const TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: DesignSystem.weightSemibold,
            ),
          ),
        ),
      ],
    );
  }
}
