import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/env_config.dart';

/// TMDB 凭证的用户级配置。
///
/// 取值优先级：**用户自己填的 > .env 里的默认值 > 未配置**。
/// 这样每个用户都能配自己的 key，同时保留开发者在 .env 里放公共 key 的能力。
///
/// 为什么不用 flutter_secure_storage：TMDB 的 read access token / api key 是
/// 嵌入客户端的应用级凭证，本来就随请求发出，不是用户密码，放 SharedPreferences
/// 足够；真正的秘密（比如数据库 service_role key）绝不能走这里。
class TmdbCredentials {
  static const _keyPrefix = 'tmdb_credentials_v2';
  static const _legacyTokenKey = 'tmdb_user_read_access_token';
  static const _legacyApiKeyKey = 'tmdb_user_api_key';

  static String? _userToken;
  static String? _userApiKey;
  static String? _activeUserId;
  static bool _loaded = false;

  /// 凭证版本号：每次保存/清除都递增，供界面判断是否需要重建服务。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 用户填写的 token（可能为空）
  static String? get userReadAccessToken => _userToken;

  /// 用户填写的 api key（可能为空）
  static String? get userApiKey => _userApiKey;

  /// 是否由用户自己提供（而不是用 .env 的默认值）
  static bool get isUserProvided => _userToken != null || _userApiKey != null;

  /// 实际生效的 read access token
  static String get readAccessToken {
    final user = _userToken?.trim() ?? '';
    if (user.isNotEmpty) return user;
    return EnvConfig.tmdbReadAccessToken.trim();
  }

  /// 实际生效的 api key
  static String get apiKey {
    final user = _userApiKey?.trim() ?? '';
    if (user.isNotEmpty) return user;
    return EnvConfig.tmdbApiKey.trim();
  }

  /// 是否可用（任一凭证存在即可）
  static bool get isConfigured =>
      readAccessToken.isNotEmpty || apiKey.isNotEmpty;

  /// 是否使用 api_key（v3 兼容方式）而不是 Bearer token（v4）
  static bool get usesApiKey => readAccessToken.isEmpty && apiKey.isNotEmpty;

  /// 当前本地配置归属的 Supabase 用户。null 表示未登录的设备级默认分区。
  static String? get activeUserId => _activeUserId;

  static String get _scope => _activeUserId == null
      ? 'device'
      : 'user_${Uri.encodeComponent(_activeUserId!)}';
  static String get _tokenKey => '${_keyPrefix}_${_scope}_read_access_token';
  static String get _apiKeyKey => '${_keyPrefix}_${_scope}_api_key';

  /// 从指定用户的本地存储载入配置。切换账号时会切换到该用户自己的 key。
  static Future<void> load({String? userId}) async {
    final normalizedUserId = _emptyToNull(userId);
    if (_loaded && normalizedUserId == _activeUserId) return;
    _activeUserId = normalizedUserId;
    _userToken = null;
    _userApiKey = null;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      var token = _emptyToNull(prefs.getString(_tokenKey));
      var apiKey = _emptyToNull(prefs.getString(_apiKeyKey));

      // 从旧版本「单设备全局」key 迁移一次到启动时当前账号的分区，避免升级后
      // 用户已保存的凭证丢失；迁移后账号间相互隔离。
      final legacyToken = _emptyToNull(prefs.getString(_legacyTokenKey));
      final legacyApiKey = _emptyToNull(prefs.getString(_legacyApiKeyKey));
      if (token == null &&
          apiKey == null &&
          (legacyToken != null || legacyApiKey != null)) {
        token = legacyToken;
        apiKey = legacyApiKey;
        if (token != null) await prefs.setString(_tokenKey, token);
        if (apiKey != null) await prefs.setString(_apiKeyKey, apiKey);
        await prefs.remove(_legacyTokenKey);
        await prefs.remove(_legacyApiKeyKey);
      }

      _userToken = token;
      _userApiKey = apiKey;
      revision.value++;
      debugPrint(
        '[TmdbCredentials] 已载入 scope=$_scope：用户配置=${isUserProvided ? '有' : '无'} '
        '最终可用=${isConfigured ? '是' : '否'}',
      );
    } catch (error) {
      debugPrint('[TmdbCredentials] 载入失败: $error');
    }
  }

  /// 保存当前登录用户的配置并立即生效。
  /// 两个都传空等价于「恢复使用 .env 默认值」。
  static Future<void> save({
    required String readAccessToken,
    required String apiKey,
    String? userId,
  }) async {
    if (!_loaded || _emptyToNull(userId) != _activeUserId) {
      await load(userId: userId);
    }
    final token = _emptyToNull(readAccessToken);
    final key = _emptyToNull(apiKey);
    _userToken = token;
    _userApiKey = key;
    final prefs = await SharedPreferences.getInstance();
    if (token == null) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, token);
    }
    if (key == null) {
      await prefs.remove(_apiKeyKey);
    } else {
      await prefs.setString(_apiKeyKey, key);
    }
    revision.value++;
    debugPrint(
        '[TmdbCredentials] 已保存 scope=$_scope，可用=${isConfigured ? '是' : '否'}');
  }

  /// 清除用户配置，退回 .env 默认值。
  static Future<void> clear() => save(
        readAccessToken: '',
        apiKey: '',
        userId: _activeUserId,
      );

  /// 凭证的简短描述，用于设置页展示（绝不显示完整 key）。
  static String describe(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '';
    if (v.length <= 8) return '••••';
    return '${v.substring(0, 4)}…${v.substring(v.length - 4)}';
  }

  static String? _emptyToNull(String? value) {
    final v = value?.trim() ?? '';
    return v.isEmpty ? null : v;
  }

  @visibleForTesting
  static void resetForTest() {
    _userToken = null;
    _userApiKey = null;
    _activeUserId = null;
    _loaded = false;
    revision.value = 0;
  }
}
