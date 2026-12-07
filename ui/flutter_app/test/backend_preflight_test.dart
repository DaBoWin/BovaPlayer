import 'package:bova_player_flutter/features/auth/data/services/backend_preflight.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

/// 登录失败时用户看到什么，和这里的行为直接相关：
/// 之前会把 ClientException/SocketException 原文显示在登录页上。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('未运行本地开发栈时给出可执行的提示', () async {
    dotenv.testLoad(
      fileInput: 'SUPABASE_URL=http://127.0.0.1:54321\nSUPABASE_ANON_KEY=TOKEN',
    );
    expect(BackendPreflight.isLoopback, isTrue);
    final message = await BackendPreflight.check();
    expect(message, isNotNull);
    expect(message, contains('本地开发栈'));
    expect(message, contains('supabase start'));
    expect(message, isNot(contains('SocketException')));
    expect(message, isNot(contains('errno')));
  });

  test('未配置地址时明确说缺配置，而不是报连接失败', () async {
    dotenv.testLoad(fileInput: 'SUPABASE_URL=\nSUPABASE_ANON_KEY=');
    expect(BackendPreflight.isConfigured, isFalse);
    final message = await BackendPreflight.check();
    expect(message, contains('未配置后端地址'));
  });

  test('公钥缺失也会被拦下', () async {
    dotenv.testLoad(
      fileInput: 'SUPABASE_URL=https://example.supabase.co\nSUPABASE_ANON_KEY=',
    );
    expect(BackendPreflight.isConfigured, isFalse);
    expect(await BackendPreflight.check(), contains('未配置后端地址'));
  });

  test('localhost 与 [::1] 同样识别为本地栈', () async {
    // IPv6 字面量必须加方括号才是合法 URI。
    for (final host in ['localhost', '[::1]', '127.0.0.1']) {
      dotenv.testLoad(
        fileInput: 'SUPABASE_URL=http://$host:54321\nSUPABASE_ANON_KEY=k',
      );
      expect(BackendPreflight.isLoopback, isTrue, reason: host);
    }
  });

  test('非法 IPv6 写法不会被当成可用的远程项目', () async {
    // `http://::1:54321` 不是合法 URI，Dart 解析不出 host。
    dotenv.testLoad(
      fileInput: 'SUPABASE_URL=http://::1:54321\nSUPABASE_ANON_KEY=k',
    );
    // 既不是可识别的本地栈，也不该被当成正常远程地址：
    // 登录前的形态校验会以“URL 不合法”拦下它。
    expect(BackendPreflight.isLoopback, isFalse);
    final message = await BackendPreflight.check();
    expect(message, isNotNull);
    expect(message, contains('不是合法地址'));
  });

  test('真实远程项目不会被误判为本地栈', () async {
    dotenv.testLoad(fileInput:
        'SUPABASE_URL=https://example.supabase.co\nSUPABASE_ANON_KEY=k');
    expect(BackendPreflight.isConfigured, isTrue);
    expect(BackendPreflight.isLoopback, isFalse);
  });
}
