import 'package:bova_player_flutter/features/discover/services/tmdb_credentials.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_service.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 用户可以自己配 TMDB 凭证，也可以退回 .env 默认值。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TmdbCredentials.resetForTest();
    dotenv.testLoad(fileInput: 'TMDB_READ_ACCESS_TOKEN=\nTMDB_API_KEY=\n');
  });

  test('没有用户配置也没有 env 时视为未配置', () async {
    await TmdbCredentials.load();
    expect(TmdbCredentials.isConfigured, isFalse);
    expect(TmdbCredentials.isUserProvided, isFalse);
    expect(TmdbService().isConfigured, isFalse);
  });

  test('用户保存后立即生效，并优先于 env', () async {
    dotenv.testLoad(fileInput: 'TMDB_READ_ACCESS_TOKEN=env-default-token\n');
    await TmdbCredentials.load();
    expect(TmdbCredentials.readAccessToken, 'env-default-token');
    expect(TmdbCredentials.isUserProvided, isFalse);

    final before = TmdbCredentials.revision.value;
    await TmdbCredentials.save(
      readAccessToken: 'user-token-1234567890',
      apiKey: '',
    );

    expect(TmdbCredentials.isUserProvided, isTrue);
    expect(TmdbCredentials.readAccessToken, 'user-token-1234567890',
        reason: '用户配置必须优先于 .env');
    expect(TmdbCredentials.revision.value, greaterThan(before),
        reason: '保存后要通知界面刷新');
    expect(TmdbService().isConfigured, isTrue);
  });

  test('只填 api key 时走 v3 的 api_key 参数', () async {
    await TmdbCredentials.load();
    await TmdbCredentials.save(readAccessToken: '', apiKey: 'v3-key-abc');
    expect(TmdbCredentials.usesApiKey, isTrue);
    expect(TmdbCredentials.readAccessToken, isEmpty);
    expect(TmdbCredentials.apiKey, 'v3-key-abc');
  });

  test('清除后退回 env 默认值', () async {
    dotenv.testLoad(fileInput: 'TMDB_API_KEY=env-key\n');
    await TmdbCredentials.load();
    await TmdbCredentials.save(readAccessToken: 'tmp-token', apiKey: '');
    expect(TmdbCredentials.readAccessToken, 'tmp-token');

    await TmdbCredentials.clear();
    expect(TmdbCredentials.isUserProvided, isFalse);
    expect(TmdbCredentials.readAccessToken, isEmpty);
    expect(TmdbCredentials.apiKey, 'env-key', reason: '清除后应回落到 env');
    expect(TmdbCredentials.isConfigured, isTrue);
  });

  test('配置持久化，重启后仍在', () async {
    await TmdbCredentials.load();
    await TmdbCredentials.save(readAccessToken: 'persisted-token', apiKey: '');

    // 模拟重启：清掉内存态再 load
    TmdbCredentials.resetForTest();
    expect(TmdbCredentials.readAccessToken, isEmpty, reason: 'reset 后应为空');
    await TmdbCredentials.load();
    expect(TmdbCredentials.readAccessToken, 'persisted-token');
    expect(TmdbCredentials.isUserProvided, isTrue);
  });

  test('不同 Supabase 用户在同一设备上有独立凭证', () async {
    await TmdbCredentials.load(userId: 'user-a');
    await TmdbCredentials.save(
      readAccessToken: 'token-for-a',
      apiKey: '',
      userId: 'user-a',
    );

    await TmdbCredentials.load(userId: 'user-b');
    expect(TmdbCredentials.userReadAccessToken, isNull);
    expect(TmdbCredentials.isUserProvided, isFalse);
    await TmdbCredentials.save(
      readAccessToken: '',
      apiKey: 'key-for-b',
      userId: 'user-b',
    );

    await TmdbCredentials.load(userId: 'user-a');
    expect(TmdbCredentials.readAccessToken, 'token-for-a');
    expect(TmdbCredentials.apiKey, isEmpty);
    await TmdbCredentials.load(userId: 'user-b');
    expect(TmdbCredentials.readAccessToken, isEmpty);
    expect(TmdbCredentials.apiKey, 'key-for-b');
  });

  test('从旧版单设备凭证迁移到当前账号分区', () async {
    SharedPreferences.setMockInitialValues({
      'tmdb_user_read_access_token': 'legacy-token',
      'tmdb_user_api_key': 'legacy-api-key',
    });
    TmdbCredentials.resetForTest();

    await TmdbCredentials.load(userId: 'migrated-user');
    expect(TmdbCredentials.userReadAccessToken, 'legacy-token');
    expect(TmdbCredentials.userApiKey, 'legacy-api-key');
    expect(TmdbCredentials.activeUserId, 'migrated-user');

    await TmdbCredentials.load(userId: 'another-user');
    expect(TmdbCredentials.userReadAccessToken, isNull);
    expect(TmdbCredentials.userApiKey, isNull);
  });

  test('空白字符不算配置', () async {
    await TmdbCredentials.load();
    await TmdbCredentials.save(readAccessToken: '   ', apiKey: '\n ');
    expect(TmdbCredentials.isUserProvided, isFalse);
    expect(TmdbCredentials.isConfigured, isFalse);
  });

  test('展示的掩码不泄露完整密钥', () {
    const token = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.payload.signature';
    final masked = TmdbCredentials.describe(token);
    expect(masked, isNot(contains(token)));
    expect(masked.length, lessThan(token.length));
    expect(masked, contains('…'));
    expect(TmdbCredentials.describe(''), isEmpty);
    expect(TmdbCredentials.describe(null), isEmpty);
  });
}
