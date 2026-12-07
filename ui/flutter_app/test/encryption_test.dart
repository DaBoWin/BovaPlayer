import 'package:flutter_test/flutter_test.dart';
import 'package:bova_player_flutter/core/security/encryption_service.dart';

void main() {
  group('EncryptionService Tests', () {
    test('加密和解密应该返回原始文本', () {
      // 测试数据
      const plaintext = 'myPassword123';
      const masterPassword = 'userPassword456';
      const userId = 'user-id-789';

      print('原始密码: $plaintext');
      print('用户密码: $masterPassword');
      print('用户ID: $userId');

      // 加密
      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );
      print('加密后: $encrypted');

      // 解密
      final decrypted = EncryptionService.decryptWithMasterPassword(
        encrypted,
        masterPassword,
        userId,
      );
      print('解密后: $decrypted');

      // 验证
      expect(decrypted, equals(plaintext));
    });

    test('不同的用户密码应该无法解密', () {
      const plaintext = 'myPassword123';
      const masterPassword1 = 'userPassword456';
      const masterPassword2 = 'differentPassword';
      const userId = 'user-id-789';

      // 用密码1加密
      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword1,
        userId,
      );

      // This fixed legacy vector produces invalid UTF-8 with the wrong key.
      // A decoding failure is the expected rejection, not returnsNormally.
      // The legacy XOR format is unauthenticated; this is not a cryptographic audit.
      expect(
        () => EncryptionService.decryptWithMasterPassword(
          encrypted,
          masterPassword2,
          userId,
        ),
        throwsA(isA<Exception>().having(
          (error) => error.toString(), 'message', contains('解密失败'))),
      );
    });

    test('不同的用户ID应该无法解密', () {
      const plaintext = 'myPassword123';
      const masterPassword = 'userPassword456';
      const userId1 = 'user-id-789';
      const userId2 = 'different-user-id';

      // 用userId1加密
      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId1,
      );

      // The wrong user-id salt makes this fixed vector undecodable as UTF-8.
      expect(
        () => EncryptionService.decryptWithMasterPassword(
          encrypted,
          masterPassword,
          userId2,
        ),
        throwsA(isA<Exception>().having(
          (error) => error.toString(), 'message', contains('解密失败'))),
      );
    });

    test('空字符串加密解密', () {
      const plaintext = '';
      const masterPassword = 'userPassword456';
      const userId = 'user-id-789';

      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );
      print('空字符串加密后: $encrypted');

      final decrypted = EncryptionService.decryptWithMasterPassword(
        encrypted,
        masterPassword,
        userId,
      );

      expect(decrypted, equals(plaintext));
    });

    test('特殊字符加密解密', () {
      const plaintext = '!@#\$%^&*()_+-=[]{}|;:,.<>?/~`';
      const masterPassword = 'userPassword456';
      const userId = 'user-id-789';

      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );
      print('特殊字符加密后: $encrypted');

      final decrypted = EncryptionService.decryptWithMasterPassword(
        encrypted,
        masterPassword,
        userId,
      );

      expect(decrypted, equals(plaintext));
    });

    test('中文字符加密解密', () {
      const plaintext = '我的密码123';
      const masterPassword = 'userPassword456';
      const userId = 'user-id-789';

      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );
      print('中文字符加密后: $encrypted');

      final decrypted = EncryptionService.decryptWithMasterPassword(
        encrypted,
        masterPassword,
        userId,
      );

      expect(decrypted, equals(plaintext));
    });

    test('长文本加密解密', () {
      const plaintext = 'This is a very long password with many characters to test the encryption and decryption process. It should work correctly regardless of the length of the input text.';
      const masterPassword = 'userPassword456';
      const userId = 'user-id-789';

      final encrypted = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );
      print('长文本加密后长度: ${encrypted.length}');

      final decrypted = EncryptionService.decryptWithMasterPassword(
        encrypted,
        masterPassword,
        userId,
      );

      expect(decrypted, equals(plaintext));
    });

    test('测试实际场景 - 模拟云端数据', () {
      // 模拟实际使用场景
      const serverPassword = 'embyServerPassword123';
      const userPassword = 'myAccountPassword';
      const userId = 'abc-123-def-456';

      print('\n=== 实际场景测试 ===');
      print('服务器密码: $serverPassword');
      print('用户密码: $userPassword');
      print('用户ID: $userId');

      // 1. 上传到云端（加密）
      final encrypted = EncryptionService.encryptWithMasterPassword(
        serverPassword,
        userPassword,
        userId,
      );
      print('上传到云端（加密）: $encrypted');

      // 2. 从云端下载（解密）
      final decrypted = EncryptionService.decryptWithMasterPassword(
        encrypted,
        userPassword,
        userId,
      );
      print('从云端下载（解密）: $decrypted');

      expect(decrypted, equals(serverPassword));
      print('测试通过！');
    });

    test('随机 Nonce 确保相同明文每次产生不同密文且篡改密文会被拒绝', () {
      const plaintext = 'sameServerPassword';
      const masterPassword = 'userPassword456';
      const userId = 'user-id-789';

      final c1 = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );
      final c2 = EncryptionService.encryptWithMasterPassword(
        plaintext,
        masterPassword,
        userId,
      );

      expect(c1, startsWith('v2\$'));
      expect(c2, startsWith('v2\$'));
      expect(c1, isNot(equals(c2)));

      // 篡改密文末尾字符必须触发 HMAC 完整性校验失败
      final tampered =
          '${c1.substring(0, c1.length - 2)}${c1.endsWith('A=') ? 'B=' : 'A='}';
      expect(
        () => EncryptionService.decryptWithMasterPassword(
          tampered,
          masterPassword,
          userId,
        ),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('解密失败'),
        )),
      );
    });
  });
}
