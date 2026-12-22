import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_geography.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

class _Worker implements MapWorker, RegionWorker {
  @override
  bool hasEngine = true;
  int closed = 0;
  final calls =
      <
        ({Pack source, int seed, MapRequest grid, Completer<WorldMap> result})
      >[];
  @override
  void cancel() => closed++;
  @override
  void cancelLiveRegion() => cancel();
  @override
  Future<Uint8List> liveRegion(
    Pack pack,
    int seed,
    int x,
    int z,
    Report report, {
    int chunks = 32,
  }) => throw StateError('Unexpected native terrain');
  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    final result = Completer<WorldMap>();
    calls.add((source: pack, seed: seed, grid: request, result: result));
    return result.future;
  }

  WorldMap reply(int index, {bool complete = true}) {
    final call = calls[index];
    final frame = WorldMap(call.grid, Uint8List(0), ByteData(2 * 512 * 512), {
      0: const MapSubject(0, 0x3388bb, 'water/stream', 'Stream'),
    }, complete: complete);
    call.result.complete(frame);
    return frame;
  }
}

void main() {
  final pack =
      (Creation(Foundation.blank)
            ..key = 'water'
            ..name = 'Water')
          .build();
  const file = 'regions/starter.json';
  late _Worker worker;
  late LiveGeography preview;
  Future<void> pump() => Future<void>.delayed(Duration.zero);
  setUp(() {
    worker = _Worker();
    preview = LiveGeography(worker, file, -1, -33, delay: Duration.zero);
  });
  tearDown(() => preview.dispose());

  test(
    'biome materials, Rivers and 3D share the selected seed and region',
    () async {
      preview.dispose();
      preview = LiveGeography(
        worker,
        'biomes/starter.json',
        -1,
        -33,
        delay: Duration.zero,
      );
      preview.follow(pack, 7);
      expect(preview.in3D, isTrue);
      final terrain = preview.terrain.input!;
      expect((terrain.x, terrain.z), (-32, -64));
      expect(terrain.pack.read(pack.dimension)['focus'], 'starter');
      preview.select(GeographyLayer.layers);
      expect(preview.materialLayers!.voxels, isNotEmpty);
      expect(preview.availableLayers, isNot(contains(GeographyLayer.biomes)));
      preview.nextSeed();
      preview.select(GeographyLayer.rivers);
      await pump();
      expect(preview.materialLayers, isNull);
      final call = worker.calls.single;
      expect(call.source, same(terrain.pack));
      expect((call.grid.x, call.grid.z, call.seed), (-256, -768, 8));
      worker.reply(0);
      await pump();
      preview.select(GeographyLayer.terrain);
      expect(preview.terrain.input, (
        pack: terrain.pack,
        seed: 8,
        x: -32,
        z: -64,
      ));
      preview.select(GeographyLayer.layers);
      preview.follow(pack.remove('biomes/starter.json'), 7);
      expect(preview.materialLayers, isNull);
      expect(preview.error, contains('Missing preview resource'));
    },
  );
  test('switching between biome and region retains the map and ignores stale water', () async {
    preview.dispose();
    preview = LiveGeography(
      worker,
      'biomes/starter.json',
      -1,
      1,
      delay: Duration.zero,
    );
    preview.follow(pack, 13);
    preview.select(GeographyLayer.rivers);
    await pump();
    preview.follow(pack, 13, region: file);
    await pump();
    final context = worker.calls.last;
    expect(context.source.read(pack.dimension)['focusRegion'], 'starter');
    expect(context.source.read(pack.dimension)['focus'], isNull);
    expect(context.grid.matches(worker.calls.first.grid), isTrue);
    final frame = worker.reply(1);
    await pump();
    worker.reply(0);
    await pump();
    expect(preview.frame, same(frame));
    expect(preview.availableLayers, contains(GeographyLayer.biomes));
    preview.select(GeographyLayer.biomes);
    preview.follow(pack, 13);
    expect(preview.in3D, isTrue);
    expect(
      preview.terrain.input!.pack.read(pack.dimension)['focus'],
      'starter',
    );
    expect(pack.read(pack.dimension)['focus'], isNull);
  });
  test(
    'pan and layer changes ignore old results and use one focused source',
    () async {
      preview.follow(pack, 1337);
      await pump();
      expect(preview.area, (x: -256, z: -768, span: 512.0));
      final source = worker.calls.single.source;
      expect(source.read(source.dimension)['focusRegion'], 'starter');
      preview.move((x: 0, z: 0, span: 32768));
      preview.select(GeographyLayer.rivers);
      await pump();
      final call = worker.calls.last;
      expect(call.source, same(source));
      expect(
        (call.grid.layer, call.grid.scale, call.grid.water),
        ('RIVER', 16.0, true),
      );
      final frame = worker.reply(1);
      await pump();
      worker.calls.first.result.completeError(StateError('stale error'));
      await pump();
      expect(preview.frame, same(frame));
      expect(preview.error, isNull);
      preview.select(GeographyLayer.rivers);
      preview.follow(pack, 1337);
      await pump();
      expect(worker.calls, hasLength(2));
      preview.move((x: 1048, z: -518, span: 512));
      expect(preview.target(null), (2, -2));
      expect(preview.target(const MapBounds(255, 255, 256, 256)), (-1, -1));
      preview.select(
        GeographyLayer.terrain,
        selection: const MapBounds(255, 255, 256, 256),
      );
      expect(preview.area, (x: -256, z: -256, span: 512.0));
      expect(preview.terrain.input!.pack, same(source));
      preview.select(GeographyLayer.rivers);
      await pump();
      expect(worker.calls.last.grid.scale, 1);
      expect(worker.calls.last.grid.x, -256);
      expect(worker.closed, 1);
    },
  );
  test(
    'incomplete maps can retry and a deleted resource rejects late results',
    () async {
      preview.follow(pack, 7);
      await pump();
      worker.reply(0, complete: false);
      await pump();
      expect(preview.pending, isFalse);
      expect(preview.retryable, isTrue);
      preview.select(preview.layer);
      await pump();
      expect(worker.calls, hasLength(2));
      preview.follow(pack.remove(file), 7);
      worker.reply(1);
      await pump();
      expect(preview.error, contains('Missing preview resource'));
      expect(preview.frame, isNull);
      preview.follow(pack, 7);
      await pump();
      worker.reply(2);
      await pump();
      expect(preview.frame!.complete, isTrue);
      expect(preview.error, isNull);
    },
  );
  test(
    'changing seed during a progressive frame stops the old poll loop',
    () async {
      preview.follow(pack, 11);
      preview.select(GeographyLayer.rivers);
      await pump();
      final frame = worker.reply(0, complete: false);
      await pump();
      expect(preview.frame, same(frame));
      expect(preview.pending, isTrue);
      preview.nextSeed();
      worker.reply(1, complete: false);
      await pump();
      expect(worker.calls.map((c) => c.seed), [11, 11, 12]);
      final current = worker.reply(2);
      await pump();
      expect(preview.frame, same(current));
      expect(preview.pending, isFalse);
    },
  );
  test(
    'offline previews report estimates and keep negative world coordinates',
    () async {
      worker.hasEngine = false;
      preview.follow(pack, 19);
      preview.select(GeographyLayer.rivers);
      await pump();
      expect(preview.frame!.exact, isFalse);
      expect(preview.frame!.regionAt(null), (-1, -2));
      expect(preview.frame!.shares, isEmpty);
      expect(worker.calls, isEmpty);
    },
  );
}
