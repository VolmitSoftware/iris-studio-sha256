import 'dart:io';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

class _Terrain implements RegionWorker {
  int groups = 0, cancelled = 0;
  @override
  bool get hasEngine => true;
  @override
  void cancelLiveRegion() => cancelled++;

  @override
  Future<Uint8List> liveRegion(
    Pack pack,
    int seed,
    int x,
    int z,
    Report report, {
    int chunks = 32,
  }) async {
    groups++;
    expect(chunks, 8);
    final doc = pack.read('regions/starter.json');
    final placed = doc['objects'] != null;
    final block = placed ? 'minecraft:gold_block' : 'minecraft:stone';
    // A single run from the floor to the roof for each column.
    final data = ByteData(26 + block.length + chunks * chunks * 256 * 4)
      ..setUint32(0, 0x49525331)
      ..setInt32(4, x)
      ..setInt32(8, z)
      ..setUint16(16, 16)
      ..setUint16(18, chunks)
      ..setUint32(20, 1)
      ..setUint16(24, block.length);
    return data.buffer.asUint8List()..setAll(26, block.codeUnits);
  }
}

class _Host extends StudioHost {
  final workers = <_Terrain>[];
  @override
  RegionWorker createBiomeWorker() {
    final worker = _Terrain();
    workers.add(worker);
    return worker;
  }

  @override
  bool get hasEngine => true;
  @override
  Future<String?> read(String key) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Placement compares independent complete regions, retains the original, and cancels both',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1600, 950);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _Host();
      final atlas = (await tester.runAsync(() => repositoryAtlas('..')))!;
      final schemas = Schemas(
        File('../app/lib/assets/schemas.zip').readAsBytesSync(),
      );
      final pack =
          (Creation(Foundation.blank)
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
      host.onKey!('D', false, false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      Future<void> tap(String name) async {
        final button = find.text(name, findRichText: true).last;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await tap('Placement');
      await tap('Place object');
      await tap('regions/starter.json');
      final placed = host.workers.last;
      expect(placed.groups, 16);
      await tap('Original');
      final original = host.workers.last;
      expect(original, isNot(same(placed)));
      expect(original.groups, 16);
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        find.textContaining('4194304 changed blocks', findRichText: true),
        findsOneWidget,
      );
      await tap('STILT');
      await tester.pump(const Duration(milliseconds: 60));
      expect(placed.groups, 32);
      expect(original.groups, 16);
      expect(original.cancelled, 0);
      await tap('Cancel');
      expect(placed.cancelled, 2);
      expect(original.cancelled, 1);
      expect(pack.read('regions/starter.json')['objects'], isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
