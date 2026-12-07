import 'dart:convert';
import 'package:http/http.dart' as http;

import 'rust_playback_bridge.dart';

class SubtitleUtils {
  /// 自动探测编码（BOM / UTF-8 / UTF-16 / GB18030 / GBK / Big5）并解码字幕字节流。
  static String decodeSubtitleBytes(List<int> bytes) {
    if (bytes.isEmpty) return '';

    // 1. UTF-8 BOM
    if (bytes.length >= 3 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }

    // 2. UTF-16 LE / BE BOM
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
            (bytes[0] == 0xfe && bytes[1] == 0xff))) {
      final littleEndian = bytes[0] == 0xff;
      final evenLength = bytes.length.isEven ? bytes.length : bytes.length - 1;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < evenLength; i += 2)
          littleEndian
              ? bytes[i] | (bytes[i + 1] << 8)
              : (bytes[i] << 8) | bytes[i + 1],
      ]).replaceFirst(RegExp(r'^\uFEFF'), '');
    }

    // 3. 严格 UTF-8
    try {
      return utf8.decode(bytes).replaceFirst(RegExp(r'^\uFEFF'), '');
    } catch (_) {}

    // 4. Rust encoding_rs 精准解码（GB18030 / GBK / Big5 / Shift_JIS）
    final rustDecoded = RustPlaybackBridge.tryDecodeSubtitleBytes(bytes);
    if (rustDecoded != null && rustDecoded.isNotEmpty) {
      return rustDecoded.replaceFirst(RegExp(r'^\uFEFF'), '');
    }

    // 5. 后备 Latin-1
    return latin1.decode(bytes).replaceFirst(RegExp(r'^\uFEFF'), '');
  }

  /// 下载并自动解码字幕文件
  static Future<String> fetchAndDecodeSubtitle(String url) async {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode != 200) {
      throw Exception('Failed to load subtitle: ${response.statusCode}');
    }
    return decodeSubtitleBytes(response.bodyBytes);
  }
}
