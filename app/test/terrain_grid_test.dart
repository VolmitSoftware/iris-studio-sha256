import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

void main() {
  final noise = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
  Creation draft() => Creation(Foundation.blank)
    ..name = 'Height study'
    ..key = 'study'
    ..low = 24
    ..high = 108;
  test(
    'bank slope, shore depth and width stay in blocks at each zoom',
    () async {
      const size = 320;
      final course = WaterSketch({}).column(
        {},
        {
          'bankBand': 64,
          'bankStyle': 'LINEAR',
          'materials': {
            'bank': {
              'palette': [
                {'block': 'dirt'},
              ],
            },
            'shore': {
              'palette': [
                {'block': 'sand'},
              ],
            },
            'shoreDepth': 4,
          },
        },
        1,
        3,
        1,
      );
      final cells = List<WaterColumn?>.filled(size * size, null);
      for (int i = 0; i < size; i++) {
        cells[i * size] = course;
      }
      for (final scale in [.25, .5, 1.0, 2.0]) {
        final heights = Int32List(cells.length)..fillRange(0, cells.length, 84);
        final coats = Uint8List(cells.length);
        await sketchBanks(
          cells,
          Int32List(cells.length)..fillRange(0, cells.length, 20),
          heights,
          {
            'deformation': {'bankSlope': 1},
          },
          () => true,
          scale: scale,
          paint: (i, palette, depth) => coats[i] = depth,
        );
        for (int x = 2; x <= 68; x += 2) {
          final i = size + (x / scale).round();
          expect(heights[i], 20 + x.clamp(0, 64), reason: 'X $x zoom $scale');
          expect(
            coats[i],
            x <= 2
                ? 4
                : x <= 64
                ? 1
                : 0,
          );
        }
      }
    },
  );

  test(
    'fractional zoom aligns the tiled terrain with Rivers at every seam',
    () async {
      final source = draft().build();
      final pack = source.write(source.dimension, {
        ...source.read(source.dimension),
        'hydrology': {
          'enabled': true,
          'density': 1,
          'climate': {'enabled': false},
        },
      });
      const r = MapRequest('RIVER', x: -256, z: 256, size: 256, scale: 1.45);
      final rivers = sketch(pack, r, 1337);
      final dim = pack.read(pack.dimension);
      final grid = await sampleTerrainGrid(
        pack,
        1337,
        r,
        WorldHeight.read(dim, pack),
        dim,
        () => true,
        noise: noise,
      );
      expect(rivers.shares, isNotEmpty);
      for (int i = 0; i < grid.courses.length; i++) {
        if (grid.courses[i]?.feature !=
            rivers.at(i % r.size, i ~/ r.size)?.id) {
          fail('Channel mismatch at pixel $i');
        }
      }
    },
  );

  test('generator seed edits survive export, preserve layer offsets and change terrain', () async {
    final design = draft();
    const path = 'generators/terrain.json';
    final first = design.build();
    design.seed = 12345;
    final second = Pack.unzip(design.build().zip());
    expect(first.read(path)['composite'], second.read(path)['composite']);
    expect(second.read(path)['seed'], 12345);
    const request = MapRequest(
      'HEIGHT',
      size: 128,
      x: -67,
      z: 509,
      scale: 1.45,
    );
    final a = await estimateTerrainMap(
      first,
      1337,
      request,
      () => true,
      noise: noise,
    );
    final b = await estimateTerrainMap(
      second,
      1337,
      request,
      () => true,
      noise: noise,
    );
    expect(a.heights, isNot(orderedEquals(b.heights!)));
    final again = await estimateTerrainMap(
      first,
      1337,
      request,
      () => true,
      noise: noise,
    );
    expect(again.heights, orderedEquals(a.heights!));
    expect(again.image, orderedEquals(a.image));
  });

  test('changing the camera interrupts the terrain calculation', () async {
    var calls = 0;
    await expectLater(
      estimateTerrainMap(
        draft().build(),
        1337,
        const MapRequest('HEIGHT', size: 512),
        () => ++calls < 3,
        noise: noise,
      ),
      throwsFormatException,
    );
    expect(calls, 3);
  });
}
