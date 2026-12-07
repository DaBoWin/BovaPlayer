import 'package:bova_player_flutter/features/media_library/services/media_library_source_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// 截图里那个 `Exception: login_failed` 的根因是：
/// 服务器返回 502（Emby 后端没起），但代码把所有非 200 都当成"登录失败"。
void main() {
  group('normalizeServerUrl', () {
    test('去掉与 scheme 对应的默认端口', () {
      expect(
        MediaLibrarySourceService.normalizeServerUrl(
            'https://rn.chilledmelon.com:443'),
        'https://rn.chilledmelon.com',
      );
      expect(
        MediaLibrarySourceService.normalizeServerUrl('http://192.168.1.10:80'),
        'http://192.168.1.10',
      );
    });

    test('保留非默认端口', () {
      expect(
        MediaLibrarySourceService.normalizeServerUrl(
            'http://192.168.1.10:8096'),
        'http://192.168.1.10:8096',
      );
      expect(
        MediaLibrarySourceService.normalizeServerUrl(
            'https://host.lan:8920/emby'),
        'https://host.lan:8920/emby',
      );
    });

    test('没有 scheme 时按 https 处理', () {
      expect(
        MediaLibrarySourceService.normalizeServerUrl('media.example.com'),
        'https://media.example.com',
      );
      expect(
        MediaLibrarySourceService.normalizeServerUrl('192.168.1.10:8096'),
        'https://192.168.1.10:8096',
      );
    });

    test('去掉尾部斜杠与根路径', () {
      expect(
        MediaLibrarySourceService.normalizeServerUrl('https://host.lan/'),
        'https://host.lan',
      );
      expect(
        MediaLibrarySourceService.normalizeServerUrl(
            '  https://host.lan/emby//  '),
        'https://host.lan/emby',
      );
    });

    test('空地址与非 http(s) 协议返回 null', () {
      expect(MediaLibrarySourceService.normalizeServerUrl(''), isNull);
      expect(MediaLibrarySourceService.normalizeServerUrl('   '), isNull);
      expect(
          MediaLibrarySourceService.normalizeServerUrl('ftp://host/x'), isNull);
    });

    test('拼接后不会出现双斜杠或错误端口', () {
      final base = MediaLibrarySourceService.normalizeServerUrl(
        'https://rn.chilledmelon.com:443',
      );
      expect('$base/Users/AuthenticateByName',
          'https://rn.chilledmelon.com/Users/AuthenticateByName');
    });
  });
}
