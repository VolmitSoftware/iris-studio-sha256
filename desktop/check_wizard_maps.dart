import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/preview_map.dart';

import 'lib/engine.dart';
import 'lib/river_jobs.dart';

/// Compare the height panel, preview transport and actual generated blocks.
Future<void> main() async {
  final parent = Engine(File('../build/engine-path').readAsStringSync().trim());
  final worker = GeographyWorker(parent);
  const seed = 1337;
  try {
    for (final floor in [-64, 0, -128]) {
      final pack =
          (Creation(Foundation.blank)
                ..key = 'plain'
                ..name = 'Plain'
                ..floor = floor
                ..low = 32
                ..high = 32)
              .build();
      const request = MapRequest(
        'HEIGHT',
        size: 512,
        x: -256,
        z: 256,
        scale: 1,
        water: false,
        borders: false,
      );
      final map = await worker.map(pack, seed, request);
      final linked = PreviewMap.decode(
        PreviewMap.encode(map, seed),
        request,
        seed,
      );
      final chunk = await worker.engine.generate(pack, seed, -16, 16);
      final y = chunk.minY + chunk.surface(0, null);
      final selection = linked.measure(const MapBounds(256, 256, 272, 272));
      if (y != 95 ||
          map.visible.levels[y] != 512 * 512 ||
          selection.levels[y] != 256 ||
          selection.mean != y ||
          linked.regionAt(selection.box) != (-1, 0)) {
        throw StateError(
          'Floor $floor, actual Y $y, rendered ${map.visible.levels}, linked ${selection.levels}',
        );
      }
      stdout.writeln(
        'Floor $floor, all 262144 samples and linked selection match generated Y $y',
      );
    }
    final terrain = Creation(Foundation.blank)
      ..name = 'Rolling'
      ..key = 'rolling'
      ..low = 32
      ..high = 108;
    const elevation = MapRequest(
      'HEIGHT',
      size: 512,
      x: -256,
      z: 256,
      scale: 1,
      water: false,
      borders: false,
    );
    final first = await worker.map(terrain.build(), seed, elevation);
    terrain.seed = 12345;
    final changed = await worker.map(terrain.build(), seed, elevation);
    var different = 0;
    for (int i = 0; i < 512 * 512; i++) {
      if (first.heights![i] != changed.heights![i]) different++;
    }
    stdout.writeln('Generator seed changed $different of 262144 heights');
    if (different == 0) throw StateError('The seed change had no effect');
    final draft = Creation(Foundation.blank)
      ..name = 'Valley'
      ..key = 'valley'
      ..landShare = 1
      ..regions.add('east')
      ..biomes['tundra'] = Foundation.frozen
      ..assignments['starter'] = {'starter'}
      ..assignments['east'] = {'tundra'};
    final pack = draft.build();
    for (final layer in ['REGION', 'BIOME_LAND', 'BIOME', 'BIOME_SEA']) {
      final map = await worker.map(
        pack,
        seed,
        MapRequest(
          layer,
          size: 512,
          x: -256,
          z: 256,
          scale: 12,
          water: false,
          borders: false,
          shading: false,
        ),
      );
      final paths = map.shares.map((v) => v.subject.path).toSet();
      if (!map.exact ||
          !map.complete ||
          paths.isEmpty ||
          layer == 'REGION' && !paths.contains('regions/east.json') ||
          layer == 'BIOME_LAND' && !paths.contains('biomes/tundra.json')) {
        throw StateError('Unexpected $layer assignments $paths');
      }
      stdout.writeln('$layer $paths');
    }
  } finally {
    await worker.engine.close();
    await parent.close();
  }
}
