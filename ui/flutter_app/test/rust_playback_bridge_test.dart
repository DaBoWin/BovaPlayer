import 'dart:io';

import 'package:bova_player_flutter/player/rust_playback_bridge.dart';
import 'package:bova_player_flutter/player/subtitle_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('real Rust capability C ABI', () {
    test('loads rebuilt library and calls the actual exported symbol', () {
      expect(RustPlaybackBridge.isAvailable, isTrue,
          reason: RustPlaybackBridge.lastError);
      final result = RustPlaybackBridge.tryDecide({
        'url': 'http://127.0.0.1/media/opaque',
        'container': 'mp4',
        'video_codec': 'h264',
        'audio_codec': 'aac',
      });
      expect(result?['route'], 'native');
      expect(result?['metadata_complete'], isTrue);
    });

    test('known incompatible audio overrides optimistic unknown video', () {
      final result = RustPlaybackBridge.tryDecide({
        'url': 'https://example.invalid/movie.mp4',
        'audio_codec': 'truehd',
      });
      expect(result?['route'], 'fallback');
    });

    test('subtitle requirements and source protocol reach Rust policy', () {
      expect(RustPlaybackBridge.tryDecide({
        'url': '/tmp/movie.mp4',
        'requires_subtitle_rendering': true,
      })?['route'], 'fallback');
      expect(RustPlaybackBridge.tryDecide({
        'url': 'smb://HOST/share/movie.mp4',
      })?['route'], 'fallback');
    });

    test('UTF-8 profiles cross the ownership boundary repeatedly', () {
      for (var index = 0; index < 1000; index++) {
        final result = RustPlaybackBridge.tryDecide({
          'url': '/tmp/电影-$index.mp4',
          'video_codec': 'hevc',
          'audio_codec': 'aac',
        });
        expect(result?['route'], 'native');
      }
    });

    test('decodes GBK external SRT subtitle bytes via Rust encoding_rs FFI', () {
      // "你好世界" 的 GBK 编码字节: C4 E3 BA C3 CA C0 BD E7
      final gbkBytes = <int>[
        0x31, 0x0A, // "1\n"
        0x30, 0x30, 0x3A, 0x30, 0x30, 0x3A, 0x30, 0x31, 0x2C, 0x30, 0x30, 0x30,
        0x20, 0x2D, 0x2D, 0x3E, 0x20,
        0x30, 0x30, 0x3A, 0x30, 0x30, 0x3A, 0x30, 0x33, 0x2C, 0x30, 0x30, 0x30,
        0x0A,
        0xC4, 0xE3, 0xBA, 0xC3, 0xCA, 0xC0, 0xBD, 0xE7, 0x0A,
      ];
      final decoded = SubtitleUtils.decodeSubtitleBytes(gbkBytes);
      expect(decoded, contains('你好世界'));
    });
  }, skip: Platform.environment['BOVA_FFI_LIBRARY'] == null
      ? 'Set BOVA_FFI_LIBRARY to test a real built Rust library.'
      : false);
}
