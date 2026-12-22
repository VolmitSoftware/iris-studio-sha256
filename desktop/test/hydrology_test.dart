import 'dart:async';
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
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

class _WaterHost extends StudioHost implements MapWorker {
  final requests =
      <({int seed, MapRequest grid, Completer<WorldMap> response})>[];
  int disposed = 0;
  int groups = 0;
  Completer<void>? lastTile;
  Pack? terrainSource;
  final tiles = <(int, int)>{};
  @override
  Future<Uint8List> liveRegion(
    Pack pack,
    int seed,
    int x,
    int z,
    Report report, {
    int chunks = 32,
  }) async {
    terrainSource = pack;
    groups++;
    if (groups == 16 && lastTile != null) await lastTile!.future;
    tiles.add((x, z));
    // A single run starting at zero in each column of this water tile.
    const block = 'water';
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

  @override
  bool get hasEngine => true;
  @override
  Future<String?> read(String key) async => null;
  @override
  MapWorker createMapWorker() => this;
  @override
  void cancelLiveRegion() => cancel();
  @override
  void cancel() {
    disposed++;
  }

  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    final response = Completer<WorldMap>();
    requests.add((seed: seed, grid: request, response: response));
    return response.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'Biome picker keeps the native region alive and only commits water on create',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1290, 805);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _WaterHost();
      final pack =
          (Creation(Foundation.blank)
                ..key = 'fen'
                ..name = 'Fen')
              .build();
      final atlas = (await tester.runAsync(() => repositoryAtlas('..')))!;
      final schemas = Schemas(
        File('../app/lib/assets/schemas.zip').readAsBytesSync(),
      );
      final slots = nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..register(switchSlot, NativeSwitch.new)
        ..register(terrainSlot, NativeTerrain.new);
      await tester.pumpWidget(
        ArcaneApp(
          slots: slots,
          child: Studio(atlas, schemas, host, initialPack: pack),
        ),
      );
      Future<void> tap(String name) async {
        final button = find.text(name, findRichText: true).last;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump();
      }

      host.onKey!('9', false, false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tap('regions/starter');
      await tap('Create biome');
      final groups = host.groups;
      expect(groups, greaterThanOrEqualTo(16));
      await tap('Water policy');
      expect(host.groups, groups);
      await tap('Wetlands');
      await tap('Enable hydrology in fen');
      final sample = host.terrainSource!;
      expect(sample.read(sample.dimension)['hydrology']['enabled'], true);
      expect(
        sample.read(
          'biomes/studio-preview.json',
        )['hydrologyPolicy']['pondDensity'],
        2.5,
      );
      await tap('Cancel');
      await tap('Create biome');
      expect(host.terrainSource!.read(sample.dimension)['hydrology'], isNull);
      expect(pack.files, hasLength(4));
      tester.view.physicalSize = const Size(728, 620);
      await tester.pump();
      await tap('Water policy');
      await tap('Headwaters');
      await tap('Cancel');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'Wizard carries a measured region from height to water, caves and review',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1480, 960);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _WaterHost();
      final atlas = (await tester.runAsync(() => repositoryAtlas('..')))!;
      final schemas = Schemas(
        File('../app/lib/assets/schemas.zip').readAsBytesSync(),
      );
      const key = ValueKey('sample-height');
      final slots = nativeSlots()
        ..register(
          surfaceSlot,
          (surface) => surface.label == 'Height map'
              ? KeyedSubtree(key: key, child: desktopSurface(surface))
              : desktopSurface(surface),
        )
        ..register(terrainSlot, NativeTerrain.new);
      await tester.pumpWidget(
        ArcaneApp(slots: slots, child: Studio(atlas, schemas, host)),
      );
      Future<void> wait() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      Future<void> choose(String name) async {
        final button = find.text(name, findRichText: true).first;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await wait();
      }

      await wait();
      await choose('Create dimension');
      await tester.enterText(find.byType(EditableText).first, 'Highlands');
      await wait();
      await choose('Geography');
      final first = host.requests.single;
      final r = first.grid;
      expect(
        (r.layer, r.size, r.x, r.z, r.scale, r.shading),
        ('HEIGHT', 512, 256, 256, 6.0, true),
      );
      final pack =
          (Creation(Foundation.blank)
                ..key = 'highlands'
                ..name = 'Highlands')
              .build();
      first.response.complete(sketch(pack, r, first.seed));
      await wait();
      final rect = tester.getRect(find.byKey(key));
      await tester.dragFrom(
        rect.centerLeft + Offset(rect.width * .27, -rect.height * .04),
        Offset(rect.width * .05, rect.height * .08),
      );
      await wait();
      final selected = find.textContaining('Selection ·', findRichText: true);
      expect(selected, findsOneWidget);
      expect(
        find.textContaining('open region -1, 0', findRichText: true),
        findsOneWidget,
      );
      await choose('Biomes');
      final stale = host.requests.last;
      expect(stale.grid.layer, 'BIOME_LAND');
      await choose('Sea');
      final sea = host.requests.last;
      expect(sea.grid.layer, 'BIOME_SEA');
      expect(host.disposed, greaterThan(0));
      sea.response.complete(sketch(pack, sea.grid, sea.seed));
      await wait();
      stale.response.complete(sketch(pack, stale.grid, stale.seed));
      await wait();
      expect(selected, findsOneWidget);
      await choose('Water');
      final rivers = host.requests.last;
      expect(
        (rivers.grid.layer, rivers.grid.scale, rivers.grid.water),
        ('RIVER', 6.0, true),
      );
      rivers.response.complete(sketch(pack, rivers.grid, rivers.seed));
      await wait();
      expect(selected, findsOneWidget);
      await choose('3D');
      expect(host.groups, 16);
      final beforeReturn = host.disposed;
      await choose('Map');
      final recorded = host.requests.last;
      expect(recorded.grid.matches(rivers.grid), isTrue);
      expect(recorded.response, isNot(same(rivers.response)));
      recorded.response.complete(sketch(pack, recorded.grid, recorded.seed));
      await wait();
      expect(selected, findsOneWidget);
      await choose('3D');
      expect(host.disposed, beforeReturn);
      expect(host.groups, 16);
      expect(host.tiles, {
        for (int x = -32; x < 0; x += 8)
          for (int z = 0; z < 32; z += 8) (x, z),
      });
      await choose('Underground');
      await choose('Region caves');
      expect(
        find.textContaining('No enclosed air', findRichText: true),
        findsOneWidget,
      );
      await choose('Terrain');
      expect(host.groups, 16);
      await choose('Review');
      expect(host.groups, 16);
      expect(
        find.textContaining('Region -1, 0', findRichText: true),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'Rivers streams a native MCA, hides empty provisional plans and isolates the editor',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1460, 940);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _WaterHost();
      final pack =
          (Creation(Foundation.overworld)
                ..key = 'water'
                ..name = 'Water'
                ..rivers = true)
              .build();
      final atlas = (await tester.runAsync(() => repositoryAtlas('..')))!;
      final schemas = Schemas(
        File('../app/lib/assets/schemas.zip').readAsBytesSync(),
      );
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
        await tester.pump(const Duration(milliseconds: 30));
      }

      await view('4');
      final first = host.requests.single;
      expect(first.seed, 1337);
      final r = first.grid;
      expect(
        (r.layer, r.size, r.x, r.z, r.scale),
        ('RIVER', 512, 256, 256, 1.0),
      );
      final image = sketch(pack, r, first.seed);
      final labels = ByteData(2 * r.size * r.size)..setInt16(0, 1);
      WorldMap result(bool complete) =>
          WorldMap(r, image.image, labels, image.subjects, complete: complete);
      first.response.complete(
        WorldMap(
          r,
          image.image,
          ByteData(labels.lengthInBytes),
          image.subjects,
          complete: false,
        ),
      );
      await tester.pump();
      expect(host.requests, hasLength(2));
      expect(find.text('Water features', findRichText: true), findsNothing);
      host.requests.last.response.complete(result(false));
      await tester.pump();
      expect(host.requests, hasLength(3));
      await tester.pump();
      expect(find.text('Water features', findRichText: true), findsOneWidget);
      expect(find.textContaining('so far', findRichText: true), findsOneWidget);
      host.requests.last.response.complete(result(false));
      await tester.pump();
      expect(host.requests, hasLength(4));
      host.requests.last.response.complete(result(true));
      await tester.pump();
      await tester.pump();
      expect(find.text('Water features', findRichText: true), findsOneWidget);
      expect(find.textContaining('so far', findRichText: true), findsNothing);
      host.lastTile = Completer<void>();
      await view('5');
      await tester.pump(const Duration(milliseconds: 400));
      expect(host.groups, 16);
      await view('4');
      // The surface plan is still current. Finishing the last tile should
      // refresh the visible map once, without another navigation.
      expect(host.requests, hasLength(4));
      host.lastTile!.complete();
      await tester.pump();
      await tester.pump();
      expect(host.requests, hasLength(5));
      expect(host.requests.last.grid.matches(r), isTrue);
      final pools = ByteData(labels.lengthInBytes)..setInt16(0, 10);
      host.requests.last.response.complete(
        WorldMap(r, image.image, pools, {
          ...image.subjects,
          10: const MapSubject(10, 0x4488ff, 'water/cave_pool', 'Cave pool'),
        }),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Cave pool', findRichText: true), findsOneWidget);
      await view('4');
      expect(host.requests, hasLength(5));
      await view('H');
      expect(find.byType(NativeTerrain), findsOneWidget);
      await tester.tap(find.text('Map', findRichText: true).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(host.requests, hasLength(6));
      expect(host.requests.last.grid.layer, 'RIVER');
      final beforeTerrain = host.disposed;
      await tester.tap(find.text('3D', findRichText: true).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(host.disposed, beforeTerrain);
      host.requests.last.response.complete(result(false));
      await tester.pump();
      expect(host.requests, hasLength(6));
      expect(host.groups, 32);
      expect(find.byType(NativeTerrain), findsOneWidget);
      expect(
        find.textContaining('Region 0, 0', findRichText: true),
        findsOneWidget,
      );
      for (final mode in ['Region caves', '3D']) {
        await tester.tap(find.text(mode, findRichText: true).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(host.groups, 32);
        expect(host.disposed, beforeTerrain);
        expect(find.byType(NativeTerrain), findsOneWidget);
        expect(
          find.textContaining('No enclosed air', findRichText: true),
          mode == 'Region caves' ? findsOneWidget : findsNothing,
        );
      }
      await tester.tap(find.text('Map', findRichText: true).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(host.requests, hasLength(7));
      final returned = host.requests.last.grid;
      expect(
        (returned.layer, returned.x, returned.z, returned.scale),
        ('RIVER', 256, 256, 1),
      );
      await view('F5');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(host.disposed, greaterThan(beforeTerrain));
    },
  );
}
