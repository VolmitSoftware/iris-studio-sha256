import 'dart:async';
import 'dart:io';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

class _Host extends StudioHost {
  final requests = <Completer<List<Model>>>[];
  @override
  bool get hasEngine => true;
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<List<Model>> models(Pack pack, String key, {Report? report}) {
    final request = Completer<List<Model>>();
    requests.add(request);
    return request.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'comparison renders automatically and ignores a superseded engine result',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _Host();
      final atlas = (await tester.runAsync(() => repositoryAtlas('..')))!;
      final schemas = Schemas(
        File('../app/lib/assets/schemas.zip').readAsBytesSync(),
      );
      final pack =
          (Creation(Foundation.overworld)
                ..key = 'test'
                ..name = 'Test'
                ..trees = true)
              .build();
      final slots = nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..register(terrainSlot, NativeTerrain.new);
      await tester.pumpWidget(
        ArcaneApp(
          slots: slots,
          child: Studio(atlas, schemas, host, initialPack: pack),
        ),
      );
      Future<void> view(String key) async {
        host.onKey!(key, false, false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
      }

      await view('F2');
      expect(host.requests, hasLength(1));
      expect(find.byType(NativeTerrain), findsNWidgets(2));
      await view('F5');
      await view('F2');
      expect(host.requests, hasLength(2));
      List<Model> sample(String block) => [
        Model()..voxels.add((x: 0, y: 0, z: 0, block: block)),
      ];
      host.requests.last.complete(sample('minecraft:gold_block'));
      await tester.pump();
      host.requests.first.complete(sample('minecraft:iron_block'));
      await tester.pump();
      expect(
        find.text('minecraft:gold_block', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('minecraft:iron_block', findRichText: true),
        findsNothing,
      );
      expect(host.requests, hasLength(2));
      tester.view.physicalSize = const Size(1760, 990);
      await view('D');
      expect(find.text('Hierarchy', findRichText: true), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
