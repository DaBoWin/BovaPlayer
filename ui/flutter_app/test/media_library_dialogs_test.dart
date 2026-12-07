import 'package:bova_player_flutter/features/media_library/widgets/media_library_dialogs.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(
      {required Future<String?> Function({
        required String url,
        required String username,
        required String password,
      }) onTestConnection,
      required ValueChanged<EmbySourceFormData?> onResult}) {
    return MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      locale: const Locale('zh'),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await showEmbySourceDialog(
                context,
                onTestConnection: onTestConnection,
              );
              onResult(result);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
  }

  testWidgets('测试连接失败仍可保存源', (tester) async {
    var testCalls = 0;
    EmbySourceFormData? saved;
    await tester.pumpWidget(app(
      onTestConnection: (
          {required url, required username, required password}) async {
        testCalls++;
        expect(url, 'https://emby.example.test:443/');
        expect(username, 'alice');
        return '服务器返回 502，Emby 服务可能未启动';
      },
      onResult: (value) => saved = value,
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Home');
    await tester.enterText(fields.at(1), 'https://emby.example.test:443/');
    await tester.enterText(fields.at(2), 'alice');
    await tester.enterText(fields.at(3), 'secret');

    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(testCalls, 1);
    expect(find.textContaining('服务器返回 502'), findsOneWidget);

    // 连接失败只显示诊断，不锁住主保存操作。
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.name, 'Home');
    expect(saved!.url, 'https://emby.example.test:443/');
    expect(saved!.password, 'secret');
  });

  testWidgets('取消关闭对话框不会触发测试请求或保存', (tester) async {
    var calls = 0;
    var saved = false;
    await tester.pumpWidget(app(
      onTestConnection: (
          {required url, required username, required password}) async {
        calls++;
        return null;
      },
      onResult: (value) => saved = value != null,
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(saved, isFalse);
  });
}
