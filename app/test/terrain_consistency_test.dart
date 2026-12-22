import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:test/test.dart';

void main() {
  final noise = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
  Creation draft() => Creation(Foundation.blank)
    ..name = 'Height study'
    ..key = 'study'
    ..low = 24
    ..high = 108;
  test('height field and 3D agree on ground, including water beds, in a western region', () async {
    final source =
        (draft()
              ..floor = -128
              ..rivers = true
              ..waterDensity = 1
              ..sea = 44
              ..landShare = 1
              ..regions.add('east')
              ..biomes['sand'] = Foundation.desert
              ..assignments['starter'] = {'starter'}
              ..assignments['east'] = {'sand'})
            .build();
    // Keep this fixture wet even when the default climate chooses a dry zone.
    final pack = source.write(source.dimension, {
      ...source.read(source.dimension),
      'decorate': false,
      'hydrology': {
        'enabled': true,
        'density': 1,
        'climate': {'enabled': false},
      },
    });
    const request = MapRequest('HEIGHT', x: -256, z: 256, size: 512, scale: 1);
    final frame = await estimateTerrainMap(
      pack,
      1337,
      request,
      () => true,
      noise: noise,
    );
    final rivers = sketch(
      pack,
      const MapRequest('RIVER', x: -256, z: 256, size: 512, scale: 1),
      1337,
    );
    final volume = await estimateRegion(
      (pack: pack, x: -32, z: 0, seed: 1337),
      () => true,
      noise: noise,
    );
    expect(frame.exact, isFalse);
    final ys = frame.heights!;
    int wet = 0;
    for (int i = 0; i < ys.length; i++) {
      final x = i % 512, z = i ~/ 512, y = ys[i];
      final base = volume.block(x, z, y);
      final cover = volume.block(x, z, y + 1);
      if (base == 'minecraft:air' || base == 'minecraft:water') {
        fail('Missing bed at $x $z Y $y');
      }
      final mapped = rivers.at(x, z) != null;
      if (mapped) wet++;
      if (cover != (mapped ? 'minecraft:water' : 'minecraft:air')) {
        fail(
          'Expected ${mapped ? "water" : "air"} over $x $z Y $y but found $cover',
        );
      }
    }
    expect(wet, greaterThan(100));
    expect(frame.shares.length, greaterThan(1));
    expect(ys.toSet().length, greaterThan(10));
    expect(frame.regionAt(const MapBounds(0, 0, 1, 1)), (-1, 0));
  });
  Creation blank() => Creation(Foundation.blank)
    ..key = 'coast'
    ..name = 'Caldera coast';

  MapRequest area(String layer) => MapRequest(
    layer,
    size: 512,
    scale: 1,
    x: 256,
    z: 256,
    water: false,
    shading: false,
    borders: false,
  );
  Future<WorldMap> frame(Pack p, String layer) =>
      estimateTerrainMap(p, 1337, area(layer), () => true, noise: noise);
  test(
    'Rivers, Surface and Height match 3D on the lava coast and inland',
    () async {
      final design = blank()
        ..low = 8
        ..high = 54
        ..landShare = .6
        ..customCoast = true
        ..fluid = 'lava'
        ..shoreMaterial = 'Sandstone'
        ..shallowDepth = 9
        ..deepDepth = 31
        ..beachWidth = 7
        ..regionClimates['starter'] = 'Tropical'
        ..rivers = true
        ..waterDensity = 1;
      final p = Pack.unzip(design.build().zip());
      final rivers = await frame(p, 'RIVER');
      final surface = await frame(p, 'BIOME');
      final heights = (await frame(p, 'HEIGHT')).heights!;
      final volume = await estimateRegion(
        (pack: p, seed: 1337, x: 0, z: 0),
        () => true,
        noise: noise,
      );
      int ocean = 0, fresh = 0, beach = 0;
      for (int i = 0; i < heights.length; i++) {
        final x = i % 512, z = i ~/ 512, h = heights[i];
        final cover = volume.block(x, z, h + 1);
        final mapped = rivers.at(x, z) != null;
        if (mapped != (cover == 'minecraft:water')) {
          fail('River mismatch at $x $z Y $h, got $cover');
        }
        if (mapped) {
          fresh++;
          continue;
        }
        if (h < design.sea) {
          ocean++;
          if (cover != 'minecraft:lava' ||
              volume.block(x, z, design.sea) != 'minecraft:lava') {
            fail('Missing lava at $x $z');
          }
        } else if (cover != 'minecraft:air') {
          fail('Unexpected block on land at $x $z Y $h');
        }
        if (surface.at(x, z)?.path == 'biomes/coast/shore.json') {
          beach++;
          if (!{
            'minecraft:sand',
            'minecraft:suspicious_sand',
          }.contains(volume.block(x, z, h))) {
            fail('Missing beach at $x $z');
          }
        }
      }
      expect([ocean, fresh, beach], everyElement(greaterThan(100)));
      expect(
        rivers.shares.fold<double>(0, (s, row) => s + row.fraction),
        closeTo(fresh / 262144, 1e-10),
      );
      design.beachWidth = 0;
      final narrow = await frame(design.build(), 'BIOME');
      double shore(WorldMap m) => m.shares
          .singleWhere((s) => s.subject.path == 'biomes/coast/shore.json')
          .fraction;
      expect(shore(narrow), lessThan(shore(surface)));
    },
  );

  test(
    'inland shore biome follows inherited width and an explicit empty list',
    () async {
      final source = (blank()..landShare = 1).build();
      final pack = source
          .write('biomes/bank.json', {
            'name': 'Bank',
            'layers': [Creation.palette('gold_block')],
          })
          .write(source.dimension, {
            ...source.read(source.dimension),
            'hydrology': {'enabled': true, 'density': 1},
            'hydrologyPolicy': {'shoreBiomeWidth': 4},
          })
          .write('regions/starter.json', {
            ...source.read('regions/starter.json'),
            'hydrologyPolicy': {
              'shoreBiomes': ['bank'],
            },
          });
      final surface = await frame(pack, 'BIOME');
      final volume = await estimateRegion(
        (pack: pack, seed: 1337, x: 0, z: 0),
        () => true,
        noise: noise,
      );
      final heights = (await frame(pack, 'HEIGHT')).heights!;
      int bank = 0;
      for (int i = 0; i < heights.length; i++) {
        final x = i % 512, z = i ~/ 512;
        final selected = surface.at(x, z)?.path == 'biomes/bank.json';
        if (selected) bank++;
        if (selected !=
            (volume.block(x, z, heights[i]) == 'minecraft:gold_block')) {
          fail('Bank mismatch at $x $z');
        }
      }
      expect(bank, greaterThan(0));
      final cleared = pack.write('biomes/starter.json', {
        ...pack.read('biomes/starter.json'),
        'hydrologyPolicy': {'shoreBiomes': []},
      });
      expect(
        (await frame(cleared, 'BIOME')).shares.single.subject.path,
        'biomes/starter.json',
      );
    },
  );
}
