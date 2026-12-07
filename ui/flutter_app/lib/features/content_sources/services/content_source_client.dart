import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart' as xml;

import '../../quark/services/cloud_drive_services.dart';
import '../../quark/services/quark_drive_service.dart';
import '../../quark/services/wogg_builtin_plugin.dart';
import '../models/content_item.dart';
import '../models/content_source.dart';
import 'content_source_store.dart';
import 'webox_js_bridge.dart';
import 'xpath_lite.dart';

class ContentSourceException implements Exception {
  final String message;

  const ContentSourceException(this.message);

  @override
  String toString() => message;
}

class ContentSourceClient {
  ContentSourceClient({
    http.Client? client,
    bool? enableMipanSupplement,
  })  : _client = client ?? http.Client(),
        _hasInjectedClient = client != null,
        _enableMipanSupplement = enableMipanSupplement ?? (client == null);

  final http.Client _client;
  final bool _hasInjectedClient;
  final bool _enableMipanSupplement;
  final Map<String, Map<String, dynamic>> _jsonRuleCache = {};
  final Map<String, String> _jsScriptCache = {};
  final Map<String, String?> _jsNextCursorCache = {};
  final Map<String, String> _jsDefaultCategoryCache = {};

  void invalidateSourceCache(String sourceId) {
    final prefix = '$sourceId|';
    _jsonRuleCache.removeWhere((k, _) => k == sourceId || k.startsWith(prefix));
    _jsScriptCache.removeWhere((k, _) => k == sourceId || k.startsWith(prefix));
    _jsDefaultCategoryCache
        .removeWhere((k, _) => k == sourceId || k.startsWith(prefix));
    _jsNextCursorCache.removeWhere((k, _) => k.startsWith(prefix));
  }

  static String? _mipanTokenCache;
  static DateTime? _mipanTokenExpiry;
  static const _mipanBase = 'https://www.mipan.so';

  static const _defaultUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  Future<ContentBrowseResult> browse(
    ContentSource source, {
    ContentCategory? category,
    int page = 1,
    String? keyword,
  }) async {
    switch (source.type) {
      case ContentSourceType.vod:
        return _browseVod(
          source,
          category: category,
          page: page,
          keyword: keyword,
        );
      case ContentSourceType.m3u:
        return _browseM3u(
          source,
          category: category,
          keyword: keyword,
        );
      case ContentSourceType.json:
        return _browseJsonRule(
          source,
          category: category,
          page: page,
          keyword: keyword,
        );
      case ContentSourceType.js:
        return _browseJs(
          source,
          category: category,
          page: page,
          keyword: keyword,
        );
    }
  }

  Future<ContentItem> fetchDetail(
    ContentSource source,
    ContentItem item,
  ) async {
    ContentItem detailed = item;
    if (source.type != ContentSourceType.m3u && item.playLines.isEmpty) {
      if (source.type == ContentSourceType.vod) {
        detailed = await _fetchVodDetail(source, item);
      } else if (source.type == ContentSourceType.json) {
        detailed = await _fetchJsonRuleDetail(source, item);
      } else if (source.type == ContentSourceType.js) {
        detailed = await _fetchJsDetail(source, item);
      }
    }
    if (_enableMipanSupplement) {
      detailed = await _supplementMissingCloudLines(source, detailed);
    }
    return _expandCloudShareLines(detailed);
  }

  static bool isCloudShareEpisode(String url) =>
      QuarkDriveService.isQuarkShareUrl(url) ||
      UcDriveService.isUcShareUrl(url) ||
      Pan123Service.isPan123ShareUrl(url);

  static bool _isExpiredCloudShareError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('41011') ||
        msg.contains('已失效') ||
        msg.contains('已过期') ||
        msg.contains('已取消') ||
        msg.contains('不存在') ||
        msg.contains('已删除') ||
        msg.contains('违规') ||
        msg.contains('expired') ||
        msg.contains('not found');
  }

  static String _cleanTitleForCloudSearch(String rawTitle) {
    var s = rawTitle.trim();
    s = s.replaceAll(RegExp(r'【[^】]*】'), ' ');
    s = s.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    s = s.replaceAll(RegExp(r'（[^）]*）'), ' ');
    s = s.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    s = s.replaceAll(
      RegExp(
        r'\b(?:4K|2160P|1080P|HDR|DV|REMUX|WEB-DL|BluRay)\b|臻彩|杜比视界|原盘|高码|国粤双语|中英字幕',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? rawTitle.trim() : s;
  }

  static String _normalizeMipanShareUrl(String rawUrl, String? rawPwd) {
    var u = rawUrl.trim().split('#').first;
    if (u.isEmpty) return '';
    u = u.replaceAllMapped(
      RegExp(r'([?&])提取码[:：=]?([A-Za-z0-9]{4})', caseSensitive: false),
      (m) => '${m.group(1)}pwd=${m.group(2)}',
    );
    final pwd = (rawPwd ?? '').trim();
    if (pwd.isNotEmpty && !RegExp(r'[?&]pwd=', caseSensitive: false).hasMatch(u)) {
      u += '${u.contains('?') ? '&' : '?'}pwd=${Uri.encodeQueryComponent(pwd)}';
    }
    return u;
  }

  Future<String?> _ensureMipanToken() async {
    final now = DateTime.now();
    if (_mipanTokenCache != null &&
        _mipanTokenExpiry != null &&
        now.isBefore(_mipanTokenExpiry!)) {
      return _mipanTokenCache;
    }
    try {
      final resp = await _client.get(
        Uri.parse('$_mipanBase/api/token'),
        headers: const {
          'User-Agent': _defaultUserAgent,
          'Referer': '$_mipanBase/',
        },
      ).timeout(const Duration(seconds: 6));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is Map && decoded['token'] != null) {
        final token = decoded['token'].toString().trim();
        if (token.isNotEmpty) {
          final ttl = (decoded['ttl'] as num?)?.toInt() ?? 3600;
          _mipanTokenCache = token;
          _mipanTokenExpiry = now.add(Duration(seconds: (ttl - 120).clamp(60, 86400)));
          return token;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<ContentItem> _supplementMissingCloudLines(
    ContentSource source,
    ContentItem item,
  ) async {
    if ((source.id == mipanBuiltinPluginId ||
            source.id == ucDedicatedBuiltinPluginId ||
            source.id == pan123DedicatedBuiltinPluginId) &&
        (item.id.startsWith('mipan_pack:') ||
            item.id.startsWith('ded_pack:') ||
            item.id.startsWith('%7B'))) {
      return item;
    }
    if (item.playLines.isEmpty) return item;
    final hasAnyCloudLine = item.playLines.any(
      (l) => l.episodes.any((e) => isCloudShareEpisode(e.url)),
    );
    if (!hasAnyCloudLine) return item;

    final hasUc = item.playLines.any(
      (l) => l.id == 'uc' || l.episodes.any((e) => UcDriveService.isUcShareUrl(e.url)),
    );
    final hasPan123 = item.playLines.any(
      (l) =>
          l.id == 'pan123' ||
          l.episodes.any((e) => Pan123Service.isPan123ShareUrl(e.url)),
    );
    if (hasUc && hasPan123) return item;

    final keyword = _cleanTitleForCloudSearch(item.title);
    if (keyword.length < 2) return item;

    try {
      final token = await _ensureMipanToken();
      if (token == null) return item;
      final resp = await _client
          .post(
            Uri.parse('$_mipanBase/api/search'),
            headers: {
              'User-Agent': _defaultUserAgent,
              'Referer': '$_mipanBase/',
              'Content-Type': 'application/json',
              'X-Mipan-Token': token,
            },
            body: jsonEncode({'kw': keyword}),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return item;
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map || decoded['code'] != 0) return item;
      final data = decoded['data'];
      final mb = data is Map ? data['merged_by_type'] : null;
      if (mb is! Map) return item;

      List<ContentEpisode> pickShares(
        dynamic rawList, {
        required String groupId,
        required bool Function(String) validator,
        int limit = 4,
      }) {
        if (rawList is! List) return const [];
        final eps = <ContentEpisode>[];
        final seen = <String>{};
        for (final entry in rawList.whereType<Map>()) {
          final normalized = _normalizeMipanShareUrl(
            entry['url']?.toString() ?? '',
            entry['password']?.toString(),
          );
          if (normalized.isEmpty ||
              !validator(normalized) ||
              !seen.add(normalized)) {
            continue;
          }
          final note = (entry['note']?.toString() ?? '')
              .replaceAll(RegExp(r'<[^>]+>'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          eps.add(ContentEpisode(
            title: note.isNotEmpty ? note : keyword,
            url: normalized,
            groupId: groupId,
          ));
          if (eps.length >= limit) break;
        }
        return eps;
      }

      final nextLines = List<ContentPlayLine>.from(item.playLines);
      if (!hasUc) {
        final ucEps = pickShares(
          mb['uc'],
          groupId: 'uc',
          validator: (u) => UcDriveService.extractShareRef(u) != null,
        );
        if (ucEps.isNotEmpty) {
          nextLines.add(ContentPlayLine(
            id: 'uc',
            name: 'UC网盘 4K · 聚搜补全',
            episodes: ucEps,
          ));
        }
      }
      if (!hasPan123) {
        final pan123Eps = pickShares(
          mb['123'],
          groupId: 'pan123',
          validator: (u) => Pan123Service.extractShareRef(u) != null,
        );
        if (pan123Eps.isNotEmpty) {
          nextLines.add(ContentPlayLine(
            id: 'pan123',
            name: '123云盘 4K · 聚搜补全',
            episodes: pan123Eps,
          ));
        }
      }
      if (nextLines.length == item.playLines.length) return item;
      return item.copyWith(playLines: nextLines);
    } catch (_) {
      return item;
    }
  }

  Future<ContentItem> _expandCloudShareLines(ContentItem item) async {
    if (item.playLines.isEmpty) return item;
    final hasCloudShare = item.playLines.any(
      (l) => l.episodes.any(
        (e) =>
            QuarkDriveService.extractShareRef(e.url) != null ||
            UcDriveService.extractShareRef(e.url) != null ||
            Pan123Service.extractShareRef(e.url) != null,
      ),
    );
    if (!hasCloudShare) return item;

    final quarkDrive = QuarkDriveService(client: _client);
    final ucDrive = UcDriveService(client: _client);
    final pan123 = Pan123Service(client: _client);

    // Flatten share expansion tasks and run with bounded concurrency (6 workers)
    final lineResults = List<List<({List<ContentEpisode> episodes, bool dead})>>.generate(
      item.playLines.length,
      (i) => List.filled(
        item.playLines[i].episodes.length,
        (episodes: const <ContentEpisode>[], dead: false),
      ),
    );
    final tasks = <Future<void> Function()>[];

    for (var li = 0; li < item.playLines.length; li++) {
      final line = item.playLines[li];
      for (var ei = 0; ei < line.episodes.length; ei++) {
        final ep = line.episodes[ei];
        final lineIndex = li;
        final epIndex = ei;
        tasks.add(() async {
          if (QuarkDriveService.extractShareRef(ep.url) != null) {
            try {
              final videos = await quarkDrive
                  .listShareVideosRecursive(ep.url)
                  .timeout(const Duration(seconds: 12));
              if (videos.isNotEmpty) {
                lineResults[lineIndex][epIndex] = (
                  episodes: videos
                      .map((v) => ContentEpisode(
                            title: v.fileName,
                            url: v.toShareEpisodeToken(),
                            groupId: line.id ?? ep.groupId,
                          ))
                      .toList(growable: false),
                  dead: false,
                );
                return;
              }
              lineResults[lineIndex][epIndex] = (episodes: const [], dead: true);
              return;
            } catch (e) {
              lineResults[lineIndex][epIndex] = (
                episodes: _isExpiredCloudShareError(e) ? const [] : [ep],
                dead: _isExpiredCloudShareError(e),
              );
              return;
            }
          }
          if (UcDriveService.extractShareRef(ep.url) != null) {
            try {
              final videos = await ucDrive
                  .listShareVideosRecursive(ep.url)
                  .timeout(const Duration(seconds: 12));
              if (videos.isNotEmpty) {
                lineResults[lineIndex][epIndex] = (
                  episodes: videos
                      .map((v) => ContentEpisode(
                            title: v.fileName,
                            url: UcDriveService.toUcShareEpisodeToken(v),
                            groupId: line.id ?? ep.groupId,
                          ))
                      .toList(growable: false),
                  dead: false,
                );
                return;
              }
              lineResults[lineIndex][epIndex] = (episodes: const [], dead: true);
              return;
            } catch (e) {
              lineResults[lineIndex][epIndex] = (
                episodes: _isExpiredCloudShareError(e) ? const [] : [ep],
                dead: _isExpiredCloudShareError(e),
              );
              return;
            }
          }
          if (Pan123Service.extractShareRef(ep.url) != null) {
            try {
              final videos = await pan123
                  .listShareVideosRecursive(ep.url)
                  .timeout(const Duration(seconds: 12));
              if (videos.isNotEmpty) {
                lineResults[lineIndex][epIndex] = (
                  episodes: videos
                      .map((v) => ContentEpisode(
                            title: v.fileName,
                            url: v.toShareEpisodeToken(),
                            groupId: line.id ?? ep.groupId,
                          ))
                      .toList(growable: false),
                  dead: false,
                );
                return;
              }
              lineResults[lineIndex][epIndex] = (episodes: const [], dead: true);
              return;
            } catch (e) {
              lineResults[lineIndex][epIndex] = (
                episodes: _isExpiredCloudShareError(e) ? const [] : [ep],
                dead: _isExpiredCloudShareError(e),
              );
              return;
            }
          }
          lineResults[lineIndex][epIndex] = (episodes: [ep], dead: false);
        });
      }
    }

    var cursor = 0;
    final workerCount = tasks.length < 6 ? tasks.length : 6;
    await Future.wait(
      List.generate(workerCount, (_) async {
        while (true) {
          final idx = cursor++;
          if (idx >= tasks.length) break;
          await tasks[idx]();
        }
      }),
    );

    final updatedLines = <ContentPlayLine>[];
    for (var li = 0; li < item.playLines.length; li++) {
      final line = item.playLines[li];
      final expandedEpisodes = <ContentEpisode>[];
      final seenKeys = <String>{};
      for (final res in lineResults[li]) {
        for (final ep in res.episodes) {
          final key = '${ep.title}|${ep.url}';
          if (seenKeys.add(key)) {
            expandedEpisodes.add(ep);
          }
        }
      }
      if (expandedEpisodes.isEmpty) {
        final isSupplemented = line.name.contains('聚搜补全');
        final allDead = lineResults[li].every((r) => r.dead);
        if (isSupplemented || allDead) {
          continue;
        }
        updatedLines.add(line);
      } else {
        updatedLines.add(ContentPlayLine(
          id: line.id,
          name: line.name,
          episodes: expandedEpisodes,
        ));
      }
    }

    if (updatedLines.isEmpty) {
      return item;
    }
    return item.copyWith(playLines: updatedLines);
  }

  Future<ResolvedPlayStream?> _tryResolveCloudShareUrl(
    String rawUrl, {
    String? fileName,
  }) async {
    if (rawUrl.startsWith('quarkShare:')) {
      final stream = await QuarkDriveService(
        client: _client,
        useAcceleratorProxy: !_hasInjectedClient,
      ).resolvePlayUrlForShareToken(rawUrl, fileName: fileName);
      return ResolvedPlayStream(url: stream.url, headers: stream.headers);
    }
    if (QuarkDriveService.extractShareRef(rawUrl) != null) {
      final stream = await QuarkDriveService(
        client: _client,
        useAcceleratorProxy: !_hasInjectedClient,
      ).resolvePlayUrlForShareUrl(rawUrl);
      return ResolvedPlayStream(url: stream.url, headers: stream.headers);
    }
    if (rawUrl.startsWith('ucShare:')) {
      final stream = await UcDriveService(
        client: _client,
        useAcceleratorProxy: !_hasInjectedClient,
      ).resolvePlayUrlForShareToken(rawUrl, fileName: fileName);
      return ResolvedPlayStream(url: stream.url, headers: stream.headers);
    }
    if (UcDriveService.extractShareRef(rawUrl) != null) {
      final stream = await UcDriveService(
        client: _client,
        useAcceleratorProxy: !_hasInjectedClient,
      ).resolvePlayUrlForShareUrl(rawUrl);
      return ResolvedPlayStream(url: stream.url, headers: stream.headers);
    }
    if (rawUrl.startsWith('pan123Share:')) {
      final stream = await Pan123Service(
        client: _client,
        useAcceleratorProxy: !_hasInjectedClient,
      ).resolvePlayUrlForShareToken(rawUrl, fileName: fileName);
      return ResolvedPlayStream(url: stream.url, headers: stream.headers);
    }
    if (Pan123Service.extractShareRef(rawUrl) != null) {
      final stream = await Pan123Service(
        client: _client,
        useAcceleratorProxy: !_hasInjectedClient,
      ).resolvePlayUrlForShareUrl(rawUrl);
      return ResolvedPlayStream(url: stream.url, headers: stream.headers);
    }
    return null;
  }

  Future<ResolvedPlayStream> resolvePlayableUrl(
    ContentSource source,
    ContentItem item,
    ContentEpisode episode,
  ) async {
    final directUrl = episode.url.trim();
    final cloudResolved = await _tryResolveCloudShareUrl(
      directUrl,
      fileName: episode.title,
    );
    if (cloudResolved != null) {
      return cloudResolved;
    }

    if (source.type == ContentSourceType.js) {
      final jsResolved = await _resolveJsPlayableUrl(source, item, episode);
      final jsCloud = await _tryResolveCloudShareUrl(
        jsResolved.url,
        fileName: episode.title,
      );
      if (jsCloud != null) {
        return jsCloud;
      }
      return jsResolved;
    }

    final rawUrl = directUrl;
    if (_looksLikeDirectMediaUrl(rawUrl)) {
      return ResolvedPlayStream(url: rawUrl, headers: item.headers);
    }

    if (source.type == ContentSourceType.json) {
      final rule = await _loadJsonRule(source);
      final headers = _headersForRule(rule, source);
      final response = await _getWithHeaders(rawUrl, headers: headers);
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final regex = rule['play_regex']?.toString();
      var extracted = XPathLite.applyRegex(body, regex);
      extracted ??= _extractPlayUrlFromHtml(body);
      if (extracted != null && extracted.isNotEmpty) {
        final cleaned = _unescapeUrl(extracted);
        final resolved = _resolveRelativeUrl(rawUrl, cleaned);
        final playUrlTemplate = rule['play_url']?.toString() ?? '';
        final finalUrl = playUrlTemplate.contains('{id}')
            ? playUrlTemplate.replaceAll('{id}', resolved)
            : resolved;
        return ResolvedPlayStream(url: finalUrl, headers: headers);
      }
      throw const ContentSourceException('未能从网页播放页中解析出可播放的视频流地址');
    }

    // Fallback for VOD share/player links: inspect HTML for m3u8/mp4 if not direct
    try {
      final response = await _getWithHeaders(rawUrl, headers: item.headers);
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final extracted = _extractPlayUrlFromHtml(body);
      if (extracted != null && extracted.isNotEmpty) {
        return ResolvedPlayStream(
          url: _resolveRelativeUrl(rawUrl, _unescapeUrl(extracted)),
          headers: item.headers,
        );
      }
    } catch (_) {}

    return ResolvedPlayStream(url: rawUrl, headers: item.headers);
  }

  // ---------------------------------------------------------------------------
  // VOD (MacCMS JSON & XML)
  // ---------------------------------------------------------------------------

  Future<ContentBrowseResult> _browseVod(
    ContentSource source, {
    ContentCategory? category,
    int page = 1,
    String? keyword,
  }) async {
    final baseUri = Uri.parse(source.url.trim());
    final query = keyword?.trim() ?? '';
    final isXml = source.isXmlVod;

    final listUri = _appendQuery(baseUri, const {'ac': 'list'});
    final detailUri = _appendQuery(baseUri, {
      'ac': isXml ? 'videolist' : 'detail',
      'pg': '$page',
      if (category != null && category.id.isNotEmpty && query.isEmpty)
        't': category.id,
      if (query.isNotEmpty) 'wd': query,
    });

    final responses = await Future.wait([
      page == 1 && query.isEmpty
          ? _getWithHeaders(listUri.toString())
              .then<http.Response?>((v) => v)
              .catchError((_) => null)
          : Future<http.Response?>.value(null),
      _getWithHeaders(detailUri.toString()),
    ]);

    final listResp = responses[0];
    final detailResp = responses[1]!;

    final detailBody = utf8.decode(detailResp.bodyBytes, allowMalformed: true);
    final trimmedDetail = detailBody.trimLeft();

    if (isXml || trimmedDetail.startsWith('<?xml') || trimmedDetail.startsWith('<rss')) {
      final categories = listResp != null
          ? _parseVodXmlCategories(
              utf8.decode(listResp.bodyBytes, allowMalformed: true),
            )
          : const <ContentCategory>[];
      return _parseVodXmlBrowse(
        source,
        detailBody,
        categories: categories,
        page: page,
      );
    }

    final categories = listResp != null
        ? _parseVodJsonCategories(
            utf8.decode(listResp.bodyBytes, allowMalformed: true),
          )
        : const <ContentCategory>[];
    return _parseVodJsonBrowse(
      source,
      detailBody,
      categories: categories,
      page: page,
    );
  }

  Future<ContentItem> _fetchVodDetail(
    ContentSource source,
    ContentItem item,
  ) async {
    final baseUri = Uri.parse(source.url.trim());
    final isXml = source.isXmlVod;
    final uri = _appendQuery(baseUri, {
      'ac': isXml ? 'videolist' : 'detail',
      'ids': item.id,
    });
    final resp = await _getWithHeaders(uri.toString());
    final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final result = body.trimLeft().startsWith('<')
        ? _parseVodXmlBrowse(source, body, categories: const [], page: 1)
        : _parseVodJsonBrowse(source, body, categories: const [], page: 1);
    return result.items.isNotEmpty ? result.items.first : item;
  }

  List<ContentCategory> _parseVodJsonCategories(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final list = decoded['class'];
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((e) => ContentCategory(
                id: e['type_id']?.toString() ?? '',
                name: e['type_name']?.toString().trim() ?? '',
              ))
          .where((c) => c.id.isNotEmpty && c.name.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  ContentBrowseResult _parseVodJsonBrowse(
    ContentSource source,
    String raw, {
    required List<ContentCategory> categories,
    required int page,
  }) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const ContentSourceException('VOD JSON 返回格式无效');
    }

    final fallbackCategories = categories.isNotEmpty
        ? categories
        : _parseVodJsonCategories(raw);
    final pageCount = int.tryParse(decoded['pagecount']?.toString() ?? '') ?? 1;
    final list = decoded['list'];
    final items = <ContentItem>[];

    if (list is List) {
      for (final rawItem in list) {
        if (rawItem is! Map) continue;
        final id = rawItem['vod_id']?.toString() ?? '';
        final title = rawItem['vod_name']?.toString().trim() ?? '';
        if (title.isEmpty) continue;

        final playFrom = rawItem['vod_play_from']?.toString() ?? '';
        final playUrl = rawItem['vod_play_url']?.toString() ?? '';
        final playLines = _parseVodPlayLines(playFrom, playUrl);

        final rawScore = rawItem['vod_douban_score']?.toString() ??
            rawItem['vod_score']?.toString() ??
            '';
        final score =
            (rawScore.isEmpty || rawScore == '0' || rawScore == '0.0')
                ? null
                : rawScore;

        items.add(ContentItem(
          id: id.isEmpty ? title : id,
          title: title,
          posterUrl: _cleanImageUrl(rawItem['vod_pic']?.toString()),
          score: score,
          remarks: _nonEmpty(rawItem['vod_remarks']?.toString()),
          year: _nonEmpty(rawItem['vod_year']?.toString()),
          area: _nonEmpty(rawItem['vod_area']?.toString()),
          categoryName: _nonEmpty(rawItem['type_name']?.toString()),
          overview: _stripHtml(
            rawItem['vod_content']?.toString() ??
                rawItem['vod_blurb']?.toString() ??
                '',
          ),
          actor: _nonEmpty(rawItem['vod_actor']?.toString()),
          director: _nonEmpty(rawItem['vod_director']?.toString()),
          sourceId: source.id,
          sourceName: source.name,
          sourceType: source.type,
          playLines: playLines,
        ));
      }
    }

    return ContentBrowseResult(
      categories: fallbackCategories,
      items: items,
      page: page,
      hasMore: page < pageCount,
    );
  }

  List<ContentCategory> _parseVodXmlCategories(String raw) {
    try {
      final doc = xml.XmlDocument.parse(raw);
      return doc
          .findAllElements('ty')
          .map((el) => ContentCategory(
                id: el.getAttribute('id')?.trim() ?? '',
                name: el.innerText.trim(),
              ))
          .where((c) => c.id.isNotEmpty && c.name.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  ContentBrowseResult _parseVodXmlBrowse(
    ContentSource source,
    String raw, {
    required List<ContentCategory> categories,
    required int page,
  }) {
    final doc = xml.XmlDocument.parse(raw);
    final listEl = doc.findAllElements('list').firstOrNull;
    final pageCount =
        int.tryParse(listEl?.getAttribute('pagecount') ?? '') ?? 1;
    final fallbackCategories = categories.isNotEmpty
        ? categories
        : _parseVodXmlCategories(raw);

    final items = <ContentItem>[];
    for (final video in doc.findAllElements('video')) {
      String textOf(String tag) =>
          video.findElements(tag).firstOrNull?.innerText.trim() ?? '';

      final id = textOf('id');
      final title = textOf('name');
      if (title.isEmpty) continue;

      final playLines = <ContentPlayLine>[];
      for (final dd in video.findAllElements('dd')) {
        final flag = dd.getAttribute('flag')?.trim() ?? '默认线路';
        final episodes = _parseEpisodeSegment(dd.innerText.trim());
        if (episodes.isNotEmpty) {
          playLines.add(ContentPlayLine(name: flag, episodes: episodes));
        }
      }

      items.add(ContentItem(
        id: id.isEmpty ? title : id,
        title: title,
        posterUrl: _cleanImageUrl(textOf('pic')),
        remarks: _nonEmpty(textOf('note')),
        year: _nonEmpty(textOf('year')),
        area: _nonEmpty(textOf('area')),
        categoryName: _nonEmpty(textOf('type')),
        overview: _stripHtml(textOf('des')),
        actor: _nonEmpty(textOf('actor')),
        director: _nonEmpty(textOf('director')),
        sourceId: source.id,
        sourceName: source.name,
        sourceType: source.type,
        playLines: playLines,
      ));
    }

    return ContentBrowseResult(
      categories: fallbackCategories,
      items: items,
      page: page,
      hasMore: page < pageCount,
    );
  }

  List<ContentPlayLine> _parseVodPlayLines(String playFrom, String playUrl) {
    if (playUrl.trim().isEmpty) return const [];
    final lineNames = playFrom.split(r'$$$');
    final lineBodies = playUrl.split(r'$$$');
    final result = <ContentPlayLine>[];
    for (var i = 0; i < lineBodies.length; i++) {
      final episodes = _parseEpisodeSegment(lineBodies[i]);
      if (episodes.isEmpty) continue;
      final name = i < lineNames.length && lineNames[i].trim().isNotEmpty
          ? lineNames[i].trim()
          : '线路 ${i + 1}';
      result.add(ContentPlayLine(name: name, episodes: episodes));
    }
    return result;
  }

  List<ContentEpisode> _parseEpisodeSegment(String segment) {
    final episodes = <ContentEpisode>[];
    final parts = segment.split('#');
    for (var i = 0; i < parts.length; i++) {
      final raw = parts[i].trim();
      if (raw.isEmpty) continue;
      final dollar = raw.indexOf(r'$');
      if (dollar > 0) {
        final title = raw.substring(0, dollar).trim();
        final url = _unescapeUrl(raw.substring(dollar + 1).trim());
        if (url.isNotEmpty) {
          episodes.add(ContentEpisode(
            title: title.isEmpty ? '第${i + 1}集' : title,
            url: url,
          ));
        }
      } else if (raw.startsWith('http')) {
        episodes.add(ContentEpisode(
          title: '第${i + 1}集',
          url: _unescapeUrl(raw),
        ));
      }
    }
    return episodes;
  }

  // ---------------------------------------------------------------------------
  // M3U Live TV
  // ---------------------------------------------------------------------------

  Future<ContentBrowseResult> _browseM3u(
    ContentSource source, {
    ContentCategory? category,
    String? keyword,
  }) async {
    final rawUrl = source.url.trim();
    String text;
    if (rawUrl.startsWith('#EXTM3U')) {
      text = rawUrl;
    } else if (!kIsWeb && ContentSourceStore.isLocalFilePath(rawUrl)) {
      final path = ContentSourceStore.resolveLocalPath(rawUrl);
      final file = File(path);
      if (!await file.exists()) {
        throw ContentSourceException('本地 M3U 文件不存在：$path');
      }
      text = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    } else {
      final resp = await _getWithHeaders(rawUrl);
      text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    }

    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final allItems = <ContentItem>[];
    final groups = <String>{};

    String? pendingTitle;
    String? pendingLogo;
    String? pendingGroup;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF:')) {
        pendingLogo = _extractM3uAttr(line, 'tvg-logo');
        pendingGroup = _extractM3uAttr(line, 'group-title') ?? '默认频道';
        final commaIdx = line.lastIndexOf(',');
        pendingTitle = commaIdx >= 0 && commaIdx + 1 < line.length
            ? line.substring(commaIdx + 1).trim()
            : '直播频道';
        if (pendingGroup.isNotEmpty) {
          groups.add(pendingGroup);
        }
      } else if (!line.startsWith('#')) {
        final title = (pendingTitle?.isNotEmpty == true)
            ? pendingTitle!
            : '频道 ${allItems.length + 1}';
        final group = pendingGroup ?? '默认频道';
        allItems.add(ContentItem(
          id: '${source.id}_${allItems.length}',
          title: title,
          posterUrl: pendingLogo,
          remarks: group,
          categoryName: group,
          directPlayUrl: line,
          sourceId: source.id,
          sourceName: source.name,
          sourceType: source.type,
          playLines: [
            ContentPlayLine(
              name: '直播流',
              episodes: [ContentEpisode(title: title, url: line)],
            ),
          ],
        ));
        pendingTitle = null;
        pendingLogo = null;
        pendingGroup = null;
      }
    }

    final query = (keyword ?? '').trim().toLowerCase();
    final selectedGroup = category?.id;
    final filtered = allItems.where((item) {
      if (selectedGroup != null &&
          selectedGroup.isNotEmpty &&
          query.isEmpty &&
          item.categoryName != selectedGroup) {
        return false;
      }
      if (query.isNotEmpty) {
        return item.title.toLowerCase().contains(query) ||
            (item.categoryName?.toLowerCase().contains(query) ?? false);
      }
      return true;
    }).toList(growable: false);

    final categories = [
      for (final g in groups) ContentCategory(id: g, name: g),
    ];

    return ContentBrowseResult(
      categories: categories,
      items: filtered,
      page: 1,
      hasMore: false,
    );
  }

  static String? _extractM3uAttr(String line, String attr) {
    final match = RegExp('$attr="([^"]*)"', caseSensitive: false)
        .firstMatch(line);
    final value = match?.group(1)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  // ---------------------------------------------------------------------------
  // WeBox / iPlayR JSON Web Scraping Rules
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _loadJsonRule(ContentSource source) async {
    final raw = source.url.trim();
    final cacheKey = '${source.id}|$raw';
    final cached = _jsonRuleCache[cacheKey];
    if (cached != null) return cached;

    String text;
    if (raw.startsWith('{')) {
      text = raw;
    } else if (!kIsWeb && ContentSourceStore.isLocalFilePath(raw)) {
      final path = ContentSourceStore.resolveLocalPath(raw);
      final file = File(path);
      if (!await file.exists()) {
        throw ContentSourceException('本地 JSON 规则文件不存在：$path');
      }
      text = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    } else {
      final resp = await _getWithHeaders(raw);
      text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map) {
      throw const ContentSourceException('JSON 规则格式无效');
    }
    final rule = Map<String, dynamic>.from(decoded);
    _jsonRuleCache[cacheKey] = rule;
    return rule;
  }

  Future<ContentBrowseResult> _browseJsonRule(
    ContentSource source, {
    ContentCategory? category,
    int page = 1,
    String? keyword,
  }) async {
    final rule = await _loadJsonRule(source);
    final headers = _headersForRule(rule, source);

    final categories = <ContentCategory>[];
    if (rule['category'] is List) {
      for (final entry in rule['category'] as List) {
        if (entry is! Map) continue;
        final title = entry['title']?.toString().trim() ?? '';
        final url0 = entry['url0']?.toString().trim() ?? '';
        final url1 = entry['url1']?.toString().trim() ?? '';
        if (title.isEmpty || (url0.isEmpty && url1.isEmpty)) continue;
        categories.add(ContentCategory(
          id: title,
          name: title,
          url0: url0.isEmpty ? url1 : url0,
          url1: url1.isEmpty ? url0 : url1,
        ));
      }
    }

    final query = keyword?.trim() ?? '';
    String targetUrl;
    final bool isSearch = query.isNotEmpty;

    if (isSearch) {
      final firstTpl = rule['search_url_first_page']?.toString() ?? '';
      final nextTpl = rule['search_url_other_page']?.toString() ?? '';
      final template = page <= 1 || nextTpl.isEmpty ? firstTpl : nextTpl;
      if (template.isEmpty) {
        throw const ContentSourceException('该 JSON 源未配置搜索接口');
      }
      targetUrl = template
          .replaceAll('{wd}', Uri.encodeComponent(query))
          .replaceAll('{pg}', '$page');
    } else {
      if (categories.isEmpty) {
        throw const ContentSourceException('该 JSON 源未配置分类地址');
      }
      final activeCat = category ?? categories.first;
      final tpl = page <= 1
          ? (activeCat.url0 ?? activeCat.url1 ?? '')
          : (activeCat.url1 ?? activeCat.url0 ?? '');
      targetUrl = tpl.replaceAll('{pg}', '$page');
    }

    final resp = await _getWithHeaders(targetUrl, headers: headers);
    final htmlText = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final doc = html_parser.parse(htmlText);

    final nodeXpath = (isSearch &&
            (rule['search_vod_node']?.toString().isNotEmpty == true))
        ? rule['search_vod_node'].toString()
        : rule['vod_node']?.toString() ?? '';
    final titleXpath = (isSearch &&
            (rule['search_vod_title']?.toString().isNotEmpty == true))
        ? rule['search_vod_title'].toString()
        : rule['vod_title']?.toString() ?? '';
    final infoXpath = rule['vod_info']?.toString() ?? '';
    final scoreXpath = rule['vod_score']?.toString() ?? '';
    final imageXpath = (isSearch &&
            (rule['search_vod_image_id']?.toString().isNotEmpty == true))
        ? rule['search_vod_image_id'].toString()
        : rule['vod_image_id']?.toString() ?? '';
    final imageRegex = rule['vod_image_regex']?.toString() ?? '';
    final imageTpl = (isSearch &&
            (rule['search_vod_image_url']?.toString().isNotEmpty == true))
        ? rule['search_vod_image_url'].toString()
        : rule['vod_image_url']?.toString() ?? '{id}';
    final linkXpath = (isSearch &&
            (rule['search_vod_link_id']?.toString().isNotEmpty == true))
        ? rule['search_vod_link_id'].toString()
        : rule['vod_link_id']?.toString() ?? '';
    final linkTpl = (isSearch &&
            (rule['search_vod_link_url']?.toString().isNotEmpty == true))
        ? rule['search_vod_link_url'].toString()
        : rule['vod_link_url']?.toString() ?? '{id}';

    final nodes = XPathLite.selectElements(doc, nodeXpath);
    final items = <ContentItem>[];

    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final title = XPathLite.selectString(node, titleXpath);
      if (title.isEmpty) continue;

      var rawImg = XPathLite.selectString(node, imageXpath);
      if (rawImg.isEmpty) {
        rawImg = XPathLite.selectString(
          node,
          '//img/@data-original | //img/@src | //a/@data-original',
        );
      }
      if (imageRegex.isNotEmpty && rawImg.isNotEmpty) {
        rawImg = XPathLite.applyRegex(rawImg, imageRegex) ?? rawImg;
      }
      final posterUrl = _applyUrlTemplate(
        baseUrl: targetUrl,
        template: imageTpl,
        value: rawImg,
      );

      final rawLink = XPathLite.selectString(node, linkXpath);
      final detailUrl = _applyUrlTemplate(
        baseUrl: targetUrl,
        template: linkTpl,
        value: rawLink,
      );

      final remarks = _nonEmpty(XPathLite.selectString(node, infoXpath));
      final score = _nonEmpty(XPathLite.selectString(node, scoreXpath));

      items.add(ContentItem(
        id: detailUrl ?? '${source.id}_${page}_$i',
        title: title,
        posterUrl: posterUrl,
        score: score,
        remarks: remarks,
        detailUrl: detailUrl,
        sourceId: source.id,
        sourceName: source.name,
        sourceType: source.type,
        headers: headers,
      ));
    }

    final hasPagination = !isSearch
        ? (category?.url1?.contains('{pg}') ??
            categories.firstOrNull?.url1?.contains('{pg}') ??
            false)
        : (rule['search_url_other_page']?.toString().isNotEmpty ?? false);

    return ContentBrowseResult(
      categories: categories,
      items: items,
      page: page,
      hasMore: hasPagination && items.isNotEmpty,
    );
  }

  Future<ContentItem> _fetchJsonRuleDetail(
    ContentSource source,
    ContentItem item,
  ) async {
    final detailUrl = item.detailUrl;
    if (detailUrl == null || detailUrl.isEmpty) return item;
    final rule = await _loadJsonRule(source);
    final headers = _headersForRule(rule, source);
    final resp = await _getWithHeaders(detailUrl, headers: headers);
    final htmlText = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final doc = html_parser.parse(htmlText);

    final groupXpath = rule['playlist_group_node']?.toString() ?? '';
    final epTitleXpath = rule['playlist_title']?.toString() ?? '//li/a';
    final epLinkXpath =
        rule['playlist_link_id']?.toString() ?? '//li/a/@href';
    final epLinkTpl = rule['playlist_link_url']?.toString() ?? '{id}';
    final infoXpath = rule['playlist_info']?.toString() ?? '';

    final groups = XPathLite.selectElements(doc, groupXpath);
    final playLines = <ContentPlayLine>[];

    for (var gIdx = 0; gIdx < groups.length; gIdx++) {
      final groupNode = groups[gIdx];
      final episodes = <ContentEpisode>[];

      // Usually each <li> contains one <a>
      final anchorLinks = XPathLite.selectElements(groupNode, '//a');
      if (anchorLinks.isNotEmpty) {
        for (var eIdx = 0; eIdx < anchorLinks.length; eIdx++) {
          final a = anchorLinks[eIdx];
          final epTitle = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          final href = (a.attributes['href'] ?? '').trim();
          final epUrl = _applyUrlTemplate(
            baseUrl: detailUrl,
            template: epLinkTpl,
            value: href,
          );
          if (epUrl != null && epUrl.isNotEmpty) {
            episodes.add(ContentEpisode(
              title: epTitle.isEmpty ? '第${eIdx + 1}集' : epTitle,
              url: epUrl,
            ));
          }
        }
      } else {
        final epTitle = XPathLite.selectString(groupNode, epTitleXpath);
        final rawHref = XPathLite.selectString(groupNode, epLinkXpath);
        final epUrl = _applyUrlTemplate(
          baseUrl: detailUrl,
          template: epLinkTpl,
          value: rawHref,
        );
        if (epUrl != null && epUrl.isNotEmpty) {
          episodes.add(ContentEpisode(
            title: epTitle.isEmpty ? '正片' : epTitle,
            url: epUrl,
          ));
        }
      }

      if (episodes.isNotEmpty) {
        playLines.add(ContentPlayLine(
          name: '线路 ${gIdx + 1}',
          episodes: episodes,
        ));
      }
    }

    final overview = _nonEmpty(XPathLite.selectString(doc, infoXpath));
    return item.copyWith(
      overview: overview ?? item.overview,
      playLines: playLines,
      headers: headers,
    );
  }

  // ---------------------------------------------------------------------------
  // WeBox JS Plugins (macOS JavaScriptCore Runtime)
  // ---------------------------------------------------------------------------

  Future<String> _loadJsScript(ContentSource source) async {
    final raw = source.url.trim();
    final cacheKey = '${source.id}|$raw';
    final cached = _jsScriptCache[cacheKey];
    if (cached != null) return cached;

    String script;
    if (!kIsWeb && ContentSourceStore.isLocalFilePath(raw)) {
      final path = ContentSourceStore.resolveLocalPath(raw);
      final file = File(path);
      if (!await file.exists()) {
        throw ContentSourceException('本地 JS 文件不存在：$path');
      }
      script = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    } else if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final resp = await _getWithHeaders(raw);
      script = utf8.decode(resp.bodyBytes, allowMalformed: true);
    } else {
      script = raw;
    }

    final lowerHead = script.trimLeft().toLowerCase();
    if (lowerHead.startsWith('<!doctype') || lowerHead.startsWith('<html')) {
      throw const ContentSourceException(
        '该地址返回的是 HTML 网页而非 WeBox JS 插件脚本；若需修改站点域名，请点该源的「配置参数」设置 site',
      );
    }

    _jsScriptCache[cacheKey] = script;
    return script;
  }

  (String?, Map<String, dynamic>?) _parseJsPoster(dynamic rawPoster) {
    if (rawPoster is String) {
      return (_cleanImageUrl(rawPoster), null);
    }
    if (rawPoster is Map) {
      final url = _cleanImageUrl(rawPoster['url']?.toString());
      final decodeRaw = rawPoster['decode'];
      final decode = decodeRaw is Map
          ? Map<String, dynamic>.from(decodeRaw)
          : null;
      return (url, decode);
    }
    return (null, null);
  }

  Future<ContentBrowseResult> _browseJs(
    ContentSource source, {
    ContentCategory? category,
    int page = 1,
    String? keyword,
  }) async {
    final script = await _loadJsScript(source);
    final query = keyword?.trim() ?? '';

    var categories = const <ContentCategory>[];
    final defaultCatKey = '${source.id}|${source.url.trim()}';
    var defaultCategory = _jsDefaultCategoryCache[defaultCatKey];
    if ((page == 1 && query.isEmpty) || defaultCategory == null) {
      try {
        final rawFilters = await WeBoxJsBridge.invoke(
          sourceId: source.id,
          script: script,
          action: 'filters',
          settings: source.settings,
        );
        if (rawFilters is List) {
          for (final f in rawFilters) {
            if (f is Map && f['key'] == 'category' && f['options'] is List) {
              final opts = (f['options'] as List).whereType<Map>().toList();
              final declaredDefault = f['default']?.toString();
              if (declaredDefault != null && declaredDefault.isNotEmpty) {
                defaultCategory = declaredDefault;
              } else if (opts.isNotEmpty) {
                defaultCategory = opts.first['value']?.toString() ?? 'all';
              }
              if (defaultCategory != null && defaultCategory.isNotEmpty) {
                _jsDefaultCategoryCache[defaultCatKey] = defaultCategory;
              }
              categories = opts
                  .map((o) => ContentCategory(
                        id: o['value']?.toString() ?? '',
                        name: o['label']?.toString() ?? '',
                      ))
                  .where((c) =>
                      c.id.isNotEmpty &&
                      c.name.isNotEmpty &&
                      c.id != defaultCategory)
                  .toList(growable: false);
              break;
            }
          }
        }
      } catch (_) {}
    }

    final catId = category?.id ?? defaultCategory ?? 'all';
    final cursorKey = '${source.id}|$catId|$query|$page';
    final cursor = page <= 1 ? null : _jsNextCursorCache[cursorKey];
    final dynamic rawData = query.isNotEmpty
        ? await WeBoxJsBridge.invoke(
            sourceId: source.id,
            script: script,
            action: 'search',
            settings: source.settings,
            params: {
              'query': query,
              'cursor': cursor,
              'filters': const <String, dynamic>{},
              'refresh': false,
            },
          )
        : await WeBoxJsBridge.invoke(
            sourceId: source.id,
            script: script,
            action: 'list',
            settings: source.settings,
            params: {
              'filters': {'category': catId},
              'cursor': cursor,
              'refresh': page == 1,
            },
          );

    if (rawData is! Map) {
      throw const ContentSourceException('JS 插件返回列表格式无效');
    }

    final nextCursor = rawData['nextCursor']?.toString();
    _jsNextCursorCache['${source.id}|$catId|$query|${page + 1}'] =
        (nextCursor == null || nextCursor.isEmpty) ? null : nextCursor;

    final items = <ContentItem>[];
    if (rawData['items'] is List) {
      for (final rawItem in rawData['items'] as List) {
        if (rawItem is! Map) continue;
        final id = rawItem['id']?.toString() ?? '';
        final title = rawItem['title']?.toString().trim() ?? '';
        if (id.isEmpty || title.isEmpty) continue;
        final (posterUrl, posterDecode) = _parseJsPoster(rawItem['poster']);
        String? score;
        if (rawItem['rating'] is Map && rawItem['rating']['value'] != null) {
          score = rawItem['rating']['value'].toString();
        }
        items.add(ContentItem(
          id: id,
          title: title,
          posterUrl: posterUrl,
          posterDecode: posterDecode,
          score: score,
          remarks: _nonEmpty(rawItem['subtitle']?.toString()),
          detailUrl: id,
          sourceId: source.id,
          sourceName: source.name,
          sourceType: source.type,
        ));
      }
    }

    return ContentBrowseResult(
      categories: categories,
      items: items,
      page: page,
      hasMore: nextCursor != null && nextCursor.isNotEmpty,
    );
  }

  Future<ContentItem> _fetchJsDetail(
    ContentSource source,
    ContentItem item,
  ) async {
    final script = await _loadJsScript(source);
    final raw = await WeBoxJsBridge.invoke(
      sourceId: source.id,
      script: script,
      action: 'detail',
      settings: source.settings,
      params: {'id': item.id},
    );
    if (raw is! Map) return item;

    final playLines = <ContentPlayLine>[];
    if (raw['groups'] is List) {
      for (final g in raw['groups'] as List) {
        if (g is! Map) continue;
        final groupId = g['id']?.toString() ?? 'main';
        final groupName = g['name']?.toString() ?? '默认线路';
        final episodes = <ContentEpisode>[];
        if (g['episodes'] is List) {
          for (final ep in g['episodes'] as List) {
            if (ep is! Map) continue;
            final epId = ep['id']?.toString() ?? '';
            final epName = ep['name']?.toString() ?? '正片';
            if (epId.isNotEmpty) {
              episodes.add(ContentEpisode(
                title: epName,
                url: epId,
                groupId: groupId,
              ));
            }
          }
        }
        if (episodes.isNotEmpty) {
          playLines.add(ContentPlayLine(
            id: groupId,
            name: groupName,
            episodes: episodes,
          ));
        }
      }
    }

    final (posterUrl, posterDecode) = _parseJsPoster(raw['poster']);
    return item.copyWith(
      posterUrl: posterUrl ?? item.posterUrl,
      posterDecode: posterDecode ?? item.posterDecode,
      overview: _nonEmpty(raw['summary']?.toString()) ?? item.overview,
      playLines: playLines,
    );
  }

  Future<ResolvedPlayStream> _resolveJsPlayableUrl(
    ContentSource source,
    ContentItem item,
    ContentEpisode episode,
  ) async {
    final script = await _loadJsScript(source);
    final raw = await WeBoxJsBridge.invoke(
      sourceId: source.id,
      script: script,
      action: 'play',
      settings: source.settings,
      params: {
        'contentId': item.id,
        'groupId': episode.groupId ?? 'main',
        'episodeId': episode.url,
      },
    );
    if (raw is! Map || raw['sources'] is! List) {
      throw const ContentSourceException('JS 插件未返回播放线路');
    }
    final sources = (raw['sources'] as List).whereType<Map>().toList();
    if (sources.isEmpty) {
      throw const ContentSourceException('未解析到有效视频流地址');
    }
    final first = sources.first;
    var url = first['url']?.toString().trim() ?? '';
    if (url.isEmpty) {
      throw const ContentSourceException('播放地址为空');
    }
    final headers = <String, String>{};
    if (first['headers'] is Map) {
      (first['headers'] as Map).forEach((k, v) {
        if (k != null && v != null) {
          headers[k.toString()] = v.toString();
        }
      });
    }
    if (first['processor'] is Map) {
      final processor = Map<String, dynamic>.from(first['processor'] as Map);
      try {
        final processed = await WeBoxJsBridge.invoke(
          sourceId: source.id,
          script: script,
          action: 'mediaRequest',
          settings: source.settings,
          params: {
            'processorName': processor['request']?.toString() ?? 'request',
            'url': url,
            'headers': headers,
            'kind': 'playlist',
            'context': processor['context'] is Map
                ? Map<String, dynamic>.from(processor['context'] as Map)
                : const <String, dynamic>{},
          },
        );
        if (processed is Map) {
          final nextUrl = processed['url']?.toString().trim();
          if (nextUrl != null && nextUrl.isNotEmpty) {
            url = nextUrl;
          }
          if (processed['headers'] is Map) {
            headers.clear();
            (processed['headers'] as Map).forEach((k, v) {
              if (k != null && v != null) {
                headers[k.toString()] = v.toString();
              }
            });
          }
        }
      } catch (_) {}
    }
    return ResolvedPlayStream(url: url, headers: headers);
  }

  // ---------------------------------------------------------------------------
  // Shared Helpers
  // ---------------------------------------------------------------------------

  Future<http.Response> _getWithHeaders(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    final mergedHeaders = <String, String>{
      'User-Agent': _defaultUserAgent,
      ...headers,
    };
    final resp = await _client
        .get(Uri.parse(url), headers: mergedHeaders)
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ContentSourceException('请求失败 (HTTP ${resp.statusCode})');
    }
    return resp;
  }

  Map<String, String> _headersForRule(
    Map<String, dynamic> rule,
    ContentSource source,
  ) {
    final ua = rule['user_agent']?.toString().trim() ??
        source.userAgent?.trim() ??
        _defaultUserAgent;
    final referer =
        rule['referer']?.toString().trim() ?? source.referer?.trim() ?? '';
    return {
      if (ua.isNotEmpty) 'User-Agent': ua,
      if (referer.isNotEmpty) 'Referer': referer,
    };
  }

  static Uri _appendQuery(Uri base, Map<String, String> params) {
    final merged = Map<String, String>.from(base.queryParameters);
    merged.addAll(params);
    return base.replace(queryParameters: merged);
  }

  static String? _applyUrlTemplate({
    required String baseUrl,
    required String template,
    required String value,
  }) {
    final v = value.trim();
    if (v.isEmpty) return null;
    final replaced = template.isEmpty
        ? v
        : (template.contains('{id}') ? template.replaceAll('{id}', v) : '$template$v');
    return _resolveRelativeUrl(baseUrl, replaced);
  }

  static String _resolveRelativeUrl(String baseUrl, String target) {
    final t = target.trim();
    if (t.isEmpty) return '';
    if (t.startsWith('http://') || t.startsWith('https://')) return t;
    if (t.startsWith('//')) {
      final baseUri = Uri.tryParse(baseUrl);
      return '${baseUri?.scheme ?? 'https'}:$t';
    }
    final baseUri = Uri.tryParse(baseUrl);
    if (baseUri == null) return t;
    return baseUri.resolve(t).toString();
  }

  static bool _looksLikeDirectMediaUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('.m3u8') ||
        lower.contains('.mp4') ||
        lower.contains('.mkv') ||
        lower.contains('.flv') ||
        lower.contains('.ts') ||
        lower.contains('.mov') ||
        lower.contains('mime=video');
  }

  static String? _extractPlayUrlFromHtml(String html) {
    final patterns = [
      RegExp(r'"url"\s*:\s*"(https?:\\?/\\?/[^"]+\.(?:m3u8|mp4)[^"]*)"',
          caseSensitive: false),
      RegExp(r'"url"\s*:\s*"(https?:\\?/\\?/[^"]+)"', caseSensitive: false),
      RegExp(r'(https?://[^\s"\x27<>]+\.m3u8[^\s"\x27<>]*)',
          caseSensitive: false),
      RegExp(r'(https?://[^\s"\x27<>]+\.mp4[^\s"\x27<>]*)',
          caseSensitive: false),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(html);
      if (m != null && m.group(1) != null) {
        return m.group(1)!;
      }
    }
    return null;
  }

  static String _unescapeUrl(String raw) => raw.replaceAll(r'\/', '/');

  static String? _cleanImageUrl(String? raw) {
    if (raw == null) return null;
    final cleaned = _unescapeUrl(raw).trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _nonEmpty(String? raw) {
    final v = raw?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  static String? _stripHtml(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }
}
