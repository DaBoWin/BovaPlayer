import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../core/theme/design_system.dart';
import '../../../../../l10n/generated/app_localizations.dart';
import '../../../domain/entities/user.dart';
import '../../providers/auth_provider.dart';
import 'account_theme.dart';

const String _avatarPrefsKey = 'local_avatar_path';

/// Hero card showing user avatar, name, level badge and meta info.
class AccountHeroCard extends StatefulWidget {
  const AccountHeroCard({super.key});

  @override
  State<AccountHeroCard> createState() => _AccountHeroCardState();
}

class _AccountHeroCardState extends State<AccountHeroCard> {
  bool _isUploadingAvatar = false;
  String? _localAvatarPath;

  @override
  void initState() {
    super.initState();
    _loadLocalAvatar();
  }

  Future<void> _loadLocalAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_avatarPrefsKey);
    if (!mounted) return;
    if (path != null && File(path).existsSync()) {
      setState(() => _localAvatarPath = path);
    }
  }

  Future<void> _pickAndSaveAvatar() async {
    final l = S.of(context);
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 85,
    );
    if (image == null) return;

    setState(() => _isUploadingAvatar = true);

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final avatarDir = Directory('${appDir.path}/avatars');
      if (!avatarDir.existsSync()) {
        avatarDir.createSync(recursive: true);
      }

      final dotIndex = image.path.lastIndexOf('.');
      final ext = dotIndex >= 0 ? image.path.substring(dotIndex) : '';
      final destPath = '${avatarDir.path}/avatar$ext';
      await File(image.path).copy(destPath);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_avatarPrefsKey, destPath);

      if (!mounted) return;
      setState(() => _localAvatarPath = destPath);
      _showSnackBar(l.accountAvatarUpdated);
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(l.accountAvatarSaveFailed('$error'), isError: true);
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isError ? scheme.error : scheme.inverseSurface;
    final fg = isError ? scheme.onError : scheme.onInverseSurface;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(color: fg)),
        backgroundColor: bg,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
        ),
        margin: const EdgeInsets.all(DesignSystem.space4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final isCompact = MediaQuery.sizeOf(context).width < 520;

    return Consumer<AuthProvider>(
      builder: (context, authProvider, _) {
        final user = authProvider.user;
        if (user == null) return const SizedBox.shrink();

        final palette = AccountPalette.forType(user.accountType, c);
        final levelLabel = switch (user.accountType) {
          AccountType.free => l.accountTypeFree,
          AccountType.pro => l.accountTypePro,
          AccountType.lifetime => l.accountTypeLifetime,
        };

        final gradientColors = c.isDark
            ? [
                c.panel,
                Color.alphaBlend(
                  palette.surface.withValues(alpha: 0.7),
                  c.panel,
                ),
                Color.alphaBlend(
                  c.accent.withValues(alpha: 0.08),
                  c.panel,
                ),
              ]
            : [
                c.panel,
                Color.alphaBlend(
                  palette.surface.withValues(alpha: 0.65),
                  c.panel,
                ),
                Color.alphaBlend(
                  c.accentSoft.withValues(alpha: 0.4),
                  c.panel,
                ),
              ];

        return AccountSurfacePanel(
          padding: EdgeInsets.zero,
          boxShadow: c.isDark ? const [] : DesignSystem.shadowMd,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
              gradient: LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(
                isCompact ? DesignSystem.space5 : DesignSystem.space6,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _InteractiveAvatar(
                        user: user,
                        palette: palette,
                        colors: c,
                        isUploading: _isUploadingAvatar,
                        localAvatarPath: _localAvatarPath,
                        size: isCompact ? 74 : 88,
                        onTap: _isUploadingAvatar ? null : _pickAndSaveAvatar,
                      ),
                      const SizedBox(width: DesignSystem.space4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: DesignSystem.space2,
                                    runSpacing: DesignSystem.space2,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: DesignSystem.space3,
                                          vertical: DesignSystem.space1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.surface,
                                          borderRadius: BorderRadius.circular(
                                            DesignSystem.radiusFull,
                                          ),
                                          border: Border.all(
                                            color: palette.base.withValues(
                                              alpha: c.isDark ? 0.65 : 0.85,
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              palette.icon,
                                              size: 13,
                                              color: palette.text,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              levelLabel,
                                              style: TextStyle(
                                                fontSize: DesignSystem.textXs,
                                                fontWeight:
                                                    DesignSystem.weightSemibold,
                                                color: palette.text,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: DesignSystem.space2),
                                _AccountRefreshButton(
                                  authProvider: authProvider,
                                ),
                              ],
                            ),
                            const SizedBox(height: DesignSystem.space3),
                            Text(
                              user.username ?? l.accountUsernameNotSet,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: DesignSystem.displayFontFamily,
                                fontSize: isCompact ? 24 : 28,
                                fontWeight: DesignSystem.weightBold,
                                color: c.textPrimary,
                                letterSpacing: -0.4,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: DesignSystem.space1),
                            Text(
                              user.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: DesignSystem.textSm,
                                color: c.textSecondary,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DesignSystem.space5),
                  Wrap(
                    spacing: DesignSystem.space3,
                    runSpacing: DesignSystem.space3,
                    children: [
                      _HeroMetaChip(
                        icon: Icons.calendar_today_outlined,
                        label: l.accountRegisteredAt,
                        value: formatAccountDate(user.createdAt),
                        colors: c,
                      ),
                      _HeroMetaChip(
                        icon: Icons.update_outlined,
                        label: l.accountLastUpdate,
                        value: formatAccountDate(user.updatedAt),
                        colors: c,
                      ),
                      _HeroMetaChip(
                        icon: authProvider.isSyncEnabled
                            ? Icons.cloud_done_outlined
                            : Icons.verified_outlined,
                        label: l.accountCloudSync,
                        value: authProvider.isSyncEnabled
                            ? l.accountSyncEnabled
                            : l.accountSyncDisabled,
                        colors: c,
                        accentOverride: authProvider.isSyncEnabled
                            ? (c.isDark
                                ? const Color(0xFF34D399)
                                : DesignSystem.success)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _InteractiveAvatar extends StatefulWidget {
  const _InteractiveAvatar({
    required this.user,
    required this.palette,
    required this.colors,
    required this.isUploading,
    required this.localAvatarPath,
    required this.size,
    required this.onTap,
  });

  final User user;
  final AccountPalette palette;
  final AccountColors colors;
  final bool isUploading;
  final String? localAvatarPath;
  final double size;
  final VoidCallback? onTap;

  @override
  State<_InteractiveAvatar> createState() => _InteractiveAvatarState();
}

class _InteractiveAvatarState extends State<_InteractiveAvatar> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final duration = DesignSystem.motion(context);
    final rawName = widget.user.username?.trim().isNotEmpty == true
        ? widget.user.username!.trim()
        : widget.user.email.trim();
    final initial = (rawName.isNotEmpty ? rawName.substring(0, 1) : '?')
        .toUpperCase();

    Widget child;
    if (widget.isUploading) {
      child = Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: c.accent,
          ),
        ),
      );
    } else if (widget.localAvatarPath != null) {
      child = ClipOval(
        child: Image.file(
          File(widget.localAvatarPath!),
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _buildFallback(initial),
        ),
      );
    } else {
      child = _buildFallback(initial);
    }

    return Semantics(
      button: true,
      enabled: widget.onTap != null,
      child: FocusableActionDetector(
        mouseCursor: widget.onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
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
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.95 : (_hovered ? 1.03 : 1.0),
            duration: duration,
            curve: DesignSystem.easeOutQuart,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: duration,
                  curve: DesignSystem.easeOutQuart,
                  width: widget.size + 4,
                  height: widget.size + 4,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.overlayWhiteStrong,
                    border: Border.all(
                      color: _focused || _hovered
                          ? c.accent
                          : c.panelBorder.withValues(alpha: 0.7),
                      width: _focused ? 2 : 1,
                    ),
                    boxShadow: _focused
                        ? [
                            BoxShadow(
                              color: c.accent.withValues(alpha: 0.28),
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.panel,
                    ),
                    child: child,
                  ),
                ),
                Positioned(
                  right: -2,
                  bottom: -2,
                  child: AnimatedContainer(
                    duration: duration,
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: _hovered ? c.accent : c.textPrimary,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.panel, width: 2),
                    ),
                    child: Icon(
                      Icons.camera_alt_outlined,
                      size: 14,
                      color: _hovered ? c.colorScheme.onPrimary : c.panel,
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

  Widget _buildFallback(String initial) {
    final deep = widget.palette.deep;
    final start = widget.colors.isDark
        ? Color.lerp(deep, widget.colors.panel, 0.28)!
        : Color.lerp(deep, Colors.white, 0.25)!;
    final foreground =
        deep.computeLuminance() > 0.55 ? const Color(0xFF0A0A12) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [start, deep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontFamily: DesignSystem.displayFontFamily,
            fontSize: widget.size * 0.34,
            fontWeight: DesignSystem.weightBold,
            color: foreground,
          ),
        ),
      ),
    );
  }
}

class _HeroMetaChip extends StatelessWidget {
  const _HeroMetaChip({
    required this.icon,
    required this.label,
    required this.value,
    required this.colors,
    this.accentOverride,
  });

  final IconData icon;
  final String label;
  final String value;
  final AccountColors colors;
  final Color? accentOverride;

  @override
  Widget build(BuildContext context) {
    final effectiveAccent = accentOverride ?? colors.accent;
    final effectiveAccentSoft = accentOverride != null
        ? accentOverride!.withValues(alpha: colors.isDark ? 0.16 : 0.12)
        : colors.accentSoft;

    return Container(
      constraints: const BoxConstraints(minWidth: 152),
      padding: const EdgeInsets.symmetric(
        horizontal: DesignSystem.space3,
        vertical: DesignSystem.space3,
      ),
      decoration: BoxDecoration(
        color: colors.overlayWhite,
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(color: colors.panelBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: effectiveAccentSoft,
              borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
            ),
            child: Icon(icon, size: 16, color: effectiveAccent),
          ),
          const SizedBox(width: DesignSystem.space2),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    color: colors.textTertiary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DesignSystem.textSm,
                    fontWeight: DesignSystem.weightSemibold,
                    color: colors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small refresh button reused in the hero card.
class _AccountRefreshButton extends StatefulWidget {
  final AuthProvider authProvider;
  const _AccountRefreshButton({required this.authProvider});

  @override
  State<_AccountRefreshButton> createState() => _AccountRefreshButtonState();
}

class _AccountRefreshButtonState extends State<_AccountRefreshButton> {
  bool _isRefreshing = false;
  bool _hovered = false;
  bool _focused = false;

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    await widget.authProvider.refreshUser();
    if (!mounted) return;
    setState(() => _isRefreshing = false);

    final l = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    if (widget.authProvider.user != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l.accountRefreshed,
            style: TextStyle(color: scheme.onInverseSurface),
          ),
          backgroundColor: scheme.inverseSurface,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l.accountRefreshFailed,
            style: TextStyle(color: scheme.onError),
          ),
          backgroundColor: scheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AccountColors.of(context);
    final l = S.of(context);
    final duration = DesignSystem.motion(context);

    return Tooltip(
      message: l.accountRefreshInfo,
      child: FocusableActionDetector(
        mouseCursor: _isRefreshing
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (!_isRefreshing) _refresh();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              if (!_isRefreshing) _refresh();
              return null;
            },
          ),
        },
        child: AnimatedContainer(
          duration: duration,
          curve: DesignSystem.easeOutQuart,
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: _hovered
                ? Color.alphaBlend(c.accent.withValues(alpha: 0.08), c.panel)
                : c.panel,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: _focused
                  ? c.accent
                  : _hovered
                      ? c.accent.withValues(alpha: 0.45)
                      : c.panelBorder,
              width: _focused ? 1.5 : 1,
            ),
            boxShadow: c.isDark ? null : DesignSystem.shadowSm,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _isRefreshing ? null : _refresh,
              child: Center(
                child: _isRefreshing
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.accent,
                        ),
                      )
                    : Icon(
                        Icons.refresh_rounded,
                        size: 18,
                        color: _hovered ? c.accent : c.textSecondary,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
