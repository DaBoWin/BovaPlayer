import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _RouteNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _RouteDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _DecodeSubNative = Pointer<Utf8> Function(Pointer<Uint8>, IntPtr);
typedef _DecodeSubDart = Pointer<Utf8> Function(Pointer<Uint8>, int);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

/// C ABI binding to the capability policy in bova-library.
///
/// Production macOS builds embed libbova_ffi.dylib in Contents/Frameworks.
/// BOVA_FFI_LIBRARY is an explicit local development/test override. Missing or
/// old libraries return null so routing can choose its documented fallback;
/// they never masquerade as successful native capability detection.
class RustPlaybackBridge {
  static bool _attempted = false;
  static _RouteDart? _route;
  static _DecodeSubDart? _decodeSub;
  static _FreeDart? _free;
  static String? _lastError;

  static String? get lastError => _lastError;
  static bool get isAvailable => _load();

  static bool _load() {
    if (_attempted) return _route != null;
    _attempted = true;
    final override = Platform.environment['BOVA_FFI_LIBRARY'];
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      if (override != null && override.isNotEmpty) override,
      if (Platform.isMacOS) ...[
        '$executableDirectory/../Frameworks/libbova_ffi.dylib',
        '@executable_path/../Frameworks/libbova_ffi.dylib',
      ],
      if (Platform.isLinux || Platform.isAndroid) ...[
        if (Platform.isLinux) '$executableDirectory/lib/libbova_ffi.so',
        'libbova_ffi.so',
      ],
      if (Platform.isWindows) ...[
        '$executableDirectory/bova_ffi.dll',
        'bova_ffi.dll',
      ],
    ];
    for (final path in candidates) {
      try {
        final library = DynamicLibrary.open(path);
        final route = library.lookupFunction<_RouteNative, _RouteDart>(
          'bova_route_for_profile',
        );
        final free = library.lookupFunction<_FreeNative, _FreeDart>(
          'bova_string_free',
        );
        _route = route;
        _free = free;
        try {
          _decodeSub = library.lookupFunction<_DecodeSubNative, _DecodeSubDart>(
            'bova_decode_subtitle_bytes',
          );
        } catch (_) {
          _decodeSub = null;
        }
        _lastError = null;
        return true;
      } catch (error) {
        _lastError = error.toString();
      }
    }
    return false;
  }

  static String? tryDecodeSubtitleBytes(List<int> bytes) {
    if (bytes.isEmpty) return '';
    if (!_load() || _decodeSub == null || _free == null) return null;
    Pointer<Uint8>? buf;
    Pointer<Utf8>? output;
    try {
      buf = malloc.allocate<Uint8>(bytes.length);
      buf.asTypedList(bytes.length).setAll(0, bytes);
      output = _decodeSub!(buf, bytes.length);
      if (output == nullptr) return null;
      return output.toDartString();
    } catch (_) {
      return null;
    } finally {
      if (buf != null) malloc.free(buf);
      if (output != null && output != nullptr) _free!(output);
    }
  }

  static Map<String, dynamic>? tryDecide(Map<String, dynamic> profile) {
    if (!_load()) return null;
    Pointer<Utf8>? input;
    Pointer<Utf8>? output;
    try {
      input = jsonEncode(profile).toNativeUtf8();
      output = _route!(input);
      if (output == nullptr) return null;
      final decoded = jsonDecode(output.toDartString());
      if (decoded is! Map<String, dynamic> ||
          (decoded['route'] != 'native' && decoded['route'] != 'fallback')) {
        _lastError = 'Rust returned an invalid capability result';
        return null;
      }
      return decoded;
    } catch (error) {
      _lastError = error.toString();
      return null;
    } finally {
      if (input != null) malloc.free(input);
      if (output != null && output != nullptr) _free!(output);
    }
  }
}
