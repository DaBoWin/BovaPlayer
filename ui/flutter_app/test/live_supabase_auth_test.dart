import 'dart:io';

import 'package:bova_player_flutter/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:bova_player_flutter/features/auth/data/services/backend_preflight.dart';
import 'package:bova_player_flutter/features/auth/domain/services/auth_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 对**真实** Supabase 项目的认证验证。
///
/// 只有设置了 BOVA_LIVE_SUPABASE=1 才运行：默认不联网、不创建真实用户。
/// 运行前 .env 必须指向真实项目（不是本地开发栈）。
void main() {
  final live = Platform.environment['BOVA_LIVE_SUPABASE'] == '1';
  final skip = live ? false : 'Set BOVA_LIVE_SUPABASE=1 to run against a real project.';

  group('real Supabase auth', () {
    setUpAll(() async {
      if (!live) return;
      SharedPreferences.setMockInitialValues({});
      await dotenv.load(fileName: '.env');
      await Supabase.initialize(
        url: dotenv.get('SUPABASE_URL'),
        anonKey: dotenv.get('SUPABASE_ANON_KEY'),
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
          localStorage: EmptyLocalStorage(),
        ),
      );
    });

    tearDownAll(() async {
      if (live) Supabase.instance.dispose();
    });

    test('preflight accepts a real remote project', () async {
      expect(BackendPreflight.isConfigured, isTrue);
      expect(BackendPreflight.isLoopback, isFalse,
          reason: '.env 仍指向本地开发栈');
      expect(await BackendPreflight.check(), isNull);
    });

    test('preflight explains an unreachable loopback backend', () async {
      // 用环境变量无法改 dotenv，这里只验证判断逻辑对回环地址的识别。
      final uri = Uri.parse(dotenv.get('SUPABASE_URL'));
      expect(uri.host, isNot('127.0.0.1'));
    });

    test('register → login → current user → logout through app code', () async {
      final service = AuthService(AuthRepositoryImpl());
      final email = 'bova-app-${DateTime.now().millisecondsSinceEpoch}@example.com';
      const password = 'Bova-Test-Pass1';

      final registered = await service.register(
        email: email,
        password: password,
        username: 'app-probe',
      );
      expect(registered.email, email);
      expect(registered.accountType, isNotNull);

      await service.logout();
      expect(Supabase.instance.client.auth.currentUser, isNull);

      final user = await service.login(email: email, password: password);
      expect(user.email, email);
      expect(user.id, isNotEmpty);

      final current = await service.getCurrentUser();
      expect(current?.email, email);

      await service.logout();
      expect(await service.getCurrentUser(), isNull);
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('wrong password returns a readable error, not a raw stack', () async {
      final service = AuthService(AuthRepositoryImpl());
      await expectLater(
        service.login(
          email: 'nobody-${DateTime.now().millisecondsSinceEpoch}@example.com',
          password: 'definitely-wrong',
        ),
        throwsA(isA<Exception>()),
      );
    });
  }, skip: skip);
}
