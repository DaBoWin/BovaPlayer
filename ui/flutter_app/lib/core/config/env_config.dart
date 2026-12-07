import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_dotenv/flutter_dotenv.dart';

import '../providers/locale_provider.dart';

/// Environment config.
/// 优先读取编译期 `--dart-define`，其次读取本地开发 `.env`（未初始化时安全降级）。
class EnvConfig {
  static String _read(String key, String definedValue, String fallback) {
    if (definedValue.isNotEmpty) return definedValue;
    if (dotenv.isInitialized) {
      final val = dotenv.maybeGet(key);
      if (val != null && val.isNotEmpty) return val;
    }
    return fallback;
  }

  static String get supabaseUrl => _read(
        'SUPABASE_URL',
        const String.fromEnvironment('SUPABASE_URL'),
        '',
      );
  static String get supabaseAnonKey => _read(
        'SUPABASE_ANON_KEY',
        const String.fromEnvironment('SUPABASE_ANON_KEY'),
        '',
      );
  static bool get supabaseDebug =>
      _read(
        'SUPABASE_DEBUG',
        const String.fromEnvironment('SUPABASE_DEBUG'),
        'false',
      ) ==
      'true';

  static String get environment => _read(
        'ENVIRONMENT',
        const String.fromEnvironment('ENVIRONMENT'),
        'development',
      );
  static bool get isProduction => environment == 'production';
  static bool get isDevelopment => environment == 'development';
  static bool get isTest => environment == 'test';

  static String get apiBaseUrl => _read(
        'API_BASE_URL',
        const String.fromEnvironment('API_BASE_URL'),
        'https://api.bovaplayer.com',
      );
  static bool get enableLogging =>
      _read(
        'ENABLE_LOGGING',
        const String.fromEnvironment('ENABLE_LOGGING'),
        'true',
      ) ==
      'true';
  static bool get enableAnalytics =>
      _read(
        'ENABLE_ANALYTICS',
        const String.fromEnvironment('ENABLE_ANALYTICS'),
        'false',
      ) ==
      'true';

  static String get tmdbReadAccessToken => _read(
        'TMDB_READ_ACCESS_TOKEN',
        const String.fromEnvironment('TMDB_READ_ACCESS_TOKEN'),
        '',
      );
  static String get tmdbApiKey => _read(
        'TMDB_API_KEY',
        const String.fromEnvironment('TMDB_API_KEY'),
        '',
      );
  static String get tmdbBaseUrl => _read(
        'TMDB_BASE_URL',
        const String.fromEnvironment('TMDB_BASE_URL'),
        'https://api.themoviedb.org/3',
      );
  static String get tmdbImageBaseUrl => _read(
        'TMDB_IMAGE_BASE_URL',
        const String.fromEnvironment('TMDB_IMAGE_BASE_URL'),
        'https://image.tmdb.org/t/p/',
      );
  static String get tmdbLanguage {
    final appLanguage = LocaleProvider.currentLanguageCode;
    if (appLanguage == 'zh') return 'zh-CN';
    if (appLanguage == 'en') return 'en-US';

    final platformLang = PlatformDispatcher.instance.locale.languageCode;
    if (platformLang == 'zh') return 'zh-CN';

    final fallback = _read(
      'TMDB_LANGUAGE',
      const String.fromEnvironment('TMDB_LANGUAGE'),
      'en-US',
    ).trim();
    if (fallback == 'zh' || fallback == 'zh-CN') return 'zh-CN';
    if (fallback == 'en' || fallback == 'en-US') return 'en-US';
    return fallback.isEmpty ? 'en-US' : fallback;
  }

  static void printConfig() {
    if (!isDevelopment) return;

    print('=== Environment Configuration ===');
    print('Environment: $environment');
    print('API Base URL: $apiBaseUrl');
    print('Enable Logging: $enableLogging');
    print('Enable Analytics: $enableAnalytics');
    print(
      'TMDB Configured: ${tmdbReadAccessToken.isNotEmpty || tmdbApiKey.isNotEmpty}',
    );
    print('================================');
  }
}
