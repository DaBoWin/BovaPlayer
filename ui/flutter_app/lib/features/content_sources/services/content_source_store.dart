import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../quark/services/wogg_builtin_plugin.dart';
import '../models/content_source.dart';

class ManifestImportResult {
  final String manifestName;
  final int addedCount;
  final int skippedCount;

  const ManifestImportResult({
    required this.manifestName,
    required this.addedCount,
    required this.skippedCount,
  });
}

class ContentSourceStore extends ChangeNotifier {
  ContentSourceStore._();

  static final ContentSourceStore instance = ContentSourceStore._();

  static const _sourcesPrefsKey = 'content_sources_v1';
  static const _activeHomeSourcePrefsKey = 'active_home_source_id_v1';
  static const _builtinPackSeededKey = 'bova_builtin_pan_pack_v2';

  final List<ContentSource> _sources = [];
  String? _activeHomeSourceId;
  bool _loaded = false;

  List<ContentSource> get sources => List.unmodifiable(_sources);

  String? get activeHomeSourceId => _activeHomeSourceId;

  ContentSource? get activeHomeSource {
    if (_activeHomeSourceId == null) return null;
    for (final source in _sources) {
      if (source.id == _activeHomeSourceId && source.enabled) {
        return source;
      }
    }
    return null;
  }

  List<ContentSource> sourcesOfType(ContentSourceType type) =>
      _sources.where((s) => s.type == type).toList(growable: false);

  List<ContentSource> get enabledHomeSources =>
      _sources.where((s) => s.enabled).toList(growable: false);

  Future<void> preload() async {
    if (_loaded) return;
    await _loadFromPrefs();
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawList = prefs.getString(_sourcesPrefsKey);
      _sources.clear();
      final builtinMap = {
        for (final p in builtinPanPlugins) p.id: p,
      };
      var upgradedBuiltin = false;
      if (rawList != null && rawList.isNotEmpty) {
        final decoded = jsonDecode(rawList);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              var src = ContentSource.fromJson(Map<String, dynamic>.from(item));
              final builtinSpec = builtinMap[src.id];
              if (builtinSpec != null && src.url != builtinSpec.script) {
                src = src.copyWith(
                  name: src.name.trim().isEmpty ? builtinSpec.name : src.name,
                  url: builtinSpec.script,
                );
                upgradedBuiltin = true;
              }
              _sources.add(src);
            }
          }
        }
      }
      if (upgradedBuiltin) {
        await _saveSources();
      }
      _activeHomeSourceId = prefs.getString(_activeHomeSourcePrefsKey);
      if (_activeHomeSourceId != null &&
          !_sources.any((s) => s.id == _activeHomeSourceId && s.enabled)) {
        _activeHomeSourceId = null;
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  Future<void> _saveSources() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _sourcesPrefsKey,
      jsonEncode(_sources.map((s) => s.toJson()).toList()),
    );
  }

  Future<void> setActiveHomeSourceId(String? id) async {
    if (_activeHomeSourceId == id) return;
    _activeHomeSourceId = id;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (id == null || id.isEmpty) {
      await prefs.remove(_activeHomeSourcePrefsKey);
    } else {
      await prefs.setString(_activeHomeSourcePrefsKey, id);
    }
  }

  /// 首次升级自动预装精选 5 套 4K 网盘源（闪电4K / 蜡笔4K / 多多4K / 米盘123+UC聚搜 / 玩偶4K）。
  Future<int> ensureDefaultPanSourcesInstalled({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!force && prefs.getBool(_builtinPackSeededKey) == true) {
      return 0;
    }
    var added = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < builtinPanPlugins.length; i++) {
      final spec = builtinPanPlugins[i];
      final existingIdx = _sources.indexWhere((s) => s.id == spec.id);
      if (existingIdx < 0) {
        _sources.add(ContentSource(
          id: spec.id,
          name: spec.name,
          type: ContentSourceType.js,
          url: spec.script,
          enabled: true,
          createdAtMs: now + i,
        ));
        added++;
      } else if (force) {
        _sources[existingIdx] = _sources[existingIdx].copyWith(
          name: spec.name,
          url: spec.script,
          enabled: true,
        );
      }
    }
    await prefs.setBool(_builtinPackSeededKey, true);
    if (added > 0 || force) {
      notifyListeners();
      await _saveSources();
    }
    return added;
  }

  Future<void> addOrUpdateSource(ContentSource source) async {
    final existingIdx = _sources.indexWhere((s) => s.id == source.id);
    if (existingIdx >= 0) {
      _sources[existingIdx] = source;
    } else {
      _sources.add(source);
    }
    notifyListeners();
    await _saveSources();
  }

  Future<void> toggleSourceEnabled(String id, bool enabled) async {
    final idx = _sources.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _sources[idx] = _sources[idx].copyWith(enabled: enabled);
    if (!enabled && _activeHomeSourceId == id) {
      _activeHomeSourceId = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeHomeSourcePrefsKey);
    }
    notifyListeners();
    await _saveSources();
  }

  Future<void> removeSource(String id) async {
    _sources.removeWhere((s) => s.id == id);
    if (_activeHomeSourceId == id) {
      _activeHomeSourceId = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeHomeSourcePrefsKey);
    }
    notifyListeners();
    await _saveSources();
  }

  Future<void> clearType(ContentSourceType type) async {
    final removedIds = _sources
        .where((s) => s.type == type)
        .map((s) => s.id)
        .toSet();
    _sources.removeWhere((s) => s.type == type);
    if (_activeHomeSourceId != null &&
        removedIds.contains(_activeHomeSourceId)) {
      _activeHomeSourceId = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeHomeSourcePrefsKey);
    }
    notifyListeners();
    await _saveSources();
  }

  static bool isLocalFilePath(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('{') ||
        trimmed.startsWith('[') ||
        trimmed.startsWith('#EXTM3U')) {
      return false;
    }
    return trimmed.startsWith('file://') ||
        trimmed.startsWith('/') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed);
  }

  static String resolveLocalPath(String value) {
    final trimmed = value.trim();
    if (trimmed.startsWith('file://')) {
      return Uri.parse(trimmed).toFilePath();
    }
    return trimmed;
  }

  /// Imports a WeBox/iPlayR manifest JSON URL (e.g. https://ddgksf2013.top/webox/index.json),
  /// local .json/.m3u/.js file path, raw manifest JSON text, or an M3U playlist.
  Future<ManifestImportResult> importFromInput(
    String rawInput, {
    http.Client? client,
  }) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('请输入订阅地址、本地文件路径或 JSON 内容');
    }

    String payloadText = trimmed;
    String? sourceUrl;
    String? localFileName;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      sourceUrl = trimmed;
      final httpClient = client ?? http.Client();
      try {
        final response = await httpClient
            .get(Uri.parse(trimmed))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception('请求订阅失败: HTTP ${response.statusCode}');
        }
        payloadText = utf8.decode(response.bodyBytes);
      } finally {
        if (client == null) {
          httpClient.close();
        }
      }
    } else if (!kIsWeb && isLocalFilePath(trimmed)) {
      final path = resolveLocalPath(trimmed);
      final file = File(path);
      if (!await file.exists()) {
        throw FormatException('本地文件不存在：$path');
      }
      sourceUrl = path;
      localFileName = path.split(Platform.pathSeparator).last;
      payloadText = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    }

    final trimmedBody = payloadText.trimLeft();
    if (trimmedBody.startsWith('#EXTM3U')) {
      final url = sourceUrl ?? trimmed;
      final added = await _appendUnique([
        ContentSource(
          id: _buildId(ContentSourceType.m3u, url),
          name: localFileName ??
              (sourceUrl != null
                  ? (Uri.tryParse(sourceUrl)?.host ?? 'M3U 直播源')
                  : 'M3U 直播源'),
          type: ContentSourceType.m3u,
          url: url,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      ]);
      return ManifestImportResult(
        manifestName: localFileName ?? 'M3U 直播源',
        addedCount: added,
        skippedCount: 1 - added,
      );
    }

    final isJsUrl = sourceUrl != null &&
        (Uri.tryParse(sourceUrl)?.path ?? sourceUrl)
            .toLowerCase()
            .endsWith('.js');
    final isRawJsPlugin =
        sourceUrl == null && trimmedBody.contains('WeBox.define');
    if (isJsUrl || isRawJsPlugin) {
      final jsTarget = sourceUrl ?? trimmedBody;
      final jsName = extractJsName(trimmedBody) ??
          (localFileName ?? 'JS 内容源')
              .replaceAll(RegExp(r'\.js$', caseSensitive: false), '');
      final added = await _appendUnique([
        ContentSource(
          id: _buildId(ContentSourceType.js, jsTarget),
          name: jsName,
          type: ContentSourceType.js,
          url: jsTarget,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      ]);
      return ManifestImportResult(
        manifestName: jsName,
        addedCount: added,
        skippedCount: 1 - added,
      );
    }

    final dynamic decoded = jsonDecode(trimmedBody);
    final candidates = <ContentSource>[];
    var manifestName = localFileName ?? '内容源合集';

    if (decoded is Map) {
      manifestName = decoded['name']?.toString().trim().isNotEmpty == true
          ? decoded['name'].toString().trim()
          : (decoded['title']?.toString().trim().isNotEmpty == true
              ? decoded['title'].toString().trim()
              : manifestName);

      if (decoded['sources'] is List) {
        for (final entry in decoded['sources'] as List) {
          if (entry is Map) {
            final parsed = _sourceFromManifestEntry(
              Map<String, dynamic>.from(entry),
            );
            if (parsed != null) candidates.add(parsed);
          }
        }
      } else if (decoded['vod_node'] != null && decoded['category'] != null) {
        final ruleTarget = sourceUrl ?? trimmedBody;
        candidates.add(ContentSource(
          id: _buildId(ContentSourceType.json, ruleTarget),
          name: decoded['title']?.toString().trim().isNotEmpty == true
              ? decoded['title'].toString().trim()
              : (localFileName ?? 'JSON 网页源'),
          type: ContentSourceType.json,
          url: ruleTarget,
          userAgent: decoded['user_agent']?.toString(),
          referer: decoded['referer']?.toString(),
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ));
      } else if (decoded['url'] != null && decoded['name'] != null) {
        final parsed =
            _sourceFromManifestEntry(Map<String, dynamic>.from(decoded));
        if (parsed != null) candidates.add(parsed);
      }
    } else if (decoded is List) {
      for (final entry in decoded) {
        if (entry is Map) {
          final parsed =
              _sourceFromManifestEntry(Map<String, dynamic>.from(entry));
          if (parsed != null) candidates.add(parsed);
        }
      }
    }

    if (candidates.isEmpty) {
      throw const FormatException('未在订阅内容中识别到有效的源条目');
    }

    final addedCount = await _appendUnique(candidates);
    return ManifestImportResult(
      manifestName: manifestName,
      addedCount: addedCount,
      skippedCount: candidates.length - addedCount,
    );
  }

  static String? extractJsName(String content) {
    final m = RegExp(r'@name\s+([^\r\n]+)').firstMatch(content) ??
        RegExp(r'''WeBox\.define\s*\(\s*\{[\s\S]{0,400}?\bname\s*:\s*['"]([^'"]+)['"]''')
            .firstMatch(content) ??
        RegExp(r'''\btitle\s*:\s*['"]([^'"]+)['"]''').firstMatch(content);
    final v = m?.group(1)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  ContentSource? _sourceFromManifestEntry(Map<String, dynamic> entry) {
    final name = entry['name']?.toString().trim() ??
        entry['title']?.toString().trim() ??
        '';
    final url = entry['url']?.toString().trim() ?? '';
    if (name.isEmpty || url.isEmpty) return null;

    final rawType = entry['type']?.toString().trim().toLowerCase();
    final type = ContentSourceTypeX.fromString(rawType);
    final subType = rawType == 'xml' ? 'xml' : null;
    return ContentSource(
      id: _buildId(type, url),
      name: name,
      type: type,
      url: url,
      logo: entry['logo']?.toString().trim(),
      subType: subType,
      userAgent: entry['user_agent']?.toString() ?? entry['userAgent']?.toString(),
      referer: entry['referer']?.toString(),
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<int> _appendUnique(List<ContentSource> candidates) async {
    var added = 0;
    for (final item in candidates) {
      final normalizedUrl = item.url.trim();
      final exists = _sources.any(
        (existing) =>
            existing.type == item.type && existing.url.trim() == normalizedUrl,
      );
      if (!exists) {
        _sources.add(item);
        added++;
      }
    }
    if (added > 0) {
      notifyListeners();
      await _saveSources();
    }
    return added;
  }

  static String _buildId(ContentSourceType type, String url) {
    final hash = url.trim().hashCode.toUnsigned(32).toRadixString(16);
    return '${type.storageKey}_$hash';
  }
}
