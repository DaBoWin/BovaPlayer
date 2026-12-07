import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 认证加密服务（v2：PBKDF2-HMAC-SHA256 + 128-bit 随机 Nonce + CTR 密钥流 + Encrypt-then-HMAC-SHA256）
/// 同时向后兼容读取历史 v1 密文，避免存量云端配置解密失败。
class EncryptionService {
  static const String _v2Prefix = 'v2\$';
  static const int _nonceBytes = 16;
  static const int _macBytes = 32;
  static const int _pbkdf2Iterations = 10000;

  static String encryptWithMasterPassword(
    String plaintext,
    String masterPassword,
    String userId,
  ) {
    try {
      final random = Random.secure();
      final nonce = Uint8List.fromList(
        List<int>.generate(_nonceBytes, (_) => random.nextInt(256)),
      );
      final derived = _pbkdf2Sha256(
        password: utf8.encode(masterPassword),
        salt: Uint8List.fromList([
          ...utf8.encode('bova-sync-v2:'),
          ...utf8.encode(userId),
          ...nonce,
        ]),
        iterations: _pbkdf2Iterations,
        keyLength: 64,
      );
      final encKey = derived.sublist(0, 32);
      final macKey = derived.sublist(32, 64);

      final plainBytes = utf8.encode(plaintext);
      final cipherBytes = _xorCounterStream(plainBytes, encKey, nonce);

      final macInput = Uint8List(nonce.length + cipherBytes.length)
        ..setRange(0, nonce.length, nonce)
        ..setRange(nonce.length, nonce.length + cipherBytes.length, cipherBytes);
      final tag = Hmac(sha256, macKey).convert(macInput).bytes;

      final packed = Uint8List(nonce.length + cipherBytes.length + tag.length)
        ..setRange(0, nonce.length, nonce)
        ..setRange(nonce.length, nonce.length + cipherBytes.length, cipherBytes)
        ..setRange(
          nonce.length + cipherBytes.length,
          nonce.length + cipherBytes.length + tag.length,
          tag,
        );
      return '$_v2Prefix${base64.encode(packed)}';
    } catch (e) {
      throw Exception('加密失败: $e');
    }
  }

  static String decryptWithMasterPassword(
    String ciphertext,
    String masterPassword,
    String userId,
  ) {
    if (!ciphertext.startsWith(_v2Prefix)) {
      return _decryptLegacyV1(ciphertext, masterPassword, userId);
    }

    try {
      final raw = base64.decode(ciphertext.substring(_v2Prefix.length));
      if (raw.length < _nonceBytes + _macBytes) {
        throw const FormatException('ciphertext truncated');
      }

      final nonce = raw.sublist(0, _nonceBytes);
      final cipherBytes = raw.sublist(_nonceBytes, raw.length - _macBytes);
      final receivedTag = raw.sublist(raw.length - _macBytes);

      final derived = _pbkdf2Sha256(
        password: utf8.encode(masterPassword),
        salt: Uint8List.fromList([
          ...utf8.encode('bova-sync-v2:'),
          ...utf8.encode(userId),
          ...nonce,
        ]),
        iterations: _pbkdf2Iterations,
        keyLength: 64,
      );
      final encKey = derived.sublist(0, 32);
      final macKey = derived.sublist(32, 64);

      final macInput = Uint8List(nonce.length + cipherBytes.length)
        ..setRange(0, nonce.length, nonce)
        ..setRange(nonce.length, nonce.length + cipherBytes.length, cipherBytes);
      final expectedTag = Hmac(sha256, macKey).convert(macInput).bytes;

      if (!_constantTimeEquals(receivedTag, expectedTag)) {
        throw const FormatException('HMAC authentication failed');
      }

      final plainBytes = _xorCounterStream(cipherBytes, encKey, nonce);
      return utf8.decode(plainBytes);
    } catch (e) {
      throw Exception('解密失败: $e');
    }
  }

  static Uint8List _xorCounterStream(
    List<int> input,
    List<int> encKey,
    List<int> nonce,
  ) {
    if (input.isEmpty) return Uint8List(0);
    final out = Uint8List(input.length);
    final hmac = Hmac(sha256, encKey);
    var offset = 0;
    var blockIndex = 0;
    while (offset < input.length) {
      final counterBytes = ByteData(4)..setUint32(0, blockIndex, Endian.big);
      final blockKeystream = hmac.convert([
        ...nonce,
        ...counterBytes.buffer.asUint8List(),
      ]).bytes;
      final chunkLen = min(32, input.length - offset);
      for (var i = 0; i < chunkLen; i++) {
        out[offset + i] = input[offset + i] ^ blockKeystream[i];
      }
      offset += chunkLen;
      blockIndex++;
    }
    return out;
  }

  static Uint8List _pbkdf2Sha256({
    required List<int> password,
    required List<int> salt,
    required int iterations,
    required int keyLength,
  }) {
    final hmac = Hmac(sha256, password);
    final blocks = (keyLength + 31) ~/ 32;
    final derived = Uint8List(blocks * 32);

    for (var block = 1; block <= blocks; block++) {
      final blockBytes = ByteData(4)..setUint32(0, block, Endian.big);
      var u = hmac.convert([
        ...salt,
        ...blockBytes.buffer.asUint8List(),
      ]).bytes;
      final t = Uint8List.fromList(u);

      for (var iter = 1; iter < iterations; iter++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < 32; j++) {
          t[j] ^= u[j];
        }
      }
      derived.setRange((block - 1) * 32, block * 32, t);
    }

    return Uint8List.sublistView(derived, 0, keyLength);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// 兼容解密旧版 v1 无前缀 XOR 密文
  static String _decryptLegacyV1(String ciphertext, String key, String salt) {
    try {
      final keyBytes = utf8.encode(key);
      final saltBytes = utf8.encode(salt);
      final encrypted = base64.decode(ciphertext);

      final hmac = Hmac(sha256, keyBytes);
      final digest = hmac.convert(saltBytes);

      final decrypted = <int>[];
      for (var i = 0; i < encrypted.length; i++) {
        decrypted.add(encrypted[i] ^ digest.bytes[i % digest.bytes.length]);
      }

      return utf8.decode(decrypted);
    } catch (e) {
      throw Exception('解密失败: $e');
    }
  }
}
