import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/design_system.dart';
import '../../../core/widgets/bova_card.dart';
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

  Future<void> _showManifestImportDialog() async {
    final result = await showDialog<ManifestImportResult>(
      context: context,
      builder: (_) => _ManifestImportDialog(store: widget.store),
    );
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已从「${result.manifestName}」导入 ${result.addedCount} 个源'
          '${result.skippedCount > 0 ? '（跳过 ${result.skippedCount} 个重复项）' : ''}',
        ),
      ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '「${source.name}」连通正常：加载到 ${result.items.length} 条内容，${result.categories.length} 个分类',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('「${source.name}」测试失败：$e')),
      );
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已添加「玩偶4K」JS 内容源')),
    );
  }

  Future<void> _confirmClearType() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('清空所有${widget.type.title}？'),
        content: const Text('此操作会移除当前标签页下的全部源配置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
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
    final scheme = Theme.of(context).colorScheme;
    final items = widget.store.sourcesOfType(widget.type);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        DesignSystem.isMobile(context)
            ? DesignSystem.space4
            : DesignSystem.space6,
        DesignSystem.space4,
        DesignSystem.isMobile(context)
            ? DesignSystem.space4
            : DesignSystem.space6,
        DesignSystem.space8,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: DesignSystem.isDesktop(context) ? 760 : 560,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BovaCard(
                padding: const EdgeInsets.all(DesignSystem.space4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.12),
                            borderRadius:
                                BorderRadius.circular(DesignSystem.radiusLg),
                          ),
                          child: Icon(
                            widget.type.icon,
                            color: scheme.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: DesignSystem.space3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${widget.type.title}（${items.length}）',
                                style: TextStyle(
                                  fontSize: DesignSystem.textBase,
                                  fontWeight: DesignSystem.weightSemibold,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.type.description,
                                style: TextStyle(
                                  fontSize: DesignSystem.textXs,
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: DesignSystem.space4),
                    Wrap(
                      spacing: DesignSystem.space2,
                      runSpacing: DesignSystem.space2,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _showAddOrEditDialog(),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text('添加${widget.type.shortLabel}源'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _showManifestImportDialog,
                          icon: const Icon(Icons.playlist_add_rounded, size: 18),
                          label: const Text('导入订阅 / WeBox JSON'),
                        ),
                        if (widget.type == ContentSourceType.js)
                          OutlinedButton.icon(
                            onPressed: _installBuiltinWogg,
                            icon: const Icon(Icons.auto_awesome_rounded,
                                size: 18),
                            label: const Text('添加玩偶4K JS'),
                          ),
                        if (items.isNotEmpty)
                          TextButton.icon(
                            onPressed: _confirmClearType,
                            icon: Icon(
                              Icons.delete_sweep_outlined,
                              size: 18,
                              color: scheme.error,
                            ),
                            label: Text(
                              '清空',
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: DesignSystem.space4),
              if (items.isEmpty)
                BovaCard(
                  padding: const EdgeInsets.all(DesignSystem.space6),
                  child: Column(
                    children: [
                      Icon(
                        widget.type.icon,
                        size: 38,
                        color: scheme.onSurface.withValues(alpha: 0.35),
                      ),
                      const SizedBox(height: DesignSystem.space3),
                      Text(
                        '暂未添加${widget.type.title}',
                        style: TextStyle(
                          fontSize: DesignSystem.textBase,
                          fontWeight: DesignSystem.weightSemibold,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '可点击上方「导入订阅 / WeBox JSON」批量导入，或手动添加单条源。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: DesignSystem.textXs,
                          color: scheme.onSurface.withValues(alpha: 0.58),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...items.map((source) {
                  final isTesting = _testingId == source.id;
                  final displayUrl = _displaySourceSummary(source);
                  final actions = <Widget>[
                    if (widget.type != ContentSourceType.js ||
                        WeBoxJsBridge.isSupported)
                      IconButton(
                        tooltip: '测试连通',
                        onPressed:
                            isTesting ? null : () => _testSource(source),
                        icon: isTesting
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.primary,
                                ),
                              )
                            : Icon(
                                Icons.network_check_rounded,
                                size: 20,
                                color:
                                    scheme.onSurface.withValues(alpha: 0.65),
                              ),
                      ),
                    if (widget.type == ContentSourceType.js)
                      IconButton(
                        tooltip: '配置参数 (站点 / Cookie)',
                        onPressed: () => _showJsSettingsDialog(source),
                        icon: Icon(
                          Icons.tune_rounded,
                          size: 19,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    IconButton(
                      tooltip: '编辑',
                      onPressed: () =>
                          _showAddOrEditDialog(existing: source),
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 19,
                        color: scheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                    IconButton(
                      tooltip: '删除',
                      onPressed: () {
                        _client.invalidateSourceCache(source.id);
                        widget.store.removeSource(source.id);
                      },
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 19,
                        color: scheme.error.withValues(alpha: 0.8),
                      ),
                    ),
                    Switch(
                      value: source.enabled,
                      onChanged: (val) =>
                          widget.store.toggleSourceEnabled(source.id, val),
                    ),
                  ];

                  return Padding(
                    padding: const EdgeInsets.only(bottom: DesignSystem.space3),
                    child: BovaCard(
                      padding: const EdgeInsets.all(DesignSystem.space4),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final isCompact = constraints.maxWidth < 460;
                          final infoSection = Row(
                            children: [
                              _SourceLogoAvatar(source: source),
                              const SizedBox(width: DesignSystem.space3),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            source.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: DesignSystem.textBase,
                                              fontWeight:
                                                  DesignSystem.weightSemibold,
                                              color: scheme.onSurface,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.primary
                                                .withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: Text(
                                            source.formatBadge,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight:
                                                  DesignSystem.weightSemibold,
                                              color: scheme.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      displayUrl,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: DesignSystem.textXs,
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.55),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isCompact) ...actions,
                            ],
                          );
                          if (!isCompact) return infoSection;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              infoSection,
                              const SizedBox(height: DesignSystem.space2),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: actions,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  );
                }),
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
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
      title: const Text('导入源合集 / 订阅'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '支持 WeBox / iPlayR 源合集 URL、本地 .json/.m3u/.js 文件或直接粘贴 JSON / JS 内容，将自动按 JSON / JS / VOD / M3U 分类导入。',
                style: TextStyle(
                  fontSize: DesignSystem.textXs,
                  color: scheme.onSurface.withValues(alpha: 0.65),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: DesignSystem.space3),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: Icon(
                      Icons.bolt_rounded,
                      size: 16,
                      color: scheme.primary,
                    ),
                    label: const Text('填入 WeBox 示例源'),
                    onPressed: _isImporting
                        ? null
                        : () {
                            _controller.text =
                                'https://ddgksf2013.top/webox/index.json';
                          },
                  ),
                  ActionChip(
                    avatar: Icon(
                      Icons.folder_open_rounded,
                      size: 16,
                      color: scheme.primary,
                    ),
                    label: const Text('选择本地文件'),
                    onPressed: _isImporting ? null : _pickFile,
                  ),
                ],
              ),
              const SizedBox(height: DesignSystem.space3),
              TextField(
                controller: _controller,
                maxLines: 4,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: '订阅 URL、本地文件路径或 JSON / JS 内容',
                  hintText:
                      'https://ddgksf2013.top/webox/index.json 或 /path/to/rule.json',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: DesignSystem.space2),
                Text(
                  _error!,
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: DesignSystem.textXs,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isImporting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _isImporting ? null : _submit,
          icon: _isImporting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.download_rounded, size: 18),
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

    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
      title: Text(widget.existing == null
          ? '添加${widget.type.title}'
          : '编辑${widget.type.title}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: '源名称',
                  hintText: '例如：电影天堂 / 央视直播',
                ),
              ),
              const SizedBox(height: DesignSystem.space3),
              if (isInlineJs) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: DesignSystem.space3),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
                  ),
                  child: Text(
                    '当前为内嵌 JS 插件脚本；如需配置站点域名、优先网盘或 Cookie，请点击列表中的「配置参数 (滑块图标)」。',
                    style: TextStyle(
                      fontSize: DesignSystem.textXs,
                      color: scheme.onSurface.withValues(alpha: 0.78),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
              TextField(
                controller: _urlCtrl,
                maxLines: isInlineJs ? 7 : 3,
                minLines: isInlineJs ? 4 : 1,
                style: isInlineJs
                    ? const TextStyle(fontSize: 12, fontFamily: 'monospace')
                    : null,
                decoration: InputDecoration(
                  labelText: switch (widget.type) {
                    ContentSourceType.m3u => 'M3U 链接、本地文件路径或 #EXTM3U 内容',
                    ContentSourceType.js =>
                      isInlineJs ? 'JS 插件脚本代码（或改填 .js 文件地址）' : 'JS 插件 URL、本地 .js 路径或脚本内容',
                    _ => '源地址 URL、本地文件路径或规则内容',
                  },
                  hintText: switch (widget.type) {
                    ContentSourceType.json =>
                      'https://.../libvio2.json 或本地 .json 文件',
                    ContentSourceType.js =>
                      'https://.../plugin.js 或本地 .js 文件',
                    ContentSourceType.vod =>
                      'https://.../api.php/provide/vod',
                    ContentSourceType.m3u =>
                      'https://.../iptv.m3u 或本地 .m3u 文件',
                  },
                  suffixIcon: IconButton(
                    tooltip: '选择本地文件',
                    icon: const Icon(Icons.folder_open_rounded),
                    onPressed: _isSaving ? null : _pickFile,
                  ),
                ),
              ),
              if (widget.type == ContentSourceType.vod) ...[
                const SizedBox(height: DesignSystem.space3),
                Row(
                  children: [
                    Text(
                      '接口格式：',
                      style: TextStyle(
                        fontSize: DesignSystem.textSm,
                        color: scheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('JSON (VOD)'),
                      selected: _subType != 'xml',
                      onSelected: (_) => setState(() => _subType = 'vod'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('XML'),
                      selected: _subType == 'xml',
                      onSelected: (_) => setState(() => _subType = 'xml'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: DesignSystem.space3),
              TextField(
                controller: _logoCtrl,
                decoration: const InputDecoration(
                  labelText: '图标地址（可选）',
                  hintText: 'https://.../icon.png',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: DesignSystem.space2),
                Text(
                  _error!,
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: DesignSystem.textXs,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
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
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DesignSystem.radiusXl),
      ),
      title: Text('配置「${widget.source.name}」参数'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _siteCtrl,
                decoration: const InputDecoration(
                  labelText: '站点域名 site（可选）',
                  hintText: '例如：https://woggpan.888484.xyz',
                ),
              ),
              const SizedBox(height: DesignSystem.space3),
              TextField(
                controller: _preferDriveCtrl,
                decoration: const InputDecoration(
                  labelText: '优先网盘线路 preferDrive（可选）',
                  hintText: 'uc / pan123 / quark（默认 uc）',
                ),
              ),
              const SizedBox(height: DesignSystem.space3),
              TextField(
                controller: _cookieCtrl,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: 'Cookie（过站点验证时填写，可选）',
                  hintText: 'cf_clearance=...; ...',
                ),
              ),
              const SizedBox(height: DesignSystem.space3),
              TextField(
                controller: _modeCtrl,
                decoration: const InputDecoration(
                  labelText: '模式 mode（可选）',
                  hintText: '如站点特定模式标识',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _save,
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
    final scheme = Theme.of(context).colorScheme;
    final logo = source.logo;
    return ClipRRect(
      borderRadius: BorderRadius.circular(DesignSystem.radiusMd),
      child: Container(
        width: 42,
        height: 42,
        color: scheme.surfaceContainerHighest,
        child: logo != null && logo.startsWith('http')
            ? Image.network(
                logo,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Icon(
                  source.type.icon,
                  color: scheme.primary,
                  size: 20,
                ),
              )
            : Icon(
                source.type.icon,
                color: scheme.primary,
                size: 20,
              ),
      ),
    );
  }
}
