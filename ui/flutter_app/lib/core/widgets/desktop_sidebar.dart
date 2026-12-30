import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../theme/design_system.dart';
import 'bova_brand_mark.dart';

class DesktopSidebarDestination {
  const DesktopSidebarDestination({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool isSelected;
  final VoidCallback onTap;
}

class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.isExpanded,
    required this.profileName,
    required this.profileSubtitle,
    required this.avatar,
    required this.destinations,
    required this.onToggle,
    this.onAccountTap,
    this.onLogoutTap,
    this.onSettingsTap,
    this.isSettingsSelected = false,
    this.settingsIcon = Icons.settings_outlined,
    this.activeSettingsIcon = Icons.settings_rounded,
    this.logoutIcon = Icons.logout_rounded,
  });

  final bool isExpanded;
  final String profileName;
  final String profileSubtitle;
  final Widget avatar;
  final List<DesktopSidebarDestination> destinations;
  final VoidCallback onToggle;
  final VoidCallback? onAccountTap;
  final VoidCallback? onLogoutTap;
  final VoidCallback? onSettingsTap;

  /// Selects Settings instead of the current destination while it is open.
  final bool isSettingsSelected;
  final IconData settingsIcon;
  final IconData activeSettingsIcon;
  final IconData logoutIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l = S.of(context);
    final hasFooter =
        onAccountTap != null || onSettingsTap != null || onLogoutTap != null;
    final accountLabel =
        profileName.trim().isEmpty ? l.navAccount : profileName;
    final accountTooltip = [
      l.navAccount,
      if (profileName.trim().isNotEmpty) profileName,
      if (profileSubtitle.trim().isNotEmpty) profileSubtitle,
    ].join(' · ');

    return AnimatedContainer(
      duration: DesignSystem.motion(context, const Duration(milliseconds: 180)),
      curve: Curves.easeOutCubic,
      width: isExpanded ? 180 : 64,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          right:
              BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  constraints.hasBoundedHeight ? constraints.maxHeight : 0,
            ),
            // Space the footer to the bottom when there is room. The entire
            // rail scrolls together on short windows, including every action.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          const BovaBrandMark(size: 18),
                          if (isExpanded) ...[
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'BovaPlayer',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: scheme.onSurface,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ] else
                            const Spacer(),
                          IconButton(
                            onPressed: onToggle,
                            tooltip: isExpanded
                                ? l.sidebarCollapse
                                : l.sidebarExpand,
                            style: IconButton.styleFrom(
                              foregroundColor: scheme.onSurfaceVariant,
                              fixedSize: const Size(24, 32),
                              minimumSize: const Size(24, 32),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            icon: Icon(
                              isExpanded
                                  ? Icons.menu_open_rounded
                                  : Icons.menu_rounded,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (var index = 0;
                        index < destinations.length;
                        index++) ...[
                      if (index > 0) const SizedBox(height: 2),
                      _SidebarMenuRow(
                        label: destinations[index].label,
                        leading: Icon(
                          destinations[index].isSelected && !isSettingsSelected
                              ? destinations[index].activeIcon
                              : destinations[index].icon,
                        ),
                        isSelected: destinations[index].isSelected &&
                            !isSettingsSelected,
                        isExpanded: isExpanded,
                        onTap: destinations[index].onTap,
                      ),
                    ],
                  ],
                ),
                if (hasFooter)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 6),
                        if (onAccountTap != null) ...[
                          _SidebarMenuRow(
                            label: accountLabel,
                            tooltip: accountTooltip,
                            leading: SizedBox.square(
                              dimension: 24,
                              child: ClipOval(
                                child: FittedBox(
                                  fit: BoxFit.cover,
                                  child: avatar,
                                ),
                              ),
                            ),
                            isExpanded: isExpanded,
                            onTap: onAccountTap!,
                          ),
                          if (onSettingsTap != null || onLogoutTap != null)
                            const SizedBox(height: 2),
                        ],
                        if (onSettingsTap != null) ...[
                          _SidebarMenuRow(
                            label: l.settingsTitle,
                            leading: Icon(isSettingsSelected
                                ? activeSettingsIcon
                                : settingsIcon),
                            isExpanded: isExpanded,
                            isSelected: isSettingsSelected,
                            onTap: onSettingsTap!,
                          ),
                          if (onLogoutTap != null) const SizedBox(height: 2),
                        ],
                        if (onLogoutTap != null)
                          _SidebarMenuRow(
                            label: l.sidebarSignOut,
                            leading: Icon(logoutIcon),
                            isExpanded: isExpanded,
                            onTap: onLogoutTap!,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The same compact row is used by navigation, account and footer actions.
class _SidebarMenuRow extends StatelessWidget {
  const _SidebarMenuRow({
    required this.label,
    required this.leading,
    required this.isExpanded,
    required this.onTap,
    this.isSelected = false,
    this.tooltip,
  });

  final String label;
  final Widget leading;
  final bool isExpanded;
  final VoidCallback onTap;
  final bool isSelected;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = isSelected ? scheme.primary : scheme.onSurfaceVariant;
    final radius = BorderRadius.circular(8);

    return Semantics(
      label: tooltip ?? label,
      button: true,
      selected: isSelected,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip ?? label,
        excludeFromSemantics: true,
        child: Material(
          color: isSelected
              ? scheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            mouseCursor: SystemMouseCursors.click,
            hoverColor: scheme.onSurface.withValues(alpha: 0.05),
            focusColor: scheme.primary.withValues(alpha: 0.12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 38),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: IconTheme(
                  data: IconThemeData(size: 19, color: foreground),
                  child: Row(
                    mainAxisAlignment: isExpanded
                        ? MainAxisAlignment.start
                        : MainAxisAlignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 24,
                        child: Center(child: leading),
                      ),
                      if (isExpanded) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: foreground,
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
