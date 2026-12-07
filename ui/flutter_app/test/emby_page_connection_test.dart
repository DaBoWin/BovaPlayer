import 'dart:async';
import 'dart:convert';

import 'package:bova_player_flutter/core/providers/theme_provider.dart';
import 'package:bova_player_flutter/emby_page.dart';
import 'package:bova_player_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response authenticated() => http.Response(
      jsonEncode({
        'AccessToken': 'fixture-token',
        'User': {'Id': 'fixture-user'}
      }),
      200,
      headers: {'content-type': 'application/json'},
    );

http.Response items() => http.Response('{"Items":[]}', 200);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, http.Client client,
      {EmbyServer? server, Locale locale = const Locale('zh')}) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        locale: locale,
        home: Builder(builder: (context) {
          return Scaffold(
            body: TextButton(
              child: const Text('Open saved source'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => EmbyPage(
                  initialServer: server ??
                      EmbyServer(
                        id: 'source-fixture',
                        name: 'yusen',
                        url: 'https://emby.example.test',
                        username: 'fixture-account',
                        password: 'private-fixture-password',
                      ),
                  embedded: true,
                  httpClient: client,
                  connectionTimeout: const Duration(milliseconds: 200),
                  requestTimeout: const Duration(milliseconds: 200),
                ),
              )),
            ),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open saved source'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> finishRouteAnimation(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  testWidgets('saved source immediately shows connecting and times out visibly',
      (tester) async {
    final response = Completer<http.Response>();
    final client = MockClient((_) => response.future);
    await open(tester, client);
    expect(find.text('正在连接 yusen'), findsOneWidget);
    expect(find.byKey(const ValueKey('emby-connection-back')), findsOneWidget);

    await finishRouteAnimation(tester);
    expect(find.text('无法连接 yusen'), findsOneWidget);
    expect(find.textContaining('等待服务器响应超时'), findsOneWidget);
    expect(find.byKey(const ValueKey('emby-connection-retry')), findsOneWidget);
    expect(find.textContaining('private-fixture-password'), findsNothing);

    response.complete(authenticated());
    await tester.pump();
    await tester.pump();
    expect(find.text('无法连接 yusen'), findsOneWidget,
        reason:
            'A late result from a timed-out attempt must not replace failure');
    expect(tester.takeException(), isNull);
  });

  testWidgets('503 is persistent server feedback and retry can recover',
      (tester) async {
    var authentications = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        authentications++;
        return authentications == 1 ? http.Response('', 503) : authenticated();
      }
      if (request.url.path.endsWith('/Latest')) return http.Response('[]', 200);
      return items();
    });
    await open(tester, client);
    await finishRouteAnimation(tester);
    expect(find.text('无法连接 yusen'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('emby-connection-retry')));
    await tester.tap(find.byKey(const ValueKey('emby-connection-retry')));
    await tester.pump();
    await tester.pump();
    expect(authentications, 2);
    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.text('无法连接 yusen'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('return during pending authentication ignores late results',
      (tester) async {
    final response = Completer<http.Response>();
    var requests = 0;
    final client = MockClient((_) {
      requests++;
      return response.future;
    });
    await open(tester, client);
    await tester.tap(find.byKey(const ValueKey('emby-connection-back')));
    await finishRouteAnimation(tester);
    response.complete(authenticated());
    await tester.pump();
    await tester.pump();
    expect(find.text('Open saved source'), findsOneWidget);
    expect(requests, 1, reason: 'Closed routes must not request the library');
    expect(tester.takeException(), isNull);
  });

  testWidgets('401 reports rejected credentials in the opened route',
      (tester) async {
    final client =
        MockClient((_) async => http.Response('private server body', 401));
    await open(tester, client);
    await finishRouteAnimation(tester);
    expect(find.textContaining('服务器未接受用户名或密码'), findsOneWidget);
    expect(find.textContaining('private server body'), findsNothing);
    expect(find.byKey(const ValueKey('emby-connection-retry')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'successful auth followed by failed Views does not show empty dashboard',
      (tester) async {
    final client = MockClient((request) async =>
        request.method == 'POST' ? authenticated() : http.Response('', 502));
    await open(tester, client);
    await finishRouteAnimation(tester);
    expect(find.textContaining('HTTP 502'), findsOneWidget);
    expect(find.text('暂无内容'), findsNothing);
    expect(find.byKey(const ValueKey('emby-connection-retry')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Views timeout is visible after authentication', (tester) async {
    final response = Completer<http.Response>();
    final client = MockClient((request) => request.method == 'POST'
        ? Future.value(authenticated())
        : response.future);
    await open(tester, client);
    expect(find.text('已连接，正在加载媒体库…'), findsOneWidget);
    await finishRouteAnimation(tester);
    expect(find.textContaining('等待服务器响应超时'), findsOneWidget);
    response.complete(items());
    await tester.pump();
    expect(find.textContaining('等待服务器响应超时'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'negotiated /emby API root also drives subsequent library requests',
      (tester) async {
    final paths = <String>[];
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/Users/AuthenticateByName')
        return http.Response('', 404);
      if (request.method == 'POST') return authenticated();
      if (request.url.path.endsWith('/Latest')) return http.Response('[]', 200);
      return items();
    });
    await open(tester, client);
    await finishRouteAnimation(tester);
    expect(paths, contains('/emby/Users/fixture-user/Views'));
    expect(paths, isNot(contains('/emby/emby/Users/fixture-user/Views')));
    expect(find.text('暂无内容'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'explicitly clicked credentials win over another account on the same URL',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'emby_servers': jsonEncode([
        {
          'id': 'other',
          'name': 'Other account',
          'url': 'https://emby.example.test',
          'username': 'other-user',
          'password': 'other-password'
        }
      ]),
    });
    String? username;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        username = (jsonDecode(request.body) as Map)['Username'] as String?;
        return authenticated();
      }
      if (request.url.path.endsWith('/Latest')) return http.Response('[]', 200);
      return items();
    });
    await open(tester, client);
    await finishRouteAnimation(tester);
    expect(username, 'fixture-account');
    expect(find.text('暂无内容'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('emby_servers')!) as List;
    expect(saved.map((item) => item['id']),
        containsAll(['source-fixture', 'other']));
    expect(tester.takeException(), isNull);
  });

  testWidgets('English connection failure is localized', (tester) async {
    final client = MockClient((_) async => http.Response('', 403));
    await open(tester, client, locale: const Locale('en'));
    await finishRouteAnimation(tester);
    expect(find.text('Cannot connect to yusen'), findsOneWidget);
    expect(find.textContaining('Access was denied (403)'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
