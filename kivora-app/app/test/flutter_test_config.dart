import 'dart:async';

import 'support/offline_fixtures.dart';

/// Runs before every test file: installs the sample data that only tests use.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  installOfflineFixtures();
  await testMain();
}
