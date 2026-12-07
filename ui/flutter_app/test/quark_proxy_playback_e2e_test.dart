import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bova_player_flutter/features/quark/services/quark_auth_service.dart';
import 'package:bova_player_flutter/features/quark/services/quark_drive_service.dart';
import 'package:bova_player_flutter/features/quark/services/quark_proxy_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await QuarkAuthService.instance.logout();
    await QuarkProxyServer.instance.stop();
  });

  test(
      'Quark VIP playback uses saved 2048KB/10 config and feeds player via parallel Ranges',
      () async {
    await HttpOverrides.runZoned(() async {
      const chunkBytes = 2048 * 1024;
      const concurrency = 10;
      const totalBytes = 32 * 1024 * 1024;
      const playbackBytes = chunkBytes * concurrency;
      final payload = Uint8List.fromList(
        List<int>.generate(totalBytes, (i) => i % 251),
      );
      final rangeLengths = <int>[];
      var activeRanges = 0;
      var maxActiveRanges = 0;

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        final range = request.headers.value(HttpHeaders.rangeHeader) ?? '';
        final match = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
        if (match == null) {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
          return;
        }
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        if (start >= totalBytes || end < start || end >= totalBytes) {
          request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          await request.response.close();
          return;
        }

        final length = end - start + 1;
        // Count only actual playback chunks; the proxy first probes bytes=0-0.
        if (length > 1) {
          rangeLengths.add(length);
          activeRanges++;
          if (activeRanges > maxActiveRanges) maxActiveRanges = activeRanges;
        }
        try {
          // Add latency so independent Range requests overlap measurably.
          if (length > 1)
            await Future<void>.delayed(const Duration(milliseconds: 100));
          request.response.statusCode = HttpStatus.partialContent;
          request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
          request.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$totalBytes',
          );
          request.response.contentLength = length;
          request.response.add(Uint8List.sublistView(payload, start, end + 1));
          await request.response.close();
        } finally {
          if (length > 1) activeRanges--;
        }
      });

      final authClient = MockClient((request) async {
        if (request.url.path.endsWith('/member')) {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {'member_type': 'VIP', 'total_capacity': 1 << 40},
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/account/info')) {
          return http.Response(
              jsonEncode({
                'data': {'nickname': 'test'}
              }),
              200);
        }
        return http.Response('{}', 404);
      });
      final apiClient = MockClient((request) async {
        if (request.url.path.endsWith('/file/download')) {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': [
                {'download_url': 'http://127.0.0.1:${upstream.port}/movie.mkv'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      try {
        final auth = QuarkAuthService.instance;
        final account = await auth.validateAndSaveCookie(
          'fixture_cookie=ok',
          client: authClient,
        );
        expect(account.isVip, isTrue);
        await auth.setAccelerationConfig(
          proxyEnabled: true,
          chunkSizeKb: 2048,
          concurrency: concurrency,
        );

        // Resolve the same authenticated Quark direct-download URL the app uses.
        final stream = await QuarkDriveService(
          authService: auth,
          client: apiClient,
          useAcceleratorProxy: true,
        ).resolvePlayUrlForMyFile('fixture-fid', fileName: 'movie.mkv');
        expect(stream.url, startsWith('http://127.0.0.1:'));
        expect(stream.url, contains('/quark/'));
        expect(stream.headers, isEmpty);

        // Simulate the media player's real HTTP Range read against the local proxy.
        final playerClient = HttpClient();
        try {
          final request = await playerClient.getUrl(Uri.parse(stream.url));
          request.headers.set(
            HttpHeaders.rangeHeader,
            'bytes=0-${playbackBytes - 1}',
          );
          final response =
              await request.close().timeout(const Duration(seconds: 20));
          final playedBytes = await response
              .fold<BytesBuilder>(
                  BytesBuilder(), (builder, bytes) => builder..add(bytes))
              .then((builder) => builder.takeBytes());

          expect(response.statusCode, HttpStatus.partialContent);
          expect(playedBytes.length, playbackBytes);
          expect(playedBytes,
              equals(Uint8List.sublistView(payload, 0, playbackBytes)));
          expect(rangeLengths, isNotEmpty);
          expect(rangeLengths.every((n) => n <= chunkBytes), isTrue);
          expect(rangeLengths.where((n) => n == chunkBytes).length,
              greaterThanOrEqualTo(concurrency));
          expect(maxActiveRanges, concurrency);
          // Log a concrete playback trace for the test output.
          // ignore: avoid_print
          print('PLAYBACK_TRACE config=${chunkBytes ~/ 1024}KB/$concurrency '
              'proxy=${Uri.parse(stream.url).path} '
              'upstreamRangeRequests=${rangeLengths.length} '
              'maxInFlight=$maxActiveRanges '
              'largestRange=${rangeLengths.reduce((a, b) => a > b ? a : b)} '
              'playerBytes=${playedBytes.length}');
        } finally {
          playerClient.close(force: true);
        }
      } finally {
        apiClient.close();
        authClient.close();
        await QuarkProxyServer.instance.stop();
        await upstream.close(force: true);
        await QuarkAuthService.instance.logout();
      }
    },
        createHttpClient: (context) =>
            _RealHttpOverrides().createHttpClient(context));
  });
}
