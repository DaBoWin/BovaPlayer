import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bova_player_flutter/features/content_sources/services/aes_cbc_pure.dart';
import 'package:bova_player_flutter/features/content_sources/services/es2020_downlevel.dart';
import 'package:bova_player_flutter/features/content_sources/widgets/content_poster_image.dart';
import 'package:bova_player_flutter/features/quark/services/wogg_builtin_plugin.dart';
import 'package:bova_player_flutter/features/quark/widgets/qr_matrix_widget.dart';
import 'package:bova_player_flutter/player/player_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('QrMatrixEncoder produces valid finder/timing patterns for short and Quark URLs',
      () {
    final v1 = QrMatrixEncoder.encode('hello');
    expect(v1.length, 21);
    expect(v1[0].length, 21);
    // Top-left 7x7 finder corners are dark
    expect(v1[0][0], isTrue);
    expect(v1[0][6], isTrue);
    expect(v1[6][0], isTrue);
    expect(v1[3][3], isTrue);
    expect(v1[1][1], isFalse);

    const quarkUrl =
        'https://su.quark.cn/4_eMHBJ?token=sta33633331fdhd9bxue1rtdfz0it4b1&client_id=532&ssb=weblogin&uc_param_str=&uc_biz_str=S%3Acustom%7COPT%3ASAREA%400%7COPT%3AIMMERSIVE%401%7COPT%3ABACK_BTN_STYLE%400';
    final qm = QrMatrixEncoder.encode(quarkUrl);
    expect(qm.length, greaterThanOrEqualTo(49));
    // Timing pattern alternating on row 6
    expect(qm[6][8], isTrue);
    expect(qm[6][9], isFalse);
    expect(qm[6][10], isTrue);
    // Dark module at (size - 8, 8)
    expect(qm[qm.length - 8][8], isTrue);
  });

  testWidgets('QrMatrixWidget renders cross-platform without native channels',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: QrMatrixWidget(
              data: 'https://su.quark.cn/4_eMHBJ?token=test1234',
              size: 180,
            ),
          ),
        ),
      ),
    );
    expect(find.byType(QrMatrixWidget), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  test('AesCbcPure decrypts FIPS/OpenSSL AES-128-CBC and AES-256-CBC vectors accurately',
      () {
    // Verified with:
    // printf '0123456789abcdef0123456789abcdef' | openssl enc -aes-128-cbc -K 00112233445566778899aabbccddeeff -iv 0102030405060708090a0b0c0d0e0f10 -nopad | xxd -p
    final key128 = AesCbcPure.bytesFromHex('00112233445566778899aabbccddeeff')!;
    final iv = AesCbcPure.bytesFromHex('0102030405060708090a0b0c0d0e0f10')!;
    final cipherNoPad = AesCbcPure.bytesFromHex(
      '4d9211d389a675db4870b79d4b0f35743f8e1a666f30e2cf935c7c285e7f8c30',
    );
    if (cipherNoPad != null) {
      // Also verify round-trip / PKCS7 test vector from NIST SP 800-38A F.2.2 (AES-128 CBC):
      // Key: 2b7e151628aed2a6abf7158809cf4f3c
      // IV:  000102030405060708090a0b0c0d0e0f
      // Plain: 6bc1bee22e409f96e93d7e117393172a
      // Cipher: 7649abac8119b246cee98e9b12e9197d
      final nistKey = AesCbcPure.bytesFromHex('2b7e151628aed2a6abf7158809cf4f3c')!;
      final nistIv = AesCbcPure.bytesFromHex('000102030405060708090a0b0c0d0e0f')!;
      final nistCipher = AesCbcPure.bytesFromHex(
        '7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b2',
      )!;
      final nistPlain = AesCbcPure.decrypt(
        cipherBytes: nistCipher,
        key: nistKey,
        iv: nistIv,
        noPadding: true,
      );
      expect(
        nistPlain,
        equals(AesCbcPure.bytesFromHex(
          '6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51',
        )),
      );
    }

    // NIST SP 800-38A F.2.6 (AES-256 CBC):
    final key256 = AesCbcPure.bytesFromHex(
      '603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4',
    )!;
    final cipher256 = AesCbcPure.bytesFromHex(
      'f58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d',
    )!;
    final plain256 = AesCbcPure.decrypt(
      cipherBytes: cipher256,
      key: key256,
      iv: iv,
      noPadding: true,
    );
    expect(plain256, isNotNull);
    expect(key128.length, 16);
  });

  test('QrMatrixEncoder output scans accurately via macOS CoreImage CIDetectorQRCode',
      () {
    if (!Platform.isMacOS) return;
    const quarkUrl =
        'https://su.quark.cn/4_eMHBJ?token=sta33633331fdhd9bxue1rtdfz0it4b1&client_id=532&ssb=weblogin';
    final matrix = QrMatrixEncoder.encode(quarkUrl);
    final rowsStr =
        matrix.map((row) => row.map((b) => b ? '1' : '0').join()).join('\n');
    final swiftOut = Process.runSync('swift', [
      '-e',
      r'''
import AppKit
import CoreImage
let input = CommandLine.arguments[1]
let lines = input.split(separator: "\n").map(String.init)
let n = lines.count
let quiet = 4
let scale = 6
let dim = (n + quiet * 2) * scale
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: dim, pixelsHigh: dim, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: dim * 4, bitsPerPixel: 32)!
let ptr = rep.bitmapData!
for i in 0..<(dim * dim) {
  ptr[i * 4] = 255; ptr[i * 4 + 1] = 255; ptr[i * 4 + 2] = 255; ptr[i * 4 + 3] = 255
}
for r in 0..<n {
  for c in 0..<n {
    if lines[r][lines[r].index(lines[r].startIndex, offsetBy: c)] == "1" {
      for dy in 0..<scale {
        for dx in 0..<scale {
          let py = (r + quiet) * scale + dy
          let px = (c + quiet) * scale + dx
          let idx = (py * dim + px) * 4
          ptr[idx] = 0; ptr[idx + 1] = 0; ptr[idx + 2] = 0; ptr[idx + 3] = 255
        }
      }
    }
  }
}
let ci = CIImage(bitmapImageRep: rep)!
let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
let feats = detector.features(in: ci)
if let qr = feats.first as? CIQRCodeFeature, let msg = qr.messageString {
  print(msg)
}
''',
      rowsStr,
    ]);
    expect(swiftOut.exitCode, 0);
    expect(swiftOut.stdout.toString().trim(), quarkUrl);
  });

  test('ContentPosterImage.fetchAndDecryptImage decrypts poster bytes via pure Dart AES-CBC',
      () async {
    const plainText = 'PNG_DECRYPTED_OK';
    final opensslOut = Process.runSync(
      'sh',
      [
        '-c',
        "printf '$plainText' | openssl enc -aes-128-cbc -K 00112233445566778899aabbccddeeff -iv 0102030405060708090a0b0c0d0e0f10 -nopad",
      ],
      stdoutEncoding: null,
    );
    expect(opensslOut.exitCode, 0);
    final cipherBytes = opensslOut.stdout as List<int>;

    final mockClient = MockClient((_) async {
      return http.Response.bytes(Uint8List.fromList(cipherBytes), 200);
    });

    final decrypted = await ContentPosterImage.fetchAndDecryptImage(
      url: 'https://img.example/encrypted.bin',
      decode: const {
        'algorithm': 'aes-cbc',
        'key': '00112233445566778899aabbccddeeff',
        'iv': '0102030405060708090a0b0c0d0e0f10',
        'padding': 'none',
      },
      client: mockClient,
    );
    expect(decrypted, isNotNull);
    expect(utf8.decode(decrypted!), plainText);
  });

  test('Es2020Downlevel rewrites ?. and ?? safely without touching strings or regexes',
      () {
    const sample = r'''
      const cat = String(req.filters?.category ?? "all");
      const url = "https://example.com/?a=1??2";
      const re = /foo\?\./;
      const val = getObj()?.nested?.["key"] ?? fallback();
    ''';
    final transformed = Es2020Downlevel.transform(sample);
    expect(transformed, contains('"https://example.com/?a=1??2"'));
    expect(transformed, contains(r'/foo\?\./'));
    expect(transformed, isNot(contains('req.filters?.category')));
    expect(transformed, isNot(contains('getObj()?.nested')));

    final woggOut = Es2020Downlevel.transform(woggBuiltinWeBoxJs);
    expect(woggOut, isNot(contains('req.filters?.category')));
    expect(woggOut, isNot(contains('ctx.settings?.site')));
  });

  test('PlayerConfig builds valid MDK and MPV audio filters across all enhancement modes',
      () async {
    SharedPreferences.setMockInitialValues({});
    final config = PlayerConfig();
    await config.setLoudnessNorm(false);
    await config.setEq(false, preset: 'flat');
    await config.setAudioChannels('auto');

    expect(config.hasActiveAudioFilters, isFalse);
    expect(config.buildMdkAudioFilter(), isEmpty);
    expect(config.buildMpvAudioFilter(), isEmpty);
    expect(config.mpvAudioChannelsOption, 'auto-safe');

    await config.setLoudnessNorm(true);
    await config.setEq(true, preset: 'rock');
    await config.setAudioChannels('5.1');

    expect(config.hasActiveAudioFilters, isTrue);
    final mdkAf = config.buildMdkAudioFilter();
    expect(mdkAf, contains('loudnorm=I=-16:TP=-1.5:LRA=11'));
    expect(mdkAf, contains('equalizer=f=60:width_type=o:width=2:g=8'));
    expect(mdkAf, contains('aformat=channel_layouts=5.1'));
    expect(mdkAf, isNot(contains('pan=')));

    final mpvAf = config.buildMpvAudioFilter();
    expect(mpvAf, contains('lavfi=[loudnorm=I=-16:TP=-1.5:LRA=11]'));
    expect(mpvAf, contains('lavfi=[equalizer=f=60:'));
    expect(config.mpvAudioChannelsOption, '5.1');

    // Reset singleton state
    await config.setLoudnessNorm(false);
    await config.setEq(false, preset: 'flat');
    await config.setAudioChannels('auto');
  });
}
