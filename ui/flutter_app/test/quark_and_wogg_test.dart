import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bova_player_flutter/core/providers/locale_provider.dart';
import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/features/auth/domain/entities/user.dart'
    as auth_entities;
import 'package:bova_player_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:bova_player_flutter/features/auth/domain/services/auth_service.dart';
import 'package:bova_player_flutter/features/auth/presentation/providers/auth_provider.dart'
    as auth_provider;
import 'package:bova_player_flutter/features/content_sources/models/content_item.dart';
import 'package:bova_player_flutter/features/content_sources/models/content_source.dart';
import 'package:bova_player_flutter/features/content_sources/services/content_source_client.dart';
import 'package:bova_player_flutter/features/quark/services/cloud_drive_services.dart';
import 'package:bova_player_flutter/features/quark/services/quark_auth_service.dart';
import 'package:bova_player_flutter/features/quark/services/quark_drive_service.dart';
import 'package:bova_player_flutter/features/quark/services/quark_proxy_server.dart';
import 'package:bova_player_flutter/features/quark/services/wogg_builtin_plugin.dart';
import 'package:bova_player_flutter/features/settings/pages/settings_page.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:bova_player_flutter/player/playback_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

class _StubAuthRepo implements AuthRepository {
  @override
  Stream<auth_entities.User?> get authStateChanges =>
      const Stream<auth_entities.User?>.empty();

  @override
  Future<auth_entities.User?> getCurrentUser() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'TMDB_READ_ACCESS_TOKEN=\nTMDB_API_KEY=\n');
    await QuarkAuthService.instance.logout();
    await UcAuthService.instance.logout();
    await Pan123AuthService.instance.logout();
  });

  test('QuarkAuthService QR login polls ticket, captures cookies, and loads member quota',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('getTokenForQrcodeLogin')) {
        return http.Response(
          jsonEncode({
            'status': 2000000,
            'data': {
              'members': {'token': 'qr_tok_123'}
            }
          }),
          200,
        );
      }
      if (url.contains('getServiceTicketByQrcodeToken')) {
        return http.Response(
          jsonEncode({
            'status': 2000000,
            'data': {
              'members': {'service_ticket': 'st_abc'}
            }
          }),
          200,
        );
      }
      if (url.startsWith('https://pan.quark.cn/account/info?st=')) {
        return http.Response(
          jsonEncode({'status': 200}),
          200,
          headers: {
            'set-cookie': '__pus=pus_val; Path=/; HttpOnly, __puus=puus_val; Path=/; HttpOnly',
          },
        );
      }
      if (url.contains('/1/clouddrive/config')) {
        return http.Response(jsonEncode({'code': 0}), 200);
      }
      if (url.contains('/1/clouddrive/member')) {
        expect(request.headers['Cookie'], contains('__pus=pus_val'));
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'member_type': 'SVIP',
              'total_capacity': 6597069766656,
              'use_capacity': 107374182400,
            },
          })),
          200,
        );
      }
      if (url.startsWith('https://pan.quark.cn/account/info?fr=pc')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'data': {'nickname': '测试夸克VIP'}
          })),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final auth = QuarkAuthService.instance;
    final qr = await auth.startQrLogin(client: mockClient);
    expect(qr.token, 'qr_tok_123');
    expect(qr.qrUrl, contains('qr_tok_123'));

    final poll = await auth.pollQrLogin(qr, client: mockClient);
    expect(poll.status, QuarkQrPollStatus.confirmed);
    expect(auth.isLoggedIn, isTrue);
    expect(auth.account?.nickname, '测试夸克VIP');
    expect(auth.account?.isVip, isTrue);
  });

  test('QuarkDriveService expands share folder and resolves download stream URL',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('/1/clouddrive/member')) {
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.startsWith('https://pan.quark.cn/account/info')) {
        return http.Response(jsonEncode({'data': {'nickname': 'Quark'}}), 200);
      }
      if (url.contains('/share/sharepage/token')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {'stoken': 'share_tok_1'}
          }),
          200,
        );
      }
      if (url.contains('/share/sharepage/detail')) {
        final pdir = request.url.queryParameters['pdir_fid'];
        if (pdir == '0') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'list': [
                  {'fid': 'dir_1', 'file_name': '4K合集', 'dir': true, 'file_type': 0},
                ],
              },
            })),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {
                  'fid': 'vid_1',
                  'file_name': 'S01E01.2160p.mkv',
                  'dir': false,
                  'file_type': 1,
                  'share_fid_token': 'f_tok_1',
                },
              ],
            },
          })),
          200,
        );
      }
      if (url.contains('/file/sort')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {'fid': 'temp_dir_fid', 'file_name': 'BovaTemp', 'dir': true, 'file_type': 0},
              ],
            },
          })),
          200,
        );
      }
      if (url.contains('/share/sharepage/save')) {
        return http.Response(
          jsonEncode({'code': 0, 'data': {'task_id': 'task_1'}}),
          200,
        );
      }
      if (url.contains('/1/clouddrive/task')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'status': 2,
              'save_as': {
                'save_as_top_fids': ['saved_vid_1'],
              },
            },
          }),
          200,
        );
      }
      if (url.contains('/1/clouddrive/file/download')) {
        expect(request.headers['User-Agent'], contains('quark-cloud-drive/'));
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': [
              {'download_url': 'https://dl.quark.cn/video/4k.mkv?auth=ok'},
            ],
          }),
          200,
          headers: {
            'set-cookie': '__puus=refreshed_puus_999; Path=/; HttpOnly',
          },
        );
      }
      return http.Response('not found', 404);
    });

    await QuarkAuthService.instance.validateAndSaveCookie(
      '__pus=abc; __puus=def',
      client: mockClient,
    );

    final client = ContentSourceClient(client: mockClient);
    const item = ContentItem(
      id: 'wogg_1',
      title: '玩偶测试剧',
      sourceId: 'js_wogg',
      sourceName: '玩偶4K',
      sourceType: ContentSourceType.js,
      playLines: [
        ContentPlayLine(
          id: 'quark',
          name: '夸克网盘 4K',
          episodes: [
            ContentEpisode(
              title: '夸克网盘资源',
              url: 'https://pan.quark.cn/s/share123?pwd=8888',
            ),
          ],
        ),
      ],
    );

    const src = ContentSource(
      id: 'js_wogg',
      name: '玩偶4K',
      type: ContentSourceType.js,
      url: 'https://www.wogg.net',
    );
    final expanded = await client.fetchDetail(src, item);
    expect(expanded.playLines.single.episodes.single.title, 'S01E01.2160p.mkv');
    expect(expanded.playLines.single.episodes.single.url, startsWith('quarkShare:'));

    final stream = await client.resolvePlayableUrl(
      src,
      expanded,
      expanded.playLines.single.episodes.single,
    );
    expect(stream.url, 'https://dl.quark.cn/video/4k.mkv?auth=ok');
    expect(stream.headers['Cookie'], contains('__pus=abc'));
    expect(stream.headers['Cookie'], contains('__puus=refreshed_puus_999'));
    expect(stream.headers['User-Agent'], contains('quark-cloud-drive/'));
  });

  testWidgets('SettingsPage renders 夸克网盘 tab with login and 玩偶4K integration',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          ChangeNotifierProvider(
            create: (_) => auth_provider.AuthProvider(
              AuthService(_StubAuthRepo()),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          locale: Locale('zh'),
          home: SettingsPage(initialTabIndex: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('夸克网盘（未登录）'), findsOneWidget);
    expect(find.text('UC网盘（免配置 · 免登录直连）'), findsOneWidget);
    expect(find.text('123云盘（免配置 · 免登录直连）'), findsOneWidget);
    expect(find.text('扫码 / Cookie 登录'), findsOneWidget);
    expect(find.text('玩偶4K JS 联动插件'), findsOneWidget);
  });

  test('ContentSourceClient expands UC and 123pan share lines and resolves streams WITHOUT login',
      () async {
    var ucTokenSeq = 0;
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      // UC guest share page (UDRIVE_TRANSFER_SESS) + guest file/download (__pugs)
      if (url.startsWith('https://drive.uc.cn/s/')) {
        return http.Response(
          '<html></html>',
          200,
          headers: {
            'set-cookie': 'UDRIVE_TRANSFER_SESS=guest_sess_abc; Path=/; HttpOnly',
          },
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/token')) {
        ucTokenSeq++;
        return http.Response(
          jsonEncode({'code': 0, 'data': {'stoken': 'uc_tok_$ucTokenSeq+/'}}),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/detail')) {
        final st = request.url.queryParameters['stoken'] ?? '';
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {
                  'fid': 'uc_vid_1',
                  'file_name': 'S01E01.UC.2160p.mkv',
                  'dir': false,
                  'file_type': 1,
                  'share_fid_token': 'bound_to_$st',
                },
                {
                  'fid': 'uc_vid_2',
                  'file_name': 'S01E02.UC.2160p.mkv',
                  'dir': false,
                  'file_type': 1,
                  'share_fid_token': 'bound2_to_$st',
                },
              ],
            },
          })),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/download')) {
        final reqBody = jsonDecode(request.body) as Map<String, dynamic>;
        expect(reqBody['pwd_id'], 'ucshare999');
        final st = reqBody['stoken'] as String;
        final ft = (reqBody['fids_token'] as List).first as String;
        // 模拟真实 UC 线上行为：若 stoken 被重新生成而未匹配对应的 share_fid_token，返回 403 code=41020！
        if (ft != 'bound_to_$st') {
          return http.Response(
            jsonEncode({'status': 403, 'code': 41020, 'message': 'token校验异常'}),
            403,
          );
        }
        expect(request.headers['Cookie'], contains('UDRIVE_TRANSFER_SESS=guest_sess_abc'));
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': [
              {'download_url': 'https://dl-uf-zb.pds.uc.cn/video/uc_4k.mkv?sign=1'},
            ],
          }),
          200,
          headers: {
            'set-cookie': '__pugs=guest_pugs_sig_999; Domain=uc.cn; Path=/',
          },
        );
      }

      // 123pan live production API endpoints (api.123278.com/api/...)
      if (url.contains('api.123278.com/api/share/get')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'InfoList': [
                {
                  'FileId': 9001,
                  'FileName': 'S01E01.123.2160p.mp4',
                  'Type': 0,
                  'Size': 2147483648,
                  'S3KeyFlag': 's3_flag_abc',
                  'Etag': 'etag_xyz',
                },
              ],
            },
          })),
          200,
        );
      }
      if (url.contains('api.123278.com/api/share/download/info')) {
        final redirectTarget = base64Url.encode(
          utf8.encode('https://cdn.123pan.cn/stream/4k.mp4?token=direct'),
        );
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'DownloadURL':
                  'https://dispatch.123pan.com/download?params=$redirectTarget',
            },
          }),
          200,
        );
      }

      return http.Response('not found', 404);
    });

    // 确保 UC 与 123 均处于未登录状态（零配置免登！）
    expect(UcAuthService.instance.isLoggedIn, isFalse);
    expect(Pan123AuthService.instance.isLoggedIn, isFalse);

    final client = ContentSourceClient(client: mockClient);
    const item = ContentItem(
      id: 'wogg_multi',
      title: '好女儿',
      sourceId: 'js_wogg',
      sourceName: '玩偶4K',
      sourceType: ContentSourceType.js,
      playLines: [
        ContentPlayLine(
          id: 'uc',
          name: 'UC网盘 4K',
          episodes: [
            ContentEpisode(
              title: 'UC网盘资源',
              url: 'https://drive.uc.cn/s/ucshare999?public=1',
            ),
          ],
        ),
        ContentPlayLine(
          id: 'pan123',
          name: '123云盘 4K',
          episodes: [
            ContentEpisode(
              title: '123云盘资源',
              url: 'https://www.123684.com/s/ABCD-EFGH?pwd=1234',
            ),
          ],
        ),
      ],
    );
    const src = ContentSource(
      id: 'js_wogg',
      name: '玩偶4K',
      type: ContentSourceType.js,
      url: 'https://woggpan.888484.xyz',
    );

    final expanded = await client.fetchDetail(src, item);
    expect(expanded.playLines[0].episodes.length, 2);
    expect(expanded.playLines[0].episodes[0].title, 'S01E01.UC.2160p.mkv');
    expect(expanded.playLines[0].episodes[0].url, startsWith('ucShare:'));

    expect(expanded.playLines[1].episodes.length, 1);
    expect(expanded.playLines[1].episodes[0].title, 'S01E01.123.2160p.mp4');
    expect(expanded.playLines[1].episodes[0].url, startsWith('pan123Share:'));

    final ucStream = await client.resolvePlayableUrl(
      src,
      expanded,
      expanded.playLines[0].episodes[0],
    );
    expect(ucStream.url, 'https://dl-uf-zb.pds.uc.cn/video/uc_4k.mkv?sign=1');
    expect(ucStream.headers['Cookie'], contains('UDRIVE_TRANSFER_SESS=guest_sess_abc'));
    expect(ucStream.headers['Cookie'], contains('__pugs=guest_pugs_sig_999'));

    final pan123Stream = await client.resolvePlayableUrl(
      src,
      expanded,
      expanded.playLines[1].episodes[0],
    );
    expect(
      pan123Stream.url,
      'https://cdn.123pan.cn/stream/4k.mp4?token=direct',
    );
  });

  test('PlaybackRouter.inferFromNameAndUrl routes 4K DV/HDR MP4 to native AVPlayer and MKV to MDK',
      () {
    final mp4Profile = PlaybackRouter.inferFromNameAndUrl(
      'Murder.in.Galicia.2026.S01E01.Before.Dawn.2160p.NF.WEB-DL.DDP5.1.Atmos.DV.H.265.mp4',
      'http://127.0.0.1:9999/quark/1/video.mp4',
    );
    expect(mp4Profile.container, MediaContainer.mp4);
    expect(mp4Profile.videoCodec, 'hevc');
    expect(mp4Profile.audioCodec, 'eac3');
    expect(mp4Profile.width, 3840);
    expect(mp4Profile.height, 2160);
    final mp4Route = PlaybackRouter.decide(
      'http://127.0.0.1:9999/quark/1/video.mp4',
      profile: mp4Profile,
      platform: 'macos',
      nativeAvailable: true,
      rustDecider: (_) => null,
    );
    expect(mp4Route.route, PlaybackRoute.native);

    final mkvProfile = PlaybackRouter.inferFromNameAndUrl(
      'Murder.in.Galicia.2026.S01E01.Before.Dawn.2160p.NF.WEB-DL.DDP5.1.Atmos.DV.H.265.mkv',
      'http://127.0.0.1:9999/quark/1/video.mkv',
    );
    expect(mkvProfile.container, MediaContainer.mkv);
    final mkvRoute = PlaybackRouter.decide(
      'http://127.0.0.1:9999/quark/1/video.mkv',
      profile: mkvProfile,
      platform: 'macos',
      nativeAvailable: true,
      rustDecider: (_) => null,
    );
    expect(mkvRoute.route, PlaybackRoute.fallback);
  });

  test('QuarkProxyServer serves multi-chunk HTTP Range requests and refreshes on 412',
      () async {
    const totalBytes = 4500000; // > 2 chunks (2 MB * 2 + tail)
    final payload = Uint8List.fromList(
      List.generate(totalBytes, (i) => i % 251),
    );
    var refreshed = false;
    await HttpOverrides.runZoned(
      () async {
        final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        upstream.listen((req) async {
          final token = req.headers.value('x-test-token');
          if (token == 'expired') {
            req.response.statusCode = 412;
            await req.response.close();
            return;
          }
          final range = req.headers.value(HttpHeaders.rangeHeader) ??
              'bytes=0-${totalBytes - 1}';
          final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
          final start = int.parse(m.group(1)!);
          final end =
              m.group(2)!.isEmpty ? totalBytes - 1 : int.parse(m.group(2)!);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$totalBytes',
          );
          req.response.contentLength = end - start + 1;
          req.response.add(Uint8List.sublistView(payload, start, end + 1));
          await req.response.close();
        });

        try {
          final upstreamUrl = 'http://127.0.0.1:${upstream.port}/file.mkv';
          final proxyUrl = await QuarkProxyServer.instance.registerStream(
            QuarkStreamTarget(
              url: upstreamUrl,
              headers: const {'x-test-token': 'ok'},
              fileName: 'Murder.in.Galicia.2026.2160p.DV.H.265.mkv',
              onRefresh: () async {
                refreshed = true;
                return QuarkStreamTarget(
                  url: upstreamUrl,
                  headers: const {'x-test-token': 'ok'},
                  fileName: 'Murder.in.Galicia.2026.2160p.DV.H.265.mkv',
                );
              },
            ),
          );
          expect(proxyUrl, startsWith('http://127.0.0.1:'));

          // Request across chunk boundary (1.5 MB to 3.5 MB)
          final resp = await http.get(
            Uri.parse(proxyUrl),
            headers: {'Range': 'bytes=1500000-3499999'},
          );
          expect(resp.statusCode, 206);
          expect(resp.bodyBytes.length, 2000000);
          expect(
            resp.bodyBytes,
            equals(Uint8List.sublistView(payload, 1500000, 3500000)),
          );

          // Jump-seek across multiple chunks (0-1 KB then 4.2 MB-4.5 MB)
          final jumpHead = await http.get(
            Uri.parse(proxyUrl),
            headers: {'Range': 'bytes=0-1023'},
          );
          expect(jumpHead.statusCode, 206);
          expect(
            jumpHead.bodyBytes,
            equals(Uint8List.sublistView(payload, 0, 1024)),
          );
          final jumpTail = await http.get(
            Uri.parse(proxyUrl),
            headers: {'Range': 'bytes=4200000-4499999'},
          );
          expect(jumpTail.statusCode, 206);
          expect(
            jumpTail.bodyBytes,
            equals(Uint8List.sublistView(payload, 4200000, 4500000)),
          );

          // Register expired stream and verify auto-refresh recovers from 412
          final expiredProxyUrl =
              await QuarkProxyServer.instance.registerStream(
            QuarkStreamTarget(
              url: upstreamUrl,
              headers: const {'x-test-token': 'expired'},
              fileName: 'test.mp4',
              onRefresh: () async {
                refreshed = true;
                return QuarkStreamTarget(
                  url: upstreamUrl,
                  headers: const {'x-test-token': 'ok'},
                  fileName: 'test.mp4',
                );
              },
            ),
          );
          final resp2 = await http.get(
            Uri.parse(expiredProxyUrl),
            headers: {'Range': 'bytes=0-1023'},
          );
          expect(refreshed, isTrue);
          expect(resp2.statusCode, 206);
          expect(
            resp2.bodyBytes,
            equals(Uint8List.sublistView(payload, 0, 1024)),
          );
        } finally {
          await QuarkProxyServer.instance.stop();
          await upstream.close(force: true);
        }
      },
      createHttpClient: (ctx) => _RealHttpOverrides().createHttpClient(ctx),
    );
  });

  test(
      'QuarkDriveService auto-cleans BovaTemp and purges matching recycle entries on capacity limit then retries save',
      () async {
    var saveCalls = 0;
    var deleteCalled = false;
    List<dynamic>? purgedRecordIds;

    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('/1/clouddrive/member')) {
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.startsWith('https://pan.quark.cn/account/info')) {
        return http.Response(jsonEncode({'data': {'nickname': 'Quark'}}), 200);
      }
      if (url.contains('/file/sort')) {
        final pdir = request.url.queryParameters['pdir_fid'];
        if (pdir == '0') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'code': 0,
              'data': {
                'list': [
                  {'fid': 'temp_dir_fid', 'file_name': 'BovaTemp', 'dir': true, 'file_type': 0},
                ],
              },
            })),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': deleteCalled
                  ? const []
                  : [
                      {'fid': 'old_cached_fid_1', 'file_name': 'OldMovie.4K.mkv', 'dir': false, 'file_type': 1},
                    ],
            },
          })),
          200,
        );
      }
      if (url.contains('/share/sharepage/save')) {
        saveCalls++;
        if (saveCalls == 1) {
          return http.Response(
            jsonEncode({'code': 41008, 'status': 400, 'message': 'capacity limit[{0}]'}),
            200,
          );
        }
        return http.Response(
          jsonEncode({'code': 0, 'data': {'task_id': 'save_task_2'}}),
          200,
        );
      }
      if (url.contains('/file/delete')) {
        deleteCalled = true;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['filelist'], contains('old_cached_fid_1'));
        return http.Response(
          jsonEncode({'code': 0, 'data': {'task_id': 'del_task_1'}}),
          200,
        );
      }
      if (url.contains('/file/recycle/list')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {'fid': 'old_cached_fid_1', 'record_id': 'rec_temp_1'},
                {'fid': 'user_personal_fid', 'record_id': 'rec_personal_keep'},
              ],
            },
          }),
          200,
        );
      }
      if (url.contains('/file/recycle/remove')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['select_mode'], 2);
        purgedRecordIds = body['record_list'] as List<dynamic>;
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.contains('/1/clouddrive/task')) {
        final taskId = request.url.queryParameters['task_id'];
        if (taskId == 'del_task_1') {
          return http.Response(jsonEncode({'code': 0, 'data': {'status': 2}}), 200);
        }
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'status': 2,
              'save_as': {
                'save_as_top_fids': ['new_saved_fid'],
              },
            },
          }),
          200,
        );
      }
      if (url.contains('/1/clouddrive/file/download')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': [
              {'download_url': 'https://dl.quark.cn/video/recovered.mkv'},
            ],
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    await QuarkAuthService.instance.validateAndSaveCookie(
      '__pus=abc; __puus=def',
      client: mockClient,
    );
    final drive = QuarkDriveService(client: mockClient, useAcceleratorProxy: false);
    final stream = await drive.resolvePlayUrlForShareToken(
      'quarkShare:pwd1|stok1|fid1|ftok1',
      fileName: 'Soulm8te.2026.1080p.mkv',
    );

    expect(saveCalls, 2);
    expect(deleteCalled, isTrue);
    expect(purgedRecordIds, equals(['rec_temp_1']));
    expect(stream.url, 'https://dl.quark.cn/video/recovered.mkv');
  });

  test('QuarkDriveService reports clear Chinese message when still over capacity after cleanup',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('/1/clouddrive/member')) {
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.startsWith('https://pan.quark.cn/account/info')) {
        return http.Response(jsonEncode({'data': {'nickname': 'Quark'}}), 200);
      }
      if (url.contains('/file/sort')) {
        final pdir = request.url.queryParameters['pdir_fid'];
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': pdir == '0'
                  ? [
                      {'fid': 'temp_dir_fid', 'file_name': 'BovaTemp', 'dir': true, 'file_type': 0},
                    ]
                  : const [],
            },
          })),
          200,
        );
      }
      if (url.contains('/share/sharepage/save')) {
        return http.Response(
          jsonEncode({'code': 41008, 'status': 400, 'message': 'capacity limit[{0}]'}),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    await QuarkAuthService.instance.validateAndSaveCookie(
      '__pus=abc; __puus=def',
      client: mockClient,
    );
    final drive = QuarkDriveService(client: mockClient, useAcceleratorProxy: false);

    await expectLater(
      drive.resolvePlayUrlForShareToken(
        'quarkShare:pwd1|stok1|fid1|ftok1',
        fileName: 'Huge4K.mkv',
      ),
      throwsA(
        isA<QuarkDriveException>().having(
          (e) => e.message,
          'message',
          contains('夸克网盘空间不足'),
        ),
      ),
    );
  });

  test(
      'ContentSourceClient supplements missing UC/123 lines from mipan and prunes expired shares',
      () async {
    expect(
      Pan123Service.extractShareRef('https://www.123865.com/s/AbCd-1234.html?提取码:9x8y')
          ?.pwdId,
      'AbCd-1234',
    );
    expect(
      Pan123Service.extractShareRef('https://www.123865.com/s/AbCd-1234.html?提取码:9x8y')
          ?.passcode,
      '9x8y',
    );
    expect(
      Pan123Service.extractShareRef('https://1239999.vip/s/XyZ-99?pwd=abcd')
          ?.pwdId,
      'XyZ-99',
    );

    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url == 'https://www.mipan.so/api/token') {
        return http.Response(jsonEncode({'token': 'mp_tok', 'ttl': 3600}), 200);
      }
      if (url == 'https://www.mipan.so/api/search') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['kw'], '灵魂伴侣');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'merged_by_type': {
                'uc': [
                  {'url': 'https://drive.uc.cn/s/ucdead111', 'note': '失效UC'},
                  {'url': 'https://drive.uc.cn/s/ucgood222', 'note': '有效UC 4K'},
                ],
                '123': [
                  {'url': 'https://123865.com/s/p123exp', 'note': '过期123'},
                  {'url': 'https://123684.com/s/p123ok?提取码:JZMM', 'note': '有效123 4K'},
                ],
              },
            },
          })),
          200,
        );
      }
      // Quark share expansion
      if (url.contains('drive-pc.quark.cn/1/clouddrive/share/sharepage/token')) {
        return http.Response(jsonEncode({'code': 0, 'data': {'stoken': 'qst'}}), 200);
      }
      if (url.contains('drive-pc.quark.cn/1/clouddrive/share/sharepage/detail')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {'fid': 'qf1', 'file_name': 'Soulm8te.Quark.mkv', 'dir': false, 'file_type': 1, 'share_fid_token': 'qt1'},
              ],
            },
          })),
          200,
        );
      }
      // UC share expansion: ucdead111 -> 41011 expired, ucgood222 -> valid
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/token')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['pwd_id'] == 'ucdead111') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'status': 404, 'code': 41011, 'message': '分享地址已失效'})),
            200,
          );
        }
        return http.Response(jsonEncode({'code': 0, 'data': {'stoken': 'ucst'}}), 200);
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/detail')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {'fid': 'uf1', 'file_name': 'Soulm8te.UC.4K.mkv', 'dir': false, 'file_type': 1, 'share_fid_token': 'ut1'},
              ],
            },
          })),
          200,
        );
      }
      // 123 share expansion: p123exp -> Expired=true, p123ok -> valid
      if (url.contains('/share/get')) {
        final key = request.url.queryParameters['shareKey'];
        if (key == 'p123exp') {
          return http.Response(
            jsonEncode({'code': 0, 'data': {'Expired': true, 'InfoList': []}}),
            200,
          );
        }
        expect(request.url.queryParameters['SharePwd'], 'JZMM');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'Expired': false,
              'InfoList': [
                {
                  'FileId': 1001,
                  'FileName': 'Soulm8te.123.4K.mkv',
                  'Type': 0,
                  'Size': 1024000,
                  'S3KeyFlag': 's3k',
                  'Etag': 'et1',
                },
              ],
            },
          })),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final client = ContentSourceClient(
      client: mockClient,
      enableMipanSupplement: true,
    );
    const source = ContentSource(
      id: 'js_builtin_labi_4k',
      name: '蜡笔4K',
      type: ContentSourceType.js,
      url: 'https://www.fmcf.fun',
    );
    const item = ContentItem(
      id: 'labi_1',
      title: '灵魂伴侣（臻彩）',
      sourceId: 'js_builtin_labi_4k',
      sourceName: '蜡笔4K',
      sourceType: ContentSourceType.js,
      playLines: [
        ContentPlayLine(
          id: 'quark',
          name: '夸克网盘 4K',
          episodes: [
            ContentEpisode(title: '夸克资源', url: 'https://pan.quark.cn/s/qok123'),
          ],
        ),
      ],
    );

    final detailed = await client.fetchDetail(source, item);
    expect(detailed.playLines.length, 3);
    expect(detailed.playLines.map((l) => l.id).toList(), ['quark', 'uc', 'pan123']);
    // Expired UC & 123 shares must be pruned, leaving only expanded valid episodes
    final ucLine = detailed.playLines.firstWhere((l) => l.id == 'uc');
    expect(ucLine.episodes.length, 1);
    expect(ucLine.episodes.first.title, 'Soulm8te.UC.4K.mkv');
    expect(ucLine.episodes.first.url, startsWith('ucShare:'));

    final pan123Line = detailed.playLines.firstWhere((l) => l.id == 'pan123');
    expect(pan123Line.episodes.length, 1);
    expect(pan123Line.episodes.first.title, 'Soulm8te.123.4K.mkv');
    expect(pan123Line.episodes.first.url, startsWith('pan123Share:'));
  });

  test('Builtin pan plugins include .module-search-item and cross-site search fallback',
      () {
    for (final spec in builtinPanPlugins) {
      expect(spec.script, contains('.module-search-item'));
      expect(spec.script, isNot(contains('new URL(')));
      expect(spec.script, isNot(contains('Promise.allSettled')));
    }
    expect(woggBuiltinWeBoxJs, contains('normalizeSiteBase'));
    expect(mipanBuiltinWeBoxJs, contains('searchAllPanSites'));
    expect(ucDedicatedBuiltinWeBoxJs, contains('searchAllPanSites'));
    expect(pan123DedicatedBuiltinWeBoxJs, contains('searchAllPanSites'));
  });

  test(
      'UcDriveService throws UcAuthRequiredException instead of returning WebP preview_url when guest download returns 31001',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.startsWith('https://drive.uc.cn/s/')) {
        return http.Response('<html></html>', 200);
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/download')) {
        return http.Response(
          jsonEncode({
            'status': 401,
            'code': 31001,
            'message': 'require login [pc web guest only allows single image]',
          }),
          401,
        );
      }
      if (url.contains('video_preview')) {
        fail('Must not fall back to video_preview WebP thumbnail');
      }
      return http.Response('not found', 404);
    });

    final ucDrive = UcDriveService(client: mockClient, useAcceleratorProxy: false);
    await expectLater(
      ucDrive.resolvePlayUrlForShareToken(
        'ucShare:pwd1|stok1|fid1|ftok1',
        fileName: 'The.Lowdown.S02E01.mp4',
      ),
      throwsA(isA<UcAuthRequiredException>()),
    );
  });

  test(
      'UcDriveService uses logged-in save-to-temp path directly when UcAuthService is logged in',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('pc-api.uc.cn/1/clouddrive/member')) {
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.contains('drive.uc.cn/account/info')) {
        return http.Response(jsonEncode({'data': {'nickname': 'UC用户'}}), 200);
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/sort')) {
        final pdir = request.url.queryParameters['pdir_fid'];
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': pdir == '0'
                  ? [
                      {'fid': 'uc_temp_dir', 'file_name': 'BovaTemp', 'dir': true, 'file_type': 0},
                    ]
                  : const [],
            },
          })),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/save')) {
        return http.Response(
          jsonEncode({'code': 0, 'data': {'task_id': 'uc_save_task'}}),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/task')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'status': 2,
              'save_as': {
                'save_as_top_fids': ['uc_saved_fid_1'],
              },
            },
          }),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/download')) {
        expect(request.headers['Cookie'], contains('__pus=uc_cookie'));
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': [
              {'download_url': 'https://dl.uc.cn/full/S02E01.mp4'},
            ],
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    await UcAuthService.instance.validateAndSaveCookie(
      '__pus=uc_cookie; __puus=uc_puus',
      client: mockClient,
    );
    final ucDrive = UcDriveService(client: mockClient, useAcceleratorProxy: false);
    final stream = await ucDrive.resolvePlayUrlForShareToken(
      'ucShare:pwd1|stok1|fid1|ftok1',
      fileName: 'The.Lowdown.S02E01.mp4',
    );
    expect(stream.url, 'https://dl.uc.cn/full/S02E01.mp4');
  });

  test(
      'UcAuthService.validateAndSaveCookie merges __puus Set-Cookie from member/sort endpoints',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('pc-api.uc.cn/1/clouddrive/member')) {
        return http.Response(
          jsonEncode({'code': 0, 'data': {'member_type': 'NORMAL'}}),
          200,
          headers: {
            'set-cookie':
                '__puus=fresh_puus_token; Expires=Fri, 27 Nov 2026 15:00:00 GMT; Path=/; Domain=.uc.cn; HttpOnly',
          },
        );
      }
      if (url.contains('drive.uc.cn/account/info')) {
        return http.Response(
          jsonEncode({'data': {'nickname': 'UC测试用户'}}),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    await UcAuthService.instance.validateAndSaveCookie(
      '__pus=only_pus_cookie',
      client: mockClient,
    );
    expect(UcAuthService.instance.cookie, contains('__pus=only_pus_cookie'));
    expect(UcAuthService.instance.cookie, contains('__puus=fresh_puus_token'));
  });

  test(
      'UcDriveService forwards pdirFid, refreshes stale stoken on save failure, and falls back from 403 download_url to playable v2/play stream',
      () async {
    var saveCalls = 0;
    final savedPdirFids = <String>[];

    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('pc-api.uc.cn/1/clouddrive/member')) {
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.contains('drive.uc.cn/account/info')) {
        return http.Response(jsonEncode({'data': {'nickname': 'UC用户'}}), 200);
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/sort')) {
        final pdir = request.url.queryParameters['pdir_fid'];
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': pdir == '0'
                  ? [
                      {'fid': 'uc_temp_dir', 'file_name': 'BovaTemp', 'dir': true, 'file_type': 0},
                    ]
                  : const [],
            },
          })),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/token')) {
        return http.Response(
          jsonEncode({'code': 0, 'data': {'stoken': 'fresh_stoken_2'}}),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/detail')) {
        expect(request.url.queryParameters['pdir_fid'], 'sub_dir_99');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 0,
            'data': {
              'list': [
                {
                  'fid': 'ep1_fid',
                  'file_name': 'S02E01.mp4',
                  'dir': false,
                  'file_type': 1,
                  'size': 2000000000,
                  'share_fid_token': 'fresh_fid_tok_2',
                },
              ],
            },
          })),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/share/sharepage/save')) {
        saveCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        savedPdirFids.add(body['pdir_fid'].toString());
        if (saveCalls == 1) {
          return http.Response(
            jsonEncode({'code': 41020, 'status': 403, 'message': 'stoken expired'}),
            200,
          );
        }
        expect(body['stoken'], 'fresh_stoken_2');
        expect(body['fid_token_list'], ['fresh_fid_tok_2']);
        return http.Response(
          jsonEncode({'code': 0, 'data': {'task_id': 'save_task_ok'}}),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/task')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'status': 2,
              'save_as': {
                'save_as_top_fids': ['saved_uc_fid_2'],
              },
            },
          }),
          200,
        );
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/download')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': [
              {'download_url': 'https://cdn.uc.cn/blocked_403.mp4'},
            ],
          }),
          200,
        );
      }
      if (url == 'https://cdn.uc.cn/blocked_403.mp4') {
        return http.Response('AccessDenied', 403);
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/v2/play')) {
        return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'video_list': [
                {
                  'resolution': 'high',
                  'video_info': {'url': 'https://hls.uc.cn/1080p.m3u8'},
                },
                {
                  'resolution': '4k',
                  'video_info': {'url': 'https://hls.uc.cn/4k_vip_only.m3u8'},
                },
              ],
            },
          }),
          200,
        );
      }
      if (url == 'https://hls.uc.cn/4k_vip_only.m3u8') {
        return http.Response('VIP Required', 403);
      }
      if (url == 'https://hls.uc.cn/1080p.m3u8') {
        return http.Response(
          '#EXTM3U\n#EXT-X-VERSION:3\n',
          200,
          headers: {'content-type': 'application/vnd.apple.mpegurl'},
        );
      }
      return http.Response('not found', 404);
    });

    await UcAuthService.instance.validateAndSaveCookie(
      '__pus=uc_cookie; __puus=uc_puus',
      client: mockClient,
    );
    final ucDrive = UcDriveService(
      client: mockClient,
      useAcceleratorProxy: false,
      verifyStreamHeaders: true,
    );
    final stream = await ucDrive.resolvePlayUrlForShareToken(
      'ucShare:pwd1|stale_stok|ep1_fid|${Uri.encodeComponent('stale_ftok@@sub_dir_99')}',
      fileName: 'S02E01.mp4',
    );

    expect(saveCalls, 2);
    expect(savedPdirFids, ['sub_dir_99', 'sub_dir_99']);
    expect(stream.url, 'https://hls.uc.cn/1080p.m3u8');
  });

  test(
      'UcDriveService throws UcAuthRequiredException when saved cookie expires with code 31001',
      () async {
    final mockClient = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('pc-api.uc.cn/1/clouddrive/member')) {
        return http.Response(jsonEncode({'code': 0, 'data': {}}), 200);
      }
      if (url.contains('drive.uc.cn/account/info')) {
        return http.Response(jsonEncode({'data': {'nickname': 'UC用户'}}), 200);
      }
      if (url.contains('pc-api.uc.cn/1/clouddrive/file/sort')) {
        return http.Response(
          jsonEncode({'code': 31001, 'status': 401, 'message': 'require login'}),
          401,
        );
      }
      return http.Response('not found', 404);
    });

    await UcAuthService.instance.validateAndSaveCookie(
      '__pus=expired_uc; __puus=expired_puus',
      client: mockClient,
    );
    final ucDrive = UcDriveService(client: mockClient, useAcceleratorProxy: false);
    await expectLater(
      ucDrive.resolvePlayUrlForShareToken(
        'ucShare:pwd1|stok1|fid1|ftok1',
        fileName: 'S02E01.mp4',
      ),
      throwsA(isA<UcAuthRequiredException>()),
    );
  });
}
