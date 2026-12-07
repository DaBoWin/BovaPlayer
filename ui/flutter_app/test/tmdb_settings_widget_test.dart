import 'package:bova_player_flutter/features/discover/services/tmdb_credentials.dart';
import 'package:bova_player_flutter/features/discover/services/tmdb_service.dart';
import 'package:bova_player_flutter/features/settings/widgets/tmdb_credential_settings.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TmdbCredentials.resetForTest();
    dotenv.testLoad(fileInput: 'TMDB_READ_ACCESS_TOKEN=\nTMDB_API_KEY=\n');
  });

  Future<void> pumpSettings(
    WidgetTester tester, {
    VoidCallback? onSaved,
    TmdbService? service,
  }) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: SingleChildScrollView(
          child: TmdbCredentialSettings(
            userId: 'test-user',
            onSaved: onSaved,
            service: service,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('初始显示"没有可用凭证"', (tester) async {
    await pumpSettings(tester);
    expect(find.textContaining('当前没有可用凭证'), findsWidgets);
    expect(find.text('TMDB Read Access Token（v4）'), findsOneWidget);
    expect(find.text('保存凭证'), findsOneWidget);
    expect(find.text('测试凭证'), findsOneWidget);
  });

  testWidgets('填入 token 保存后状态变为使用个人凭证', (tester) async {
    var saved = 0;
    await pumpSettings(tester, onSaved: () => saved++);
    await tester.enterText(
        find.byType(TextField).first, 'my-personal-token-abcdef');
    await tester.tap(find.text('保存凭证'));
    await tester.pumpAndSettle();

    expect(saved, 1);
    expect(TmdbCredentials.isUserProvided, isTrue);
    final statusRow = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? '')
        .where((text) => text.contains('正在使用你的个人凭证'))
        .single;
    expect(statusRow, isNot(contains('my-personal-token-abcdef')));
    expect(statusRow, contains('…'));
  });

  testWidgets('清除后回到未配置状态', (tester) async {
    await pumpSettings(tester);
    await tester.enterText(find.byType(TextField).first, 'temp-token');
    await tester.tap(find.text('保存凭证'));
    await tester.pumpAndSettle();
    expect(TmdbCredentials.isUserProvided, isTrue);

    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(TmdbCredentials.isUserProvided, isFalse);
    expect(find.textContaining('当前没有可用凭证'), findsWidgets);
  });

  testWidgets('测试凭证直接验证输入，不会提前保存', (tester) async {
    final service = _FakeTmdbService('invalid_credentials');
    await pumpSettings(tester, service: service);
    await tester.enterText(find.byType(TextField).first, 'candidate-token');
    await tester.tap(find.text('测试凭证'));
    await tester.pumpAndSettle();

    expect(service.receivedToken, 'candidate-token');
    expect(TmdbCredentials.isUserProvided, isFalse);
    expect(find.text('凭证无效或没有 TMDB API 权限'), findsOneWidget);
  });

  testWidgets('测试成功显示通过状态且不修改凭证存储', (tester) async {
    final service = _FakeTmdbService(null);
    await pumpSettings(tester, service: service);
    await tester.enterText(find.byType(TextField).first, 'candidate-token');
    await tester.tap(find.text('测试凭证'));
    await tester.pumpAndSettle();

    expect(find.text('验证成功，凭证可用'), findsOneWidget);
    expect(TmdbCredentials.isUserProvided, isFalse);
  });

  testWidgets('眼睛按钮切换明文显示', (tester) async {
    await pumpSettings(tester);
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.obscureText, isTrue);
    await tester.tap(find.byTooltip('显示'));
    await tester.pumpAndSettle();
    final shown = tester.widget<TextField>(find.byType(TextField).first);
    expect(shown.obscureText, isFalse);
  });
}

class _FakeTmdbService extends TmdbService {
  _FakeTmdbService(this.result);

  final String? result;
  String? receivedToken;

  @override
  Future<String?> testCredentials({
    required String readAccessToken,
    required String apiKey,
  }) async {
    receivedToken = readAccessToken;
    return result;
  }
}
