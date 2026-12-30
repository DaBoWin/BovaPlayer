import 'package:flutter/material.dart';

import '../../../core/theme/bova_icons.dart';
import '../../../core/theme/design_system.dart';
import '../../../l10n/generated/app_localizations.dart';

class DiscoverBookmarkButton extends StatelessWidget {
  const DiscoverBookmarkButton({
    super.key,
    required this.isActive,
    required this.onTap,
    this.size = 34,
  });

  final bool isActive;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: isActive,
      child: IconButton(
        tooltip: isActive ? l.bookmarkUnsave : l.bookmarkSave,
        onPressed: onTap,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(DesignSystem.touchTargetMin),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.standard,
          foregroundColor: Colors.white,
        ),
        icon: AnimatedContainer(
          duration: DesignSystem.motion(context),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isActive ? scheme.primary : const Color(0x99000000),
            border: Border.all(color: Colors.white30, width: 0.5),
          ),
          child: Icon(
            isActive ? BovaIcons.bookmarkFilled : BovaIcons.bookmarkOutline,
            color: isActive ? scheme.onPrimary : Colors.white,
            size: size * 0.5,
          ),
        ),
      ),
    );
  }
}
