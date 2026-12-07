import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../../core/config/env_config.dart';

/// 登录前对后端做一次可达性检查，把“连不上”翻译成能看懂的原因。
///
/// 之前直接把 `ClientException ... Connection refused (errno = 61)` 抛给用户，
/// 而真正的问题是 `.env` 里还留着本地开发栈的地址（127.0.0.1:54321）。
class BackendPreflight {
  /// 是否配置了后端地址与公钥。
  static bool get isConfigured =>
      EnvConfig.supabaseUrl.trim().isNotEmpty &&
      EnvConfig.supabaseAnonKey.trim().isNotEmpty;

  /// 是否仍在使用本地开发栈（Supabase CLI 默认端口 54321）。
  static bool get isLoopback {
    final uri = Uri.tryParse(EnvConfig.supabaseUrl.trim());
    if (uri == null) return false;
    // 只依据合法 URI 的解析结果判断；IPv6 字面量必须写成 [::1]。
    final host = uri.host.toLowerCase();
    return host == '127.0.0.1' ||
        host == 'localhost' ||
        host == '::1' ||
        host == '0.0.0.0';
  }

  /// 返回可读的失败原因；`null` 表示可以继续登录。
  static Future<String?> check() async {
    if (!isConfigured) {
      return '未配置后端地址：请在 .env 中填写 SUPABASE_URL 与 SUPABASE_ANON_KEY '
          '（GitHub 上没有可用的默认值）。';
    }
    final uri = Uri.tryParse(EnvConfig.supabaseUrl.trim());
    if (uri == null || uri.host.isEmpty) {
      return 'SUPABASE_URL 不是合法地址：${EnvConfig.supabaseUrl}';
    }
    final health = uri.replace(path: '/auth/v1/health', query: '');
    try {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      final request = await client.getUrl(health);
      final response = await request.close().timeout(const Duration(seconds: 6));
      await response.drain<void>();
      client.close(force: true);
      if (isLoopback) {
        return '当前后端是本地开发栈（${uri.host}:${uri.port}），它没有在运行。'
            '要么执行 `supabase start`，要么把 SUPABASE_URL/SUPABASE_ANON_KEY '
            '换成真实项目。';
      }
      return null;
    } on SocketException {
      if (isLoopback) {
        return '本地开发栈没有运行（${uri.host}:${uri.port}）：'
            '执行 `supabase start`，或把 SUPABASE_URL 换成真实项目地址。';
      }
      return '连不上后端 ${uri.host}：请检查网络与地址（${uri}）。';
    } catch (error) {
      debugPrint('[BackendPreflight] 检查失败: $error');
      // 健康检查失败但地址形态正常时，让真正的登录请求去报错，
      // 避免把防火墙/代理问题误判成后端缺失。
      return isLoopback
          ? '本地开发栈不可用（${uri.host}:${uri.port}）：执行 `supabase start` '
              '或改用真实项目。'
          : null;
    }
  }
}
