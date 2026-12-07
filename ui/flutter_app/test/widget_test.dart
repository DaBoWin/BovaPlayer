import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bova_player_flutter/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(fileInput: 'ENVIRONMENT=test\nENABLE_ANALYTICS=false');
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'TOKEN',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
  });

  tearDownAll(() async => Supabase.instance.dispose());

  testWidgets('BovaPlayer renders its real unauthenticated application shell',
      (tester) async {
    await tester.pumpWidget(const BovaPlayerApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'BovaPlayer');
    expect(find.byType(AuthWrapper), findsOneWidget);
    expect(tester.takeException(), isNull);
    // No obsolete Flutter counter/MyApp assumptions and no live cloud login.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
