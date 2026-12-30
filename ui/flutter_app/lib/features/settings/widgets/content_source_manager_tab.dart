import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../content_sources/models/content_source.dart';
import '../../content_sources/services/content_source_client.dart';
import '../../content_sources/services/content_source_store.dart';
import '../../content_sources/services/webox_js_bridge.dart';
import '../../quark/services/wogg_builtin_plugin.dart';

class ContentSourceManagerTab extends StatefulWidget {
  const ContentSourceManagerTab({
    super.key,
    required this.type,
    required this.store,
  });

  final ContentSourceType type;
  final ContentSourceStore store;

  @override
  State<ContentSourceManagerTab> createState() =>
      _ContentSourceManagerTabState();
}

class _ContentSourceManagerTabState extends State<ContentSourceManagerTab> {
  final _client = ContentSourceClient();
  String? _testingId;

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: isError ? TextStyle(color: scheme.onError) : null,
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? scheme.error : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
          ),
        ),
      );
  }

  Future<void> _showManifestImportDialog() async {
    final result = await showDialog<ManifestImportResult>(
      context: context,
      builder: (_) => _ManifestImportDialog(store: widget.store),
    );
    if (result == null || !mounted) return;
    _showSnack(
      '已从「${result.manifestName}」导入 ${result.addedCount} 个源'
      '${result.skippedCount > 0 ? '（跳过 ${result.skippedCount} 个重复项）' : ''}',
    );
  }

  Future<void> _showAddOrEditDialog({ContentSource? existing}) async {
    final savedId = await showDialog<String>(
      context: context,
      builder: (_) => _AddOrEditSourceDialog(
        type: widget.type,
        store: widget.store,
        existing: existing,
      ),
    );
    if (savedId != null) {
      _client.invalidateSourceCache(savedId);
    }
  }

  Future<void> _testSource(ContentSource source) async {
    setState(() => _testingId = source.id);
    try {
      final result = await _client.browse(source, page: 1);
      if (!mounted) return;
      _showSnack(
        '「${source.name}」连通正常：加载到 ${result.items.length} 条内容，${result.categories.length} 个分类',
      );
    } catch (e) {
      if (!mounted) return;
      _showSnack('「${source.name}」测试失败：$e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _testingId = null);
      }
    }
  }

  Future<void> _showJsSettingsDialog(ContentSource source) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _JsSettingsDialog(
        store: widget.store,
        source: source,
      ),
    );
    if (saved == true) {
      _client.invalidateSourceCache(source.id);
    }
  }

  Future<void> _installBuiltinWogg() async {
    ContentSource? existing;
    for (final s in widget.store.sources) {
      if (s.id == woggBuiltinPluginId) {
        existing = s;
        break;
      }
    }
    await widget.store.addOrUpdateSource(
      ContentSource(
        id: woggBuiltinPluginId,
        name: existing?.name.trim().isNotEmpty == true ? existing!.name : '玩偶4K',
        type: ContentSourceType.js,
        url: woggBuiltinWeBoxJs,
        logo: existing?.logo,
        subType: existing?.subType,
        enabled: true,
        userAgent: existing?.userAgent,
        referer: existing?.referer,
        settings: existing?.settings ?? const {},
        createdAtMs:
            existing?.createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
      ),
    );
    _client.invalidateSourceCache(woggBuiltinPluginId);
    if (!mounted) return;
    _showSnack('已添加「玩偶4K」JS 内容源');
  }

  Future<void> _confirmClearType() async {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _panelColor(theme),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
          side: BorderSide(color: _panelBorderColor(theme)),
        ),
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: scheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
              ),
              child: Icon(
                CupertinoIcons.exclamationmark_triangle,
                size: 17,
                color: scheme.error,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '清空所有${widget.type.title}？',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          '此操作会移除当前标签页下的全部源配置。',
          style: TextStyle(
            fontSize: 13.5,
            color: scheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              minimumSize: const Size(0, 40),
            ),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.store.clearType(widget.type);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = widget.store.sourcesOfType(widget.type);
    final enabledCount = items.where((s) => s.enabled).length;
    final horizontalPadding = DesignSystem.isMobile(context)
        ? DesignSystem.space4
        : DesignSystem.space6;

    final compactFilledStyle = FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
    );
    final compactOutlinedStyle = OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
    );
    final compactTextStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      minimumSize: const Size(0, 40),
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        DesignSystem.space4,
        horizontalPadding,
        DesignSystem.space8,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: DesignSystem.isDesktop(context) ? 740 : 560,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Overview & Actions grouped panel
              _GroupedPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.12),
                              borderRadius:
                                  BorderRadius.circular(DesignSystem.radiusLg),
                            ),
                            child: Icon(
                              _sourceCupertinoIcon(widget.type),
                              color: scheme.primary,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      widget.type.title,
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    _StatusPill(
                                      label: items.isEmpty
                                          ? '0 个源'
                                          : '$enabledCount / ${items.length} 已启用',
                                      color: items.isEmpty
                                          ? scheme.onSurfaceVariant
                                          : scheme.primary,
                                      tabular: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  widget.type.description,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: scheme.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const _HairlineDivider(),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Wrap(
                        spacing: DesignSystem.space2,
                        runSpacing: DesignSystem.space2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _showAddOrEditDialog(),
                            style: compactFilledStyle,
                            icon: const Icon(CupertinoIcons.plus, size: 16),
                            label: Text('添加${widget.type.shortLabel}源'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _showManifestImportDialog,
                            style: compactOutlinedStyle,
                            icon: const Icon(
                              CupertinoIcons.tray_arrow_down,
                              size: 16,
                            ),
                            label: const Text('导入订阅 / WeBox JSON'),
                          ),
                          if (widget.type == ContentSourceType.js)
                            OutlinedButton.icon(
                              onPressed: _installBuiltinWogg,
                              style: compactOutlinedStyle,
                              icon: const Icon(
                                CupertinoIcons.sparkles,
                                size: 16,
                              ),
                              label: const Text('添加玩偶4K JS'),
                            ),
                          if (items.isNotEmpty)
                            TextButton.icon(
                              onPressed: _confirmClearType,
                              style: compactTextStyle.copyWith(
                                foregroundColor:
                                    WidgetStatePropertyAll(scheme.error),
                              ),
                              icon: Icon(
                                CupertinoIcons.trash,
                                size: 16,
                                color: scheme.error,
                              ),
                              label: Text(
                                '清空',
                                style: TextStyle(color: scheme.error),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              if (items.isEmpty)
                _GroupedPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignSystem.space5,
                    vertical: DesignSystem.space8,
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.09),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.16),
                          ),
                        ),
                        child: Icon(
                          _sourceCupertinoIcon(widget.type),
                          size: 24,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      Text(
                        '暂未添加${widget.type.title}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Text(
                          '可点击上方「导入订阅 / WeBox JSON」批量导入，或手动添加单条源。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                _GroupedPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0)
                          const _HairlineDivider(indent: 16, endIndent: 16),
                        _SourceItemRow(
                          source: items[i],
                          type: widget.type,
                          displayUrl: _displaySourceSummary(items[i]),
                          isTesting: _testingId == items[i].id,
                          canTest: widget.type != ContentSourceType.js ||
                              WeBoxJsBridge.isSupported,
                          onTest: () => _testSource(items[i]),
                          onConfigureJs: () => _showJsSettingsDialog(items[i]),
                          onEdit: () =>
                              _showAddOrEditDialog(existing: items[i]),
                          onDelete: () {
                            _client.invalidateSourceCache(items[i].id);
                            widget.store.removeSource(items[i].id);
                          },
                          onToggle: (val) => widget.store
                              .toggleSourceEnabled(items[i].id, val),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _displaySourceSummary(ContentSource source) {
    final trimmed = source.url.trim();
    if (source.type == ContentSourceType.js && _looksLikeInlineJs(trimmed)) {
      final site = source.settings['site']?.toString().trim();
      if (site != null && site.isNotEmpty) {
        return '内嵌 JS 插件 · 站点：$site';
      }
      return '内嵌 WeBox JS 插件脚本 (${trimmed.length} 字符)';
    }
    return trimmed;
  }
}

class _SourceItemRow extends StatefulWidget {
  const _SourceItemRow({
    required this.source,
    required this.type,
    required this.displayUrl,
    required this.isTesting,
    required this.canTest,
    required this.onTest,
    required this.onConfigureJs,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  final ContentSource source;
  final ContentSourceType type;
  final String displayUrl;
  final bool isTesting;
  final bool canTest;
  final VoidCallback onTest;
  final VoidCallback onConfigureJs;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  @override
  State<_SourceItemRow> createState() => _SourceItemRowState();
}

class _SourceItemRowState extends State<_SourceItemRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final enabled = widget.source.enabled;

    final actionButtons = <Widget>[
      if (widget.canTest)
        _RowIconAction(
          tooltip: '测试连通',
          onPressed: widget.isTesting ? null : widget.onTest,
          icon: widget.isTesting
              ? const CupertinoActivityIndicator(radius: 8)
              : Icon(
                  CupertinoIcons.wifi,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
        ),
      if (widget.type == ContentSourceType.js)
        _RowIconAction(
          tooltip: '配置参数 (站点 / Cookie)',
          onPressed: widget.onConfigureJs,
          icon: Icon(
            CupertinoIcons.slider_horizontal_3,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ),
      _RowIconAction(
        tooltip: '编辑',
        onPressed: widget.onEdit,
        icon: Icon(
          CupertinoIcons.pencil,
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
      ),
      _RowIconAction(
        tooltip: '删除',
        onPressed: widget.onDelete,
        hoverTint: scheme.error.withValues(alpha: 0.12),
        icon: Icon(
          CupertinoIcons.trash,
          size: 18,
          color: scheme.error.withValues(alpha: 0.85),
        ),
      ),
      const SizedBox(width: 2),
      Switch.adaptive(
        value: enabled,
        activeTrackColor: scheme.primary,
        onChanged: widget.onToggle,
      ),
    ];

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: DesignSystem.motion(context),
        color: _hovered
            ? scheme.onSurface.withValues(alpha: isDark ? 0.045 : 0.03)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final textScale =
                MediaQuery.textScalerOf(context).scale(14) / 14.0;
            final isCompact =
                constraints.maxWidth < (textScale > 1.15 ? 540 : 480);

            final infoRow = Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AnimatedOpacity(
                  duration: DesignSystem.motion(context),
                  opacity: enabled ? 1.0 : 0.55,
                  child: _SourceLogoAvatar(source: widget.source),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            widget.source.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: enabled
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                          _StatusPill(
                            label: widget.source.formatBadge,
                            color: scheme.primary,
                            compact: true,
                          ),
                          if (!enabled)
                            _StatusPill(
                              label: '已停用',
                              color: scheme.onSurfaceVariant,
                              compact: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.displayUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isCompact) ...[
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: actionButtons,
                  ),
                ],
              ],
            );

            if (!isCompact) return infoRow;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                infoRow,
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 2,
                  runSpacing: 4,
                  children: actionButtons,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RowIconAction extends StatefulWidget {
  const _RowIconAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.hoverTint,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;
  final Color? hoverTint;

  @override
  State<_RowIconAction> createState() => _RowIconActionState();
}

class _RowIconActionState extends State<_RowIconAction> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: DesignSystem.motion(context),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
        border: Border.all(
          color: _focused
              ? scheme.primary.withValues(alpha: 0.85)
              : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Focus(
        onFocusChange: (f) => setState(() => _focused = f),
        child: IconButton(
          tooltip: widget.tooltip,
          onPressed: widget.onPressed,
          icon: widget.icon,
          hoverColor: widget.hoverTint ??
              scheme.onSurface.withValues(alpha: 0.08),
          focusColor: Colors.transparent,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          padding: const EdgeInsets.all(6),
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }
}

bool _looksLikeInlineJs(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  return !trimmed.startsWith('http://') &&
      !trimmed.startsWith('https://') &&
      !ContentSourceStore.isLocalFilePath(trimmed) &&
      (trimmed.contains('WeBox.define') ||
          trimmed.contains('\n') ||
          trimmed.length > 260);
}

IconData _sourceCupertinoIcon(ContentSourceType type) {
  switch (type) {
    case ContentSourceType.json:
      return CupertinoIcons.doc_text;
    case ContentSourceType.js:
      return CupertinoIcons.chevron_left_slash_chevron_right;
    case ContentSourceType.vod:
      return CupertinoIcons.square_stack_3d_up;
    case ContentSourceType.m3u:
      return CupertinoIcons.tv;
  }
}

Color _panelColor(ThemeData theme) =>
    theme.cardTheme.color ?? theme.colorScheme.surfaceContainerHighest;

Color _panelBorderColor(ThemeData theme) {
  final shape = theme.cardTheme.shape;
  if (shape is RoundedRectangleBorder && shape.side != BorderSide.none) {
    return shape.side.color;
  }
  final isDark = theme.brightness == Brightness.dark;
  return theme.colorScheme.outlineVariant
      .withValues(alpha: isDark ? 0.85 : 0.7);
}

InputDecoration _dialogFieldDecoration(
  BuildContext context, {
  required String labelText,
  String? hintText,
  Widget? suffixIcon,
  bool alignLabelWithHint = false,
}) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    alignLabelWithHint: alignLabelWithHint,
    suffixIcon: suffixIcon,
    isDense: true,
    filled: true,
    fillColor: scheme.onSurface.withValues(alpha: isDark ? 0.065 : 0.045),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.7),
      ),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      borderSide: BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.65),
      ),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    ),
  );
}

class _GroupedPanel extends StatelessWidget {
  const _GroupedPanel({
    required this.child,
    this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: _panelColor(theme),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
        side: BorderSide(color: _panelBorderColor(theme), width: 0.9),
      ),
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider({this.indent = 0, this.endIndent = 0});

  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Divider(
      height: 1,
      thickness: 0.8,
      indent: indent,
      endIndent: endIndent,
      color: theme.colorScheme.outlineVariant
          .withValues(alpha: isDark ? 0.65 : 0.55),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.color,
    this.compact = false,
    this.tabular = false,
  });

  final String label;
  final Color color;
  final bool compact;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.30 : 0.22),
          width: 0.7,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w600,
          color: color,
          height: 1.2,
          fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
        ),
      ),
    );
  }
}

class _InteractivePill extends StatefulWidget {
  const _InteractivePill({
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool selected;
  final bool enabled;

  @override
  State<_InteractivePill> createState() => _InteractivePillState();
}

class _InteractivePillState extends State<_InteractivePill> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = DesignSystem.motion(context);

    final bgColor = widget.selected
        ? scheme.primary
        : (_hovered
            ? scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.07)
            : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.045));
    final fgColor = widget.selected
        ? scheme.onPrimary
        : (widget.enabled
            ? scheme.onSurface
            : scheme.onSurfaceVariant.withValues(alpha: 0.5));
    final borderColor = _focused
        ? scheme.primary
        : (widget.selected
            ? Colors.transparent
            : scheme.outlineVariant.withValues(alpha: isDark ? 0.75 : 0.65));

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: widget.enabled ? widget.onTap : null,
        onHover: (v) => setState(() => _hovered = v),
        onFocusChange: (v) => setState(() => _focused = v),
        borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(DesignSystem.radiusFull),
            border: Border.all(
              color: borderColor,
              width: _focused ? 1.5 : 0.9,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: 14,
                  color: widget.selected ? scheme.onPrimary : scheme.primary,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight:
                      widget.selected ? FontWeight.w600 : FontWeight.w500,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialogSheetFrame extends StatelessWidget {
  const _DialogSheetFrame({
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
    this.maxWidth = 480,
    this.onClose,
  });

  final IconData icon;
  final String title;
  final Widget body;
  final List<Widget> actions;
  final double maxWidth;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxHeight),
        child: Material(
          color: _panelColor(theme),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DesignSystem.radius2xl),
            side: BorderSide(color: _panelBorderColor(theme), width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius:
                            BorderRadius.circular(DesignSystem.radiusLg),
                      ),
                      child: Icon(icon, size: 17, color: scheme.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (onClose != null)
                      IconButton(
                        tooltip: '关闭',
                        onPressed: onClose,
                        icon: Icon(
                          CupertinoIcons.xmark,
                          size: 17,
                          color: scheme.onSurfaceVariant,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
              const _HairlineDivider(),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: body,
                ),
              ),
              const _HairlineDivider(),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorCallout extends StatelessWidget {
  const _ErrorCallout({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(
          color: scheme.error.withValues(alpha: 0.25),
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 16,
            color: scheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ManifestImportDialog extends StatefulWidget {
  const _ManifestImportDialog({required this.store});

  final ContentSourceStore store;

  @override
  State<_ManifestImportDialog> createState() => _ManifestImportDialogState();
}

class _ManifestImportDialogState extends State<_ManifestImportDialog> {
  final _controller = TextEditingController();
  bool _isImporting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json', 'js', 'm3u', 'm3u8', 'txt'],
    );
    if (!mounted) return;
    final path = picked?.files.firstOrNull?.path;
    if (path != null && path.isNotEmpty) {
      _controller.text = path;
    }
  }

  Future<void> _submit() async {
    setState(() {
      _isImporting = true;
      _error = null;
    });
    try {
      final result = await widget.store.importFromInput(_controller.text);
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isImporting = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _DialogSheetFrame(
      icon: CupertinoIcons.tray_arrow_down,
      title: '导入源合集 / 订阅',
      onClose: _isImporting ? null : () => Navigator.of(context).pop(),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '支持 WeBox / iPlayR 源合集 URL、本地 .json/.m3u/.js 文件或直接粘贴 JSON / JS 内容，将自动按 JSON / JS / VOD / M3U 分类导入。',
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: DesignSystem.space3),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InteractivePill(
                icon: CupertinoIcons.bolt,
                label: '填入 WeBox 示例源',
                enabled: !_isImporting,
                onTap: () {
                  _controller.text = 'https://ddgksf2013.top/webox/index.json';
                },
              ),
              _InteractivePill(
                icon: CupertinoIcons.folder_open,
                label: '选择本地文件',
                enabled: !_isImporting,
                onTap: _pickFile,
              ),
            ],
          ),
          const SizedBox(height: DesignSystem.space3),
          TextField(
            controller: _controller,
            maxLines: 4,
            minLines: 1,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!_isImporting) _submit();
            },
            decoration: _dialogFieldDecoration(
              context,
              labelText: '订阅 URL、本地文件路径或 JSON / JS 内容',
              hintText:
                  'https://ddgksf2013.top/webox/index.json 或 /path/to/rule.json',
              alignLabelWithHint: true,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: DesignSystem.space3),
            _ErrorCallout(message: _error!),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isImporting ? null : () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            minimumSize: const Size(0, 40),
          ),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _isImporting ? null : _submit,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            minimumSize: const Size(0, 40),
          ),
          icon: _isImporting
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onPrimary,
                  ),
                )
              : const Icon(CupertinoIcons.arrow_down_circle, size: 17),
          label: Text(_isImporting ? '导入中...' : '立即导入'),
        ),
      ],
    );
  }
}

class _AddOrEditSourceDialog extends StatefulWidget {
  const _AddOrEditSourceDialog({
    required this.type,
    required this.store,
    this.existing,
  });

  final ContentSourceType type;
  final ContentSourceStore store;
  final ContentSource? existing;

  @override
  State<_AddOrEditSourceDialog> createState() => _AddOrEditSourceDialogState();
}

class _AddOrEditSourceDialogState extends State<_AddOrEditSourceDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _logoCtrl;
  final _urlFocus = FocusNode();
  final _logoFocus = FocusNode();
  String? _subType;
  String? _error;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _urlCtrl = TextEditingController(text: widget.existing?.url ?? '');
    _logoCtrl = TextEditingController(text: widget.existing?.logo ?? '');
    _subType = widget.existing?.subType ??
        (widget.type == ContentSourceType.vod ? 'vod' : null);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _logoCtrl.dispose();
    _urlFocus.dispose();
    _logoFocus.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final exts = switch (widget.type) {
      ContentSourceType.json => const ['json'],
      ContentSourceType.js => const ['js'],
      ContentSourceType.m3u => const ['m3u', 'm3u8', 'txt'],
      ContentSourceType.vod => const ['json', 'xml', 'txt'],
    };
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: exts,
    );
    if (!mounted) return;
    final path = picked?.files.firstOrNull?.path;
    if (path == null || path.isEmpty) return;

    _urlCtrl.text = path;
    if (_nameCtrl.text.trim().isEmpty) {
      var inferred = path
          .split(Platform.pathSeparator)
          .last
          .replaceFirst(RegExp(r'\.[^.]+$'), '');
      if (widget.type == ContentSourceType.json) {
        try {
          final text = utf8.decode(
            await File(path).readAsBytes(),
            allowMalformed: true,
          );
          final decoded = jsonDecode(text);
          if (decoded is Map &&
              decoded['title']?.toString().trim().isNotEmpty == true) {
            inferred = decoded['title'].toString().trim();
          }
        } catch (_) {}
      } else if (widget.type == ContentSourceType.js) {
        try {
          final text = utf8.decode(
            await File(path).readAsBytes(),
            allowMalformed: true,
          );
          inferred = ContentSourceStore.extractJsName(text) ?? inferred;
        } catch (_) {}
      }
      if (!mounted) return;
      _nameCtrl.text = inferred;
    }
    setState(() {});
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (name.isEmpty || url.isEmpty) {
      setState(() => _error = '名称和地址不能为空');
      return;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    final logo = _logoCtrl.text.trim();
    final existing = widget.existing;
    final hash = url.hashCode.toUnsigned(32).toRadixString(16);
    final source = existing != null
        ? ContentSource(
            id: existing.id,
            name: name,
            type: widget.type,
            url: url,
            logo: logo.isEmpty ? null : logo,
            subType: _subType,
            enabled: existing.enabled,
            userAgent: existing.userAgent,
            referer: existing.referer,
            settings: existing.settings,
            createdAtMs: existing.createdAtMs,
          )
        : ContentSource(
            id: '${widget.type.storageKey}_$hash',
            name: name,
            type: widget.type,
            url: url,
            logo: logo.isEmpty ? null : logo,
            subType: _subType,
            enabled: true,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          );

    await widget.store.addOrUpdateSource(source);
    if (!mounted) return;
    Navigator.of(context).pop(source.id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isInlineJs =
        widget.type == ContentSourceType.js && _looksLikeInlineJs(_urlCtrl.text);

    return _DialogSheetFrame(
      icon: widget.existing == null
          ? CupertinoIcons.plus_circle
          : CupertinoIcons.pencil,
      title: widget.existing == null
          ? '添加${widget.type.title}'
          : '编辑${widget.type.title}',
      onClose: _isSaving ? null : () => Navigator.of(context).pop(),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _nameCtrl,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _urlFocus.requestFocus(),
            decoration: _dialogFieldDecoration(
              context,
              labelText: '源名称',
              hintText: '例如：电影天堂 / 央视直播',
            ),
          ),
          const SizedBox(height: DesignSystem.space3),
          if (isInlineJs) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              margin: const EdgeInsets.only(bottom: DesignSystem.space3),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.22),
                  width: 0.8,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    CupertinoIcons.info_circle,
                    size: 16,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '当前为内嵌 JS 插件脚本；如需配置站点域名、优先网盘或 Cookie，请点击列表中的「配置参数 (滑块图标)」。',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          TextField(
            controller: _urlCtrl,
            focusNode: _urlFocus,
            maxLines: isInlineJs ? 7 : 3,
            minLines: isInlineJs ? 4 : 1,
            style: isInlineJs
                ? const TextStyle(fontSize: 12, fontFamily: 'monospace')
                : null,
            decoration: _dialogFieldDecoration(
              context,
              labelText: switch (widget.type) {
                ContentSourceType.m3u => 'M3U 链接、本地文件路径或 #EXTM3U 内容',
                ContentSourceType.js => isInlineJs
                    ? 'JS 插件脚本代码（或改填 .js 文件地址）'
                    : 'JS 插件 URL、本地 .js 路径或脚本内容',
                _ => '源地址 URL、本地文件路径或规则内容',
              },
              hintText: switch (widget.type) {
                ContentSourceType.json =>
                  'https://.../libvio2.json 或本地 .json 文件',
                ContentSourceType.js => 'https://.../plugin.js 或本地 .js 文件',
                ContentSourceType.vod => 'https://.../api.php/provide/vod',
                ContentSourceType.m3u => 'https://.../iptv.m3u 或本地 .m3u 文件',
              },
              alignLabelWithHint: isInlineJs,
              suffixIcon: IconButton(
                tooltip: '选择本地文件',
                icon: const Icon(CupertinoIcons.folder_open, size: 18),
                onPressed: _isSaving ? null : _pickFile,
              ),
            ),
          ),
          if (widget.type == ContentSourceType.vod) ...[
            const SizedBox(height: DesignSystem.space3),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '接口格式：',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                _InteractivePill(
                  label: 'JSON (VOD)',
                  selected: _subType != 'xml',
                  onTap: () => setState(() => _subType = 'vod'),
                ),
                _InteractivePill(
                  label: 'XML',
                  selected: _subType == 'xml',
                  onTap: () => setState(() => _subType = 'xml'),
                ),
              ],
            ),
          ],
          const SizedBox(height: DesignSystem.space3),
          TextField(
            controller: _logoCtrl,
            focusNode: _logoFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!_isSaving) _save();
            },
            decoration: _dialogFieldDecoration(
              context,
              labelText: '图标地址（可选）',
              hintText: 'https://.../icon.png',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: DesignSystem.space3),
            _ErrorCallout(message: _error!),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            minimumSize: const Size(0, 40),
          ),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            minimumSize: const Size(0, 40),
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _JsSettingsDialog extends StatefulWidget {
  const _JsSettingsDialog({
    required this.store,
    required this.source,
  });

  final ContentSourceStore store;
  final ContentSource source;

  @override
  State<_JsSettingsDialog> createState() => _JsSettingsDialogState();
}

class _JsSettingsDialogState extends State<_JsSettingsDialog> {
  late final TextEditingController _siteCtrl;
  late final TextEditingController _preferDriveCtrl;
  late final TextEditingController _cookieCtrl;
  late final TextEditingController _modeCtrl;
  final _preferDriveFocus = FocusNode();
  final _cookieFocus = FocusNode();
  final _modeFocus = FocusNode();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final settings = widget.source.settings;
    _siteCtrl = TextEditingController(
      text: settings['site']?.toString() ?? '',
    );
    _preferDriveCtrl = TextEditingController(
      text: settings['preferDrive']?.toString() ?? '',
    );
    _cookieCtrl = TextEditingController(
      text: settings['cookie']?.toString() ?? '',
    );
    _modeCtrl = TextEditingController(
      text: settings['mode']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _siteCtrl.dispose();
    _preferDriveCtrl.dispose();
    _cookieCtrl.dispose();
    _modeCtrl.dispose();
    _preferDriveFocus.dispose();
    _cookieFocus.dispose();
    _modeFocus.dispose();
    super.dispose();
  }

  String _normalizeSiteInput(String raw) {
    var v = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (v.isEmpty) return '';
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(v)) {
      v = 'https://$v';
    }
    return v;
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    final nextSettings = Map<String, dynamic>.from(widget.source.settings);
    void setOrRemove(String key, String val) {
      final v = val.trim();
      if (v.isEmpty) {
        nextSettings.remove(key);
      } else {
        nextSettings[key] = v;
      }
    }

    setOrRemove('site', _normalizeSiteInput(_siteCtrl.text));
    setOrRemove('preferDrive', _preferDriveCtrl.text.toLowerCase());
    setOrRemove('cookie', _cookieCtrl.text);
    setOrRemove('mode', _modeCtrl.text);

    await widget.store.addOrUpdateSource(
      widget.source.copyWith(settings: nextSettings),
    );
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return _DialogSheetFrame(
      icon: CupertinoIcons.slider_horizontal_3,
      title: '配置「${widget.source.name}」参数',
      maxWidth: 460,
      onClose: _isSaving ? null : () => Navigator.of(context).pop(false),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _siteCtrl,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _preferDriveFocus.requestFocus(),
            decoration: _dialogFieldDecoration(
              context,
              labelText: '站点域名 site（可选）',
              hintText: '例如：https://woggpan.888484.xyz',
            ),
          ),
          const SizedBox(height: DesignSystem.space3),
          TextField(
            controller: _preferDriveCtrl,
            focusNode: _preferDriveFocus,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _cookieFocus.requestFocus(),
            decoration: _dialogFieldDecoration(
              context,
              labelText: '优先网盘线路 preferDrive（可选）',
              hintText: 'uc / pan123 / quark（默认 uc）',
            ),
          ),
          const SizedBox(height: DesignSystem.space3),
          TextField(
            controller: _cookieCtrl,
            focusNode: _cookieFocus,
            maxLines: 3,
            minLines: 1,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _modeFocus.requestFocus(),
            decoration: _dialogFieldDecoration(
              context,
              labelText: 'Cookie（过站点验证时填写，可选）',
              hintText: 'cf_clearance=...; ...',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: DesignSystem.space3),
          TextField(
            controller: _modeCtrl,
            focusNode: _modeFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!_isSaving) _save();
            },
            decoration: _dialogFieldDecoration(
              context,
              labelText: '模式 mode（可选）',
              hintText: '如站点特定模式标识',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            minimumSize: const Size(0, 40),
          ),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            minimumSize: const Size(0, 40),
          ),
          child: const Text('保存参数'),
        ),
      ],
    );
  }
}

class _SourceLogoAvatar extends StatelessWidget {
  const _SourceLogoAvatar({required this.source});

  final ContentSource source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final logo = source.logo;

    return Container(
      width: 40,
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(DesignSystem.radiusLg),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.75 : 0.6),
          width: 0.8,
        ),
      ),
      child: logo != null && logo.startsWith('http')
          ? Image.network(
              logo,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Icon(
                _sourceCupertinoIcon(source.type),
                color: scheme.primary,
                size: 19,
              ),
            )
          : Icon(
              _sourceCupertinoIcon(source.type),
              color: scheme.primary,
              size: 19,
            ),
    );
  }
}
