import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../l10n/generated/app_localizations.dart';
import '../providers/theme_provider.dart';
import '../theme/app_theme.dart';
import '../theme/design_system.dart';

/// The single desktop navigation row shared by the shell and library routes.
/// A route that renders this bar must not also render the shell's section bar.
class ShellTopBar extends StatelessWidget {
  const ShellTopBar({
    super.key,
    required this.title,
    required this.sectionIcon,
    required this.actions,
    this.titleWidget,
    this.subtitle,
    this.onBack,
  });

  static const double height = 48;

  final String title;
  final IconData sectionIcon;
  final Widget? titleWidget;
  final String? subtitle;
  final List<Widget> actions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final isDesktop =
        !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);
    final showWindowControls =
        !kIsWeb && (Platform.isWindows || Platform.isLinux);
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(builder: (context, constraints) {
      // A nested Navigator/route may introduce a LookupBoundary above us.
      // Own the Material surface so breadcrumbs and action ink stay functional.
      return Material(
        color: scheme.surface,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(
              bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.5)),
            ),
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: isDesktop ? (_) => windowManager.startDragging() : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: IconTheme(
                data: IconThemeData(size: 18, color: scheme.onSurfaceVariant),
                child: Row(
                  children: [
                    if (onBack != null) ...[
                      WorkspaceIconButton(
                        key: const ValueKey('workspace-toolbar-back'),
                        icon: Icons.arrow_back_rounded,
                        onPressed: onBack,
                        tooltip: S.of(context).actionBack,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Icon(sectionIcon, color: scheme.primary, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: titleWidget ??
                          Tooltip(
                            message: title,
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: DesignSystem.textBase,
                                fontWeight: DesignSystem.weightSemibold,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                    ),
                    if (subtitle != null && constraints.maxWidth >= 600) ...[
                      const SizedBox(width: 12),
                      Text(
                        subtitle!,
                        key: const ValueKey('workspace-toolbar-meta'),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (actions.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      ...actions,
                    ],
                    if (showWindowControls) ...[
                      const SizedBox(width: 8),
                      const _DesktopWindowControls(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// A consistent, keyboard-focusable 32px action without cards or drop shadows.
class WorkspaceIconButton extends StatelessWidget {
  const WorkspaceIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        padding: EdgeInsets.zero,
        fixedSize: const Size(32, 32),
        minimumSize: const Size(32, 32),
        maximumSize: const Size(32, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    );
  }
}

class WorkspaceBreadcrumb {
  const WorkspaceBreadcrumb({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;
}

/// Breadcrumb navigation stays on the toolbar row. Long ancestors collapse
/// into a menu instead of wrapping or creating another header underneath.
class WorkspaceBreadcrumbs extends StatelessWidget {
  const WorkspaceBreadcrumbs({super.key, required this.entries});

  final List<WorkspaceBreadcrumb> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final current = entries.last;
    return LayoutBuilder(builder: (context, constraints) {
      if (entries.length == 1) return _label(context, current, true);
      if (constraints.maxWidth < 360 || entries.length > 4) {
        final menu = SizedBox(
          width: 28,
          height: 32,
          child: PopupMenuButton<int>(
            key: const ValueKey('workspace-breadcrumb-ancestors'),
            tooltip: entries.map((entry) => entry.label).join(' / '),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.more_horiz_rounded, size: 18),
            onSelected: (index) => entries[index].onTap?.call(),
            itemBuilder: (_) => [
              for (var i = 0; i < entries.length - 1; i++)
                PopupMenuItem<int>(
                  value: i,
                  enabled: entries[i].onTap != null,
                  child: Text(entries[i].label),
                ),
            ],
          ),
        );
        if (constraints.maxWidth < 60) return menu;
        return Row(children: [
          menu,
          Icon(Icons.chevron_right_rounded,
              size: 14, color: scheme.onSurfaceVariant),
          Expanded(child: _label(context, current, true)),
        ]);
      }
      return Row(children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0)
            Icon(Icons.chevron_right_rounded,
                size: 14, color: scheme.onSurfaceVariant),
          Flexible(
            flex: i == entries.length - 1 ? 3 : 1,
            child: _label(context, entries[i], i == entries.length - 1),
          ),
        ],
      ]);
    });
  }

  Widget _label(BuildContext context, WorkspaceBreadcrumb entry, bool current) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: entry.label,
      child: InkWell(
        onTap: entry.onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Text(
            entry.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              fontWeight: current
                  ? DesignSystem.weightSemibold
                  : DesignSystem.weightMedium,
              color: current ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopWindowControls extends StatefulWidget {
  const _DesktopWindowControls();

  @override
  State<_DesktopWindowControls> createState() => _DesktopWindowControlsState();
}

class _DesktopWindowControlsState extends State<_DesktopWindowControls>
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
    final l = S.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final themeMode = context.watch<ThemeProvider>().themeMode;
    final isCyberpunk = themeMode == AppThemeMode.cyberpunk;
    final isSweetieWin = themeMode == AppThemeMode.sweetiePro;
    final isSpecialWin = isCyberpunk || isSweetieWin;
    final specialNeonWin =
        isSweetieWin ? AppTheme.sweetieHotPink : AppTheme.cyberNeon;

    final iconColor = isSpecialWin
        ? specialNeonWin.withValues(alpha: 0.6)
        : isDark
            ? const Color(0xFF8888A0)
            : DesignSystem.neutral700;
    final hoverBg = isSpecialWin
        ? specialNeonWin.withValues(alpha: 0.1)
        : isDark
            ? const Color(0xFF2A2A30)
            : const Color(0xFFF4F5F7);
    final hoverIconColor = isSpecialWin
        ? specialNeonWin
        : isDark
            ? const Color(0xFFF0F0F2)
            : DesignSystem.neutral900;
    final closeColor = isCyberpunk
        ? AppTheme.cyberPink
        : isSweetieWin
            ? AppTheme.sweetieHotPink
            : theme.colorScheme.primary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WindowActionButton(
          icon: Icons.minimize_rounded,
          tooltip: l.windowMinimize,
          iconColor: iconColor,
          hoverColor: hoverBg,
          hoverIconColor: hoverIconColor,
          onPressed: () => windowManager.minimize(),
        ),
        const SizedBox(width: 8),
        _WindowActionButton(
          icon: _isMaximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          tooltip: _isMaximized ? l.windowRestore : l.windowMaximize,
          iconColor: iconColor,
          hoverColor: hoverBg,
          hoverIconColor: hoverIconColor,
          onPressed: _toggleMaximize,
        ),
        const SizedBox(width: 8),
        _WindowActionButton(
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

class _WindowActionButton extends StatefulWidget {
  const _WindowActionButton({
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
  State<_WindowActionButton> createState() => _WindowActionButtonState();
}

class _WindowActionButtonState extends State<_WindowActionButton> {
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
