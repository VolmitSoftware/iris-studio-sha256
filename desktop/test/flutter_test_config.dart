import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// flutter_test answers every request with 400. A clean checkout still has to
/// download the Minecraft textures these tests draw with.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  await testMain();
}
