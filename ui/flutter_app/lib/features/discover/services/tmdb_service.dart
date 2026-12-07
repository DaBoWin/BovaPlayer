import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../core/config/env_config.dart';
import '../models/discover_feed.dart';
import 'tmdb_credentials.dart';
import '../models/discover_section.dart';
import '../models/tmdb_media_item.dart';

class TmdbService {
  TmdbService({http.Client? client})
      : _client = client ?? http.Client(),
        _imageBaseUrl = EnvConfig.tmdbImageBaseUrl;

  final http.Client _client;
  String _imageBaseUrl;
  Future<void>? _configurationFuture;
  final Map<String, String> _zhPosterCache = <String, String>{};

  /// 凭证来源见 [TmdbCredentials]：用户配置优先，其次 .env 默认值。
  bool get isConfigured => TmdbCredentials.isConfigured;

  /// 用 TMDB `/configuration` 验证尚未保存的凭证。成功返回 null，失败返回稳定错误码。
  Future<String?> testCredentials({
    required String readAccessToken,
    required String apiKey,
  }) async {
    final token = readAccessToken.trim();
    final key = apiKey.trim();
    if (token.isEmpty && key.isEmpty) return 'missing_credentials';

    final query = <String, String>{'language': EnvConfig.tmdbLanguage};
    if (token.isEmpty) query['api_key'] = key;
    final baseUrl = EnvConfig.tmdbBaseUrl.replaceFirst(RegExp(r'/$'), '');
    final uri =
        Uri.parse('$baseUrl/configuration').replace(queryParameters: query);
    try {
      final response = await _client.get(
        uri,
        headers: {
          'accept': 'application/json',
          if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode >= 200 && response.statusCode < 300) return null;
      if (response.statusCode == 401 || response.statusCode == 403) {
        return 'invalid_credentials';
      }
      if (response.statusCode >= 500) return 'service_unavailable';
      return 'http_${response.statusCode}';
    } on TimeoutException {
      return 'timeout';
    } on SocketException {
      return 'network_error';
    } catch (_) {
      return 'network_error';
    }
  }

  Future<DiscoverPayload> fetchPayload(DiscoverFeed feed) async {
    if (!isConfigured) {
      return const DiscoverPayload(
        featured: null,
        wallItems: [],
        sections: [],
      );
    }

    await _ensureConfiguration();

    switch (feed) {
      case DiscoverFeed.home:
        return _fetchHomePayload();
      case DiscoverFeed.movies:
        return _fetchMoviePayload();
      case DiscoverFeed.shows:
        return _fetchShowPayload();
    }
  }

  Future<List<TmdbMediaItem>> searchMulti(String query) async {
    if (!isConfigured || query.trim().isEmpty) {
      return const [];
    }

    await _ensureConfiguration();
    final items = await _fetchList(
      '/search/multi',
      queryParameters: {'query': query.trim(), 'include_adult': 'false'},
    );
    return _localizeItemsPosters(items);
  }

  String imageUrl(
    String? path, {
    String size = 'w780',
  }) {
    if (path == null || path.isEmpty) return '';
    return '$_imageBaseUrl$size$path';
  }

  Future<void> _ensureConfiguration() {
    return _configurationFuture ??= _loadConfigurationOnce();
  }

  Future<void> _loadConfigurationOnce() async {
    if (EnvConfig.tmdbImageBaseUrl.isNotEmpty) {
      _imageBaseUrl = _normalizeImageBaseUrl(EnvConfig.tmdbImageBaseUrl);
    }

    try {
      final json = await _getJson('/configuration');
      final images = json['images'] as Map<String, dynamic>?;
      final secureBaseUrl = images?['secure_base_url']?.toString();
      if (secureBaseUrl != null && secureBaseUrl.isNotEmpty) {
        _imageBaseUrl = _normalizeImageBaseUrl(secureBaseUrl);
      }
    } catch (_) {
      _configurationFuture = null;
      _imageBaseUrl = _normalizeImageBaseUrl(EnvConfig.tmdbImageBaseUrl);
    }
  }

  String _normalizeImageBaseUrl(String value) {
    if (value.isEmpty) {
      return 'https://image.tmdb.org/t/p/';
    }

    final trimmed = value.trim();
    return trimmed.endsWith('/') ? trimmed : '$trimmed/';
  }

  Future<DiscoverPayload> _fetchHomePayload() async {
    final responses = await Future.wait([
      _fetchList('/trending/all/day'),
      _fetchList('/movie/popular', forceType: 'movie'),
      _fetchList('/tv/popular', forceType: 'tv'),
      _fetchList('/movie/now_playing', forceType: 'movie'),
    ]);

    final featured = _pickFeatured(responses[0], fallback: responses[1]);
    final wall = _mergeUnique([responses[1], responses[3], responses[2]])
        .take(18)
        .toList();

    return _localizePayloadPosters(DiscoverPayload(
      featured: featured,
      wallItems: wall,
      sections: [
        DiscoverSection(
          titleKey: 'discoverTrendingNow',
          subtitleKey: 'discoverTrendingNowSub',
          items: responses[0].take(12).toList(),
        ),
        DiscoverSection(
          titleKey: 'discoverPopularMovies',
          subtitleKey: 'discoverPopularMoviesSub',
          items: responses[1].take(12).toList(),
        ),
        DiscoverSection(
          titleKey: 'discoverPopularTV',
          subtitleKey: 'discoverPopularTVSub',
          items: responses[2].take(12).toList(),
        ),
      ],
    ));
  }

  Future<DiscoverPayload> _fetchMoviePayload() async {
    final responses = await Future.wait([
      _fetchList('/trending/movie/day', forceType: 'movie'),
      _fetchList('/movie/popular', forceType: 'movie'),
      _fetchList('/movie/now_playing', forceType: 'movie'),
      _fetchList('/discover/movie', forceType: 'movie', queryParameters: {
        'sort_by': 'popularity.desc',
        'vote_count.gte': '120',
      }),
    ]);

    final featured = _pickFeatured(responses[0], fallback: responses[1]);
    final wall = _mergeUnique([responses[1], responses[2], responses[3]])
        .take(20)
        .toList();

    return _localizePayloadPosters(DiscoverPayload(
      featured: featured,
      wallItems: wall,
      sections: [
        DiscoverSection(
          titleKey: 'discoverTrendingMovies',
          subtitleKey: 'discoverTrendingMoviesSub',
          items: responses[0].take(12).toList(),
        ),
        DiscoverSection(
          titleKey: 'discoverNowPlaying',
          subtitleKey: 'discoverNowPlayingSub',
          items: responses[2].take(12).toList(),
        ),
        DiscoverSection(
          titleKey: 'discoverMovies',
          subtitleKey: 'discoverMoviesSub',
          items: responses[3].take(12).toList(),
        ),
      ],
    ));
  }

  Future<DiscoverPayload> _fetchShowPayload() async {
    final responses = await Future.wait([
      _fetchList('/trending/tv/day', forceType: 'tv'),
      _fetchList('/tv/popular', forceType: 'tv'),
      _fetchList('/discover/tv', forceType: 'tv', queryParameters: {
        'sort_by': 'popularity.desc',
        'vote_count.gte': '80',
      }),
    ]);

    final featured = _pickFeatured(responses[0], fallback: responses[1]);
    final wall = _mergeUnique([responses[1], responses[2], responses[0]])
        .take(20)
        .toList();

    return _localizePayloadPosters(DiscoverPayload(
      featured: featured,
      wallItems: wall,
      sections: [
        DiscoverSection(
          titleKey: 'discoverTrendingShows',
          subtitleKey: 'discoverTrendingShowsSub',
          items: responses[0].take(12).toList(),
        ),
        DiscoverSection(
          titleKey: 'discoverPopularTVShows',
          subtitleKey: 'discoverPopularTVShowsSub',
          items: responses[1].take(12).toList(),
        ),
        DiscoverSection(
          titleKey: 'discoverTV',
          subtitleKey: 'discoverTVSub',
          items: responses[2].take(12).toList(),
        ),
      ],
    ));
  }

  Future<DiscoverPayload> _localizePayloadPosters(DiscoverPayload payload) async {
    if (!EnvConfig.tmdbLanguage.startsWith('zh')) {
      return payload;
    }

    final allItems = <TmdbMediaItem>[
      if (payload.featured != null) payload.featured!,
      ...payload.wallItems,
      for (final section in payload.sections) ...section.items,
    ];
    await _warmChinesePosterCache(allItems);

    TmdbMediaItem applyCached(TmdbMediaItem item) {
      final path = _zhPosterCache['${item.mediaType}-${item.id}'];
      if (path != null && path.isNotEmpty) {
        return item.copyWith(posterPath: path);
      }
      return item;
    }

    return DiscoverPayload(
      featured: payload.featured == null ? null : applyCached(payload.featured!),
      wallItems: payload.wallItems.map(applyCached).toList(growable: false),
      sections: [
        for (final section in payload.sections)
          DiscoverSection(
            titleKey: section.titleKey,
            subtitleKey: section.subtitleKey,
            items: section.items.map(applyCached).toList(growable: false),
          ),
      ],
    );
  }

  Future<List<TmdbMediaItem>> _localizeItemsPosters(
    List<TmdbMediaItem> items,
  ) async {
    if (!EnvConfig.tmdbLanguage.startsWith('zh') || items.isEmpty) {
      return items;
    }
    await _warmChinesePosterCache(items);
    return items.map((item) {
      final path = _zhPosterCache['${item.mediaType}-${item.id}'];
      if (path != null && path.isNotEmpty) {
        return item.copyWith(posterPath: path);
      }
      return item;
    }).toList(growable: false);
  }

  Future<void> _warmChinesePosterCache(List<TmdbMediaItem> items) async {
    final pending = <String, TmdbMediaItem>{};
    for (final item in items) {
      if (item.id <= 0) continue;
      if (item.mediaType != 'movie' && item.mediaType != 'tv') continue;
      final key = '${item.mediaType}-${item.id}';
      if (_zhPosterCache.containsKey(key)) continue;
      pending.putIfAbsent(key, () => item);
    }
    if (pending.isEmpty) return;

    final entries = pending.entries.toList(growable: false);
    const batchSize = 6;
    for (var i = 0; i < entries.length; i += batchSize) {
      final batch = entries.skip(i).take(batchSize);
      await Future.wait(
        batch.map((entry) async {
          final resolved = await _fetchBestChinesePoster(entry.value);
          _zhPosterCache[entry.key] = resolved ?? '';
        }),
      );
    }
  }

  Future<String?> _fetchBestChinesePoster(TmdbMediaItem item) async {
    try {
      final json = await _getJson(
        '/${item.mediaType}/${item.id}/images',
        queryParameters: const {
          'include_image_language': 'zh,zh-CN,zh-TW,zh-HK,zh-SG',
        },
        timeout: const Duration(seconds: 4),
      );
      final posters = (json['posters'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .where((p) {
                final path = p['file_path']?.toString() ?? '';
                final lang = (p['iso_639_1']?.toString() ?? '').toLowerCase();
                return path.isNotEmpty && lang.startsWith('zh');
              })
              .toList() ??
          const [];
      if (posters.isEmpty) return null;

      int langPriority(String? rawLang) {
        final lang = (rawLang ?? '').toLowerCase();
        if (lang == 'zh' || lang == 'zh-cn' || lang == 'zh-sg') return 2;
        if (lang.startsWith('zh')) return 1;
        return 0;
      }

      posters.sort((a, b) {
        final prioCompare = langPriority(b['iso_639_1']?.toString())
            .compareTo(langPriority(a['iso_639_1']?.toString()));
        if (prioCompare != 0) return prioCompare;
        final voteCountCompare = ((b['vote_count'] as num?)?.toInt() ?? 0)
            .compareTo((a['vote_count'] as num?)?.toInt() ?? 0);
        if (voteCountCompare != 0) return voteCountCompare;
        final voteAvgCompare = ((b['vote_average'] as num?)?.toDouble() ?? 0)
            .compareTo((a['vote_average'] as num?)?.toDouble() ?? 0);
        return voteAvgCompare;
      });

      return posters.first['file_path']?.toString();
    } catch (_) {
      return null;
    }
  }

  TmdbMediaItem? _pickFeatured(
    List<TmdbMediaItem> primary, {
    List<TmdbMediaItem> fallback = const [],
  }) {
    for (final item in [...primary, ...fallback]) {
      if ((item.backdropPath ?? '').isNotEmpty) return item;
    }
    return (primary.isNotEmpty
        ? primary.first
        : (fallback.isNotEmpty ? fallback.first : null));
  }

  List<TmdbMediaItem> _mergeUnique(List<List<TmdbMediaItem>> lists) {
    final seen = <String>{};
    final merged = <TmdbMediaItem>[];
    for (final list in lists) {
      for (final item in list) {
        final key = '${item.mediaType}-${item.id}';
        if (seen.add(key)) {
          merged.add(item);
        }
      }
    }
    return merged;
  }

  Future<List<TmdbMediaItem>> _fetchList(
    String path, {
    String? forceType,
    Map<String, String>? queryParameters,
  }) async {
    final json = await _getJson(path, queryParameters: queryParameters);
    final results = (json['results'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const [];
    return results
        .map((item) => TmdbMediaItem.fromJson(item, forceType: forceType))
        .where((item) => item.posterPath != null || item.backdropPath != null)
        .toList();
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String>? queryParameters,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final mergedQuery = <String, String>{
      'language': EnvConfig.tmdbLanguage,
      ...?queryParameters,
    };

    final token = TmdbCredentials.readAccessToken;
    final apiKey = TmdbCredentials.apiKey;
    if (token.isEmpty && apiKey.isNotEmpty) {
      mergedQuery['api_key'] = apiKey;
    }

    final baseUrl = EnvConfig.tmdbBaseUrl.replaceFirst(RegExp(r'/$'), '');
    final uri =
        Uri.parse('$baseUrl$path').replace(queryParameters: mergedQuery);
    final response = await _client.get(
      uri,
      headers: {
        'accept': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    ).timeout(timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('TMDB request failed (${response.statusCode})');
    }

    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}
