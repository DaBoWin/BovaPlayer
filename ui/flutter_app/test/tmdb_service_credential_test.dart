import 'dart:convert';

import 'package:bova_player_flutter/core/providers/locale_provider.dart';
import 'package:bova_player_flutter/features/discover/models/discover_feed.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_credentials.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    dotenv.testLoad(
      fileInput:
          'TMDB_BASE_URL=https://api.themoviedb.org/3\nTMDB_LANGUAGE=en-US',
    );
  });

  test(
      'v4 bearer token validates with Authorization header and no api_key query',
      () async {
    late http.Request captured;
    final service = TmdbService(
      client: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'images': {}}), 200);
      }),
    );

    expect(
      await service.testCredentials(
        readAccessToken: 'user-v4-token',
        apiKey: 'unused-v3-key',
      ),
      isNull,
    );
    expect(captured.url.path, '/3/configuration');
    expect(captured.headers['Authorization'], 'Bearer user-v4-token');
    expect(captured.url.queryParameters, isNot(contains('api_key')));
  });

  test('v3 key validates as query parameter and not bearer token', () async {
    late http.Request captured;
    final service = TmdbService(
      client: MockClient((request) async {
        captured = request;
        return http.Response('{}', 200);
      }),
    );

    expect(
      await service.testCredentials(readAccessToken: '', apiKey: 'user-v3-key'),
      isNull,
    );
    expect(captured.url.queryParameters['api_key'], 'user-v3-key');
    expect(captured.headers.containsKey('Authorization'), isFalse);
  });

  test('401/403 report invalid credentials; 5xx is service unavailable',
      () async {
    for (final status in [401, 403]) {
      final service = TmdbService(
        client: MockClient((_) async => http.Response('{}', status)),
      );
      expect(
        await service.testCredentials(
          readAccessToken: 'bad-token',
          apiKey: '',
        ),
        'invalid_credentials',
      );
    }
    final down = TmdbService(
      client: MockClient((_) async => http.Response('', 503)),
    );
    expect(
      await down.testCredentials(readAccessToken: '', apiKey: 'key'),
      'service_unavailable',
    );
  });

  test('missing credentials are rejected before network request', () async {
    var calls = 0;
    final service = TmdbService(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    expect(
      await service.testCredentials(readAccessToken: '', apiKey: '  '),
      'missing_credentials',
    );
    expect(calls, 0);
  });

  test('zh locale requests zh-CN and replaces English posters with Chinese posters when available',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'app_locale': 'zh'});
    TmdbCredentials.resetForTest();
    dotenv.testLoad(
      fileInput:
          'TMDB_BASE_URL=https://api.themoviedb.org/3\nTMDB_LANGUAGE=en-US\nTMDB_API_KEY=test-key',
    );
    await LocaleProvider.preload();
    final provider = LocaleProvider();
    await provider.setLocale(const Locale('zh'));

    final requestedPaths = <String, Map<String, String>>{};
    final service = TmdbService(
      client: MockClient((request) async {
        requestedPaths[request.url.path] = request.url.queryParameters;
        if (request.url.path == '/3/configuration') {
          return http.Response(
            jsonEncode({
              'images': {'secure_base_url': 'https://image.tmdb.org/t/p/'}
            }),
            200,
          );
        }
        if (request.url.path == '/3/movie/101/images') {
          return http.Response(
            jsonEncode({
              'posters': [
                {
                  'file_path': '/tw-poster.jpg',
                  'iso_639_1': 'zh-TW',
                  'vote_count': 10,
                  'vote_average': 8.0,
                },
                {
                  'file_path': '/zh-cn-poster.jpg',
                  'iso_639_1': 'zh',
                  'vote_count': 5,
                  'vote_average': 7.5,
                },
              ],
            }),
            200,
          );
        }
        if (request.url.path == '/3/tv/202/images') {
          return http.Response(jsonEncode({'posters': []}), 200);
        }
        if (request.url.path == '/3/trending/all/day' ||
            request.url.path == '/3/movie/popular' ||
            request.url.path == '/3/movie/now_playing') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'results': [
                {
                  'id': 101,
                  'media_type': 'movie',
                  'title': '测试电影',
                  'original_title': 'Test Movie',
                  'overview': '中文简介',
                  'poster_path': '/en-default.jpg',
                  'backdrop_path': '/backdrop.jpg',
                }
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.path == '/3/tv/popular') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'results': [
                {
                  'id': 202,
                  'media_type': 'tv',
                  'name': '测试剧集',
                  'original_name': 'Test Show',
                  'overview': '剧集简介',
                  'poster_path': '/tv-fallback.jpg',
                  'backdrop_path': '/tv-backdrop.jpg',
                }
              ],
            })),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'results': []}), 200);
      }),
    );

    final payload = await service.fetchPayload(DiscoverFeed.home);
    expect(requestedPaths['/3/movie/popular']?['language'], 'zh-CN');
    expect(payload.wallItems.first.posterPath, '/zh-cn-poster.jpg');
    expect(payload.wallItems.last.posterPath, '/tv-fallback.jpg');

    await provider.clearLocale();
    TmdbCredentials.resetForTest();
  });
}
