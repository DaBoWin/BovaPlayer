import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/design_system.dart';

class BovaBottomNav extends StatelessWidget {
  const BovaBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<BovaBottomNavItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final duration = DesignSystem.motion(context, DesignSystem.durationNormal);
    final labelHeight = MediaQuery.textScalerOf(context).scale(11) * 1.25;
    final radius = BorderRadius.circular(DesignSystem.radiusFull);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.26 : 0.10),
                blurRadius: 24,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.86),
                  borderRadius: radius,
                  border: Border.all(
                    width: dark ? 0.5 : 0.75,
                    color: dark
                        ? Colors.white.withValues(alpha: 0.20)
                        : scheme.outlineVariant.withValues(alpha: 0.85),
                  ),
                ),
                child: SizedBox(
                  height: 39 + labelHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedAlign(
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        alignment: AlignmentDirectional(
                          items.length <= 1
                              ? 0
                              : 2 * currentIndex / (items.length - 1) - 1,
                          0,
                        ),
                        child: FractionallySizedBox(
                          widthFactor: items.isEmpty ? 1 : 1 / items.length,
                          heightFactor: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.primary
                                  .withValues(alpha: dark ? 0.17 : 0.10),
                              borderRadius: radius,
                            ),
                          ),
                        ),
                      ),
                      Material(
                        type: MaterialType.transparency,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < items.length; i++)
                              Expanded(child: _destination(context, i)),
                          ],
                        ),
                      ),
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

  Widget _destination(BuildContext context, int index) {
    final item = items[index];
    final selected = index == currentIndex;
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () {
          if (!selected) HapticFeedback.selectionClick();
          onTap(index);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? item.activeIcon : item.icon,
                  size: 23, color: color),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BovaBottomNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const BovaBottomNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
