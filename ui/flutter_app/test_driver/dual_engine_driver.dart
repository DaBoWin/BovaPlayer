import 'package:integration_test/integration_test_driver.dart';

// Host-side driver only. Keeping the application target as its real entrypoint
// lets desktop_multi_window child engines execute main without a test listener.
// Persist reportData on failures too, including original errors and cleanup.
Future<void> main() => integrationDriver(writeResponseOnFailure: true);
