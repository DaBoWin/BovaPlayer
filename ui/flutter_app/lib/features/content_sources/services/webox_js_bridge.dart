import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'es2020_downlevel.dart';

class WeBoxJsException implements Exception {
  final String code;
  final String message;

  const WeBoxJsException(this.code, this.message);

  @override
  String toString() => message;
}

class WeBoxJsBridge {
  static const MethodChannel _channel = MethodChannel('com.bovaplayer/webox_js');
  static String? _cachedBootstrap;

  static bool get isSupported =>
      !kIsWeb && (Platform.isMacOS || Platform.isAndroid || Platform.isWindows);

  static Future<String> _loadBootstrap() async {
    return _cachedBootstrap ??=
        await rootBundle.loadString('assets/js/webox_bootstrap.js');
  }

  static Future<dynamic> invoke({
    required String sourceId,
    required String script,
    required String action,
    Map<String, dynamic> params = const {},
    Map<String, dynamic> settings = const {},
  }) async {
    if (!isSupported) {
      throw const WeBoxJsException(
        'UNSUPPORTED',
        '当前平台暂不支持执行 JS 内容源（目前 macOS / Android / Windows 已支持）',
      );
    }

    final needsBootstrap = Platform.isAndroid || Platform.isWindows;
    final bootstrap = needsBootstrap ? await _loadBootstrap() : null;
    final effectiveScript =
        Platform.isWindows ? Es2020Downlevel.transform(script) : script;

    final raw = await _channel.invokeMethod<dynamic>('invokeWeBox', {
      'sourceId': sourceId,
      'script': effectiveScript,
      'action': action,
      'params': params,
      'settings': settings,
      if (bootstrap != null) 'bootstrap': bootstrap,
    });

    final dynamic decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map) {
      throw const WeBoxJsException('INVALID_RESPONSE', 'JS 运行时返回格式无效');
    }
    final map = Map<String, dynamic>.from(decoded);
    if (map['ok'] != true) {
      throw WeBoxJsException(
        map['code']?.toString() ?? 'PLUGIN_ERROR',
        map['message']?.toString() ?? 'JS 插件执行失败',
      );
    }
    return map['data'];
  }

  static Future<Uint8List?> decodeImage({
    required String url,
    required Map<String, dynamic> decode,
    Map<String, String>? headers,
  }) async {
    if (kIsWeb || !Platform.isMacOS) return null;
    try {
      return await _channel.invokeMethod<Uint8List>('decodeImage', {
        'url': url,
        'decode': decode,
        if (headers != null && headers.isNotEmpty) 'headers': headers,
      });
    } catch (_) {
      return null;
    }
  }
}
