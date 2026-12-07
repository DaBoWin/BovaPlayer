import 'dart:io';

import 'package:bova_player_flutter/features/media_library/services/media_library_source_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// 对真实的 Emby 地址验证错误分类（不依赖账号密码是否有效）。
/// 只有设置 BOVA_LIVE_EMBY=1 才运行。
void main() {
  final live = Platform.environment['BOVA_LIVE_EMBY'] == '1';
  final host = Platform.environment['BOVA_LIVE_EMBY_HOST'] ??
      'https://rn.chilledmelon.com:443';

  test('服务器返回 5xx 时不应被误报为密码错误', () async {
    final service = MediaLibrarySourceService();
    Object? thrown;
    try {
      await service.saveEmbySource(
        name: 'probe',
        url: host,
        username: 'probe-user',
        password: 'probe-password',
      );
    } catch (error) {
      thrown = error;
    }
    expect(thrown, isNotNull, reason: '这台服务器当前不可用，应当失败');
    final text = thrown.toString();
    print('RESULT=$text');
    // 关键：不能只是笼统的 login_failed，要带具体原因。
    expect(text, contains('login_failed:'));
    expect(text, isNot(endsWith('login_failed:unknown')));
    // 服务器 5xx 时不能声称是密码错。
    if (text.contains('server_error:')) {
      expect(text, isNot(contains('invalid_credentials')));
    }
  }, skip: live ? false : 'Set BOVA_LIVE_EMBY=1 to probe a real server.');
}
