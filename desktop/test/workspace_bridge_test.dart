import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio_desktop/engine.dart';

void main() {
  late Directory root;
  late String executable;
  late String home;
  late File pointer;

  setUp(() {
    root = Directory.systemTemp.createTempSync('studio-bridge-');
    final String contents = '${root.path}/desktop/build/macos/Build/Products/Debug/studio.app/Contents';
    executable = '$contents/MacOS/studio';
    home = '$contents/MacOS/../Resources/engine';
    File('${root.path}/build/engine.test/lib/studio-objects.jar').createSync(recursive: true);
    pointer = File('${root.path}/build/engine-path')..writeAsStringSync('${root.path}/build/engine.test\n');
  });

  tearDown(() {
    Process.runSync('chmod', ['600', pointer.path]);
    root.deleteSync(recursive: true);
  });

  test('a debug build prefers the bridge from its checkout', () {
    expect(workspaceBridge(executable, home), '${root.path}/build/engine.test/lib/studio-objects.jar');
  });

  test('a debug build uses its own bridge when the sandbox blocks the checkout', () {
    Process.runSync('chmod', ['000', pointer.path]);
    expect(pointer.existsSync(), isTrue);
    expect(workspaceBridge(executable, home), isNull);
  });

  test('an installed build ignores the checkout', () {
    expect(workspaceBridge('/Applications/Iris Studio.app/Contents/MacOS/studio', home), isNull);
  });
}
