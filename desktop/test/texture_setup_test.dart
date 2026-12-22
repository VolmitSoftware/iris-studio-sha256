import 'dart:async';
import 'dart:io';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/studio.dart' show studioTextureSetup;
import 'package:iris_studio_desktop/texture_setup.dart';
import 'package:iris_studio_desktop/textures.dart';

class _Textures extends TextureSource {
  _Textures() : super(Directory.systemTemp);
  final first = Completer<DesktopTextures>();
  int requests = 0;

  @override
  Future<DesktopTextures> automatic() async {
    if (++requests == 1) return first.future;
    return DesktopTextures(blocks, {}, 'recovered');
  }
}

void main() {
  testWidgets('loading, offline failure and retry use the same Studio shell', (
    tester,
  ) async {
    final textures = _Textures();
    DesktopTextures? loaded;
    await tester.pumpWidget(
      TextureSetup(textures, (result) => loaded = result),
    );
    await tester.pump();
    expect(
      find.textContaining('Loading Minecraft Java', findRichText: true),
      findsOneWidget,
    );
    textures.first.completeError(const SocketException('offline'));
    await tester.pumpAndSettle();
    expect(
      find.text('Block textures unavailable', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(textures.requests, 2);
    expect(loaded?.label, 'recovered');
  });

  testWidgets('resource pack option stays reachable in a narrow light window', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(280, 160);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool opened = false;
    await tester.pumpWidget(
      ArcaneApp(
        child: studioTextureSetup(
          dark: false,
          status: '',
          error: 'The selected resource pack could not be read.',
          choose: () => opened = true,
          retry: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final choose = find.text('Choose resource pack', findRichText: true).first;
    await tester.ensureVisible(choose);
    await tester.tap(choose);
    await tester.pump();
    expect(opened, isTrue);
  });
}
