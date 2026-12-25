import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// Also after a failure: what the test wrote down. The message itself gets lost on the way from a browser.
Future<void> main() => integrationDriver(
  writeResponseOnFailure: true,
  responseDataCallback: (data) async => stdout.writeln(data?['notes'] ?? 'no notes'),
);
