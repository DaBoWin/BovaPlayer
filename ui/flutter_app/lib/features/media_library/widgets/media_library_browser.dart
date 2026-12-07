import 'package:flutter/material.dart';

import '../../../core/theme/bova_icons.dart';
import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_card.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../models/network_file.dart';
import '../media_library_ui.dart';
import '../models/media_source.dart';

class MediaLibraryBrowserView extends StatelessWidget {
  final MediaSource source;
  final List<NetworkFile> items;
  final String currentPath;
  final bool isLoading;
  final String? errorMessage;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onNavigateTo;
  final ValueChanged<NetworkFile> onItemTap;
  final bool showNavigationHeader;

  const MediaLibraryBrowserView({
    super.key,
    required this.source,
    required this.items,
    required this.currentPath,
    required this.isLoading,
    required this.errorMessage,
    required this.onRefresh,
    required this.onNavigateTo,
    required this.onItemTap,
    this.showNavigationHeader = true,
  });

  String? _parentPath(String path) {
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;
    if (segments.length == 1) return '/';
    return '/${segments.sublist(0, segments.length - 1).join('/')}';
  }

  @override
  Widget build(BuildContext context) {
    final sortedItems = [...items]..sort((a, b) {
        if (a.isDirectory != b.isDirectory) {
          return a.isDirectory ? -1 : 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final isMobile = DesignSystem.isMobile(context);
    final parentPath = _parentPath(currentPath);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DesignSystem.space4,
        DesignSystem.space4,
        DesignSystem.space4,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showNavigationHeader) ...[
            _BrowserHero(
              source: source,
              currentPath: currentPath,
              onRefresh: onRefresh,
              onNavigateUp:
                  parentPath != null ? () => onNavigateTo(parentPath) : null,
            ),
            const SizedBox(height: DesignSystem.space4),
            _BreadcrumbRow(
                currentPath: currentPath, onNavigateTo: onNavigateTo),
            const SizedBox(height: DesignSystem.space4),
          ],
          Expanded(
            child: AnimatedSwitcher(
              duration: DesignSystem.durationNormal,
              switchInCurve: DesignSystem.easeOutQuart,
              switchOutCurve: DesignSystem.easeOutQuart,
              child: isLoading
                  ? const _BrowserLoadingState()
                  : errorMessage != null
                      ? _BrowserErrorState(
                          message: errorMessage!, onRetry: onRefresh)
                      : sortedItems.isEmpty
                          ? const _BrowserEmptyState()
                          : ListView.separated(
                              key: ValueKey(currentPath),
                              padding: EdgeInsets.only(
                                bottom: isMobile ? 112 : DesignSystem.space6,
                              ),
                              itemCount: sortedItems.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: DesignSystem.space3),
                              itemBuilder: (context, index) {
                                final item = sortedItems[index];
                                return _FileItemCard(
                                  item: item,
                                  onTap: () => onItemTap(item),
                                );
                              },
                            ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrowserHero extends StatelessWidget {
  final MediaSource source;
  final String currentPath;
  final Future<void> Function() onRefresh;
  final VoidCallback? onNavigateUp;

  const _BrowserHero({
    required this.source,
    required this.currentPath,
    required this.onRefresh,
    this.onNavigateUp,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: DesignSystem.space3, vertical: DesignSystem.space2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      ),
      child: Row(
        children: [
          Icon(Icons.folder_open_rounded, size: 20, color: scheme.primary),
          const SizedBox(width: DesignSystem.space2),
          Expanded(
            child: Text(
              source.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: DesignSystem.textBase,
                fontWeight: DesignSystem.weightSemibold,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (onNavigateUp != null)
            IconButton(
              iconSize: 20,
              onPressed: onNavigateUp,
              tooltip: S.of(context).actionBack,
              icon: Icon(Icons.arrow_upward_rounded,
                  color: scheme.onSurfaceVariant),
            ),
          IconButton(
            iconSize: 20,
            onPressed: onRefresh,
            tooltip: S.of(context).browserRefreshDir,
            icon: Icon(Icons.refresh_rounded, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _BreadcrumbRow extends StatelessWidget {
  final String currentPath;
  final ValueChanged<String> onNavigateTo;

  const _BreadcrumbRow({
    required this.currentPath,
    required this.onNavigateTo,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final segments =
        currentPath.split('/').where((item) => item.isNotEmpty).toList();
    final children = <Widget>[
      _BreadcrumbChip(
        label: S.of(context).browserRootDir,
        isActive: segments.isEmpty,
        onTap: currentPath == '/' ? null : () => onNavigateTo('/'),
      ),
    ];

    var accumulator = '';
    for (var index = 0; index < segments.length; index++) {
      accumulator += '/${segments[index]}';
      children.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: DesignSystem.space1),
        child: Icon(
          BovaIcons.chevronRight,
          size: 16,
          color: scheme.onSurface.withValues(alpha: 0.4),
        ),
      ));
      children.add(
        _BreadcrumbChip(
          label: segments[index],
          isActive: index == segments.length - 1,
          onTap: index == segments.length - 1
              ? null
              : () => onNavigateTo(accumulator),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );
  }
}

class _BreadcrumbChip extends StatelessWidget {
  final String label;
  final bool isActive;
  final VoidCallback? onTap;

  const _BreadcrumbChip({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: isActive
          ? scheme.primary.withValues(alpha: isDark ? 0.2 : 0.12)
          : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: DesignSystem.space3,
            vertical: DesignSystem.space2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: isActive
                  ? scheme.primary.withValues(alpha: 0.4)
                  : scheme.outline.withValues(alpha: 0.18),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: DesignSystem.textXs,
              fontWeight: isActive
                  ? DesignSystem.weightSemibold
                  : DesignSystem.weightMedium,
              color: isActive ? scheme.primary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _BrowserLoadingState extends StatelessWidget {
  const _BrowserLoadingState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: scheme.primary),
          const SizedBox(height: DesignSystem.space4),
          Text(
            S.of(context).browserLoadingDir,
            style: TextStyle(
              fontSize: DesignSystem.textSm,
              color: scheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
        ],
      ),
    );
  }
}

class _BrowserErrorState extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const _BrowserErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: BovaCard(
          padding: const EdgeInsets.all(DesignSystem.space6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: scheme.error.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
                ),
                child: Icon(
                  Icons.wifi_tethering_error_rounded,
                  color: scheme.error,
                  size: 30,
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              Text(
                S.of(context).browserLoadFailed,
                style: TextStyle(
                  fontSize: DesignSystem.textLg,
                  fontWeight: DesignSystem.weightSemibold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: DesignSystem.space2),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  color: scheme.onSurface.withValues(alpha: 0.65),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: DesignSystem.space5),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(BovaIcons.refreshOutline),
                label: Text(S.of(context).browserReload),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrowserEmptyState extends StatelessWidget {
  const _BrowserEmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: BovaCard(
          padding: const EdgeInsets.all(DesignSystem.space6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
                ),
                child: Icon(
                  BovaIcons.folderOpen,
                  color: scheme.onSurface.withValues(alpha: 0.55),
                  size: 30,
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              Text(
                S.of(context).browserDirEmpty,
                style: TextStyle(
                  fontSize: DesignSystem.textLg,
                  fontWeight: DesignSystem.weightSemibold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: DesignSystem.space2),
              Text(
                S.of(context).browserDirEmptyHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: DesignSystem.textSm,
                  color: scheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FileItemCard extends StatelessWidget {
  final NetworkFile item;
  final VoidCallback onTap;

  const _FileItemCard({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visual = mediaFileVisual(item, context: context);
    final meta = item.isDirectory
        ? '${S.of(context).browserFolder} · ${S.of(context).browserClickToEnter}'
        : '${item.sizeFormatted}${item.modified != null ? ' · ${formatMediaLibraryTime(item.modified!)}' : ''}';

    return BovaCard(
      onTap: onTap,
      padding: const EdgeInsets.all(DesignSystem.space4),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: visual.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
            ),
            child: Icon(visual.icon, color: visual.color, size: 22),
          ),
          const SizedBox(width: DesignSystem.space4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DesignSystem.textBase,
                    fontWeight: DesignSystem.weightSemibold,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: DesignSystem.space1),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DesignSystem.textXs,
                    color: scheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: DesignSystem.space3),
          Icon(
            item.isDirectory
                ? BovaIcons.chevronRight
                : Icons.play_arrow_rounded,
            color: scheme.onSurface.withValues(alpha: 0.55),
          ),
        ],
      ),
    );
  }
}
