import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_source.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

void main() {
  const region = 'regions/check/isolated.json';
  const biome = 'biomes/check/gold.json';
  const other = 'dimensions/other.json';
  final base =
      (Creation(Foundation.blank)
            ..name = 'Water'
            ..key = 'water')
          .build();
  final pack = base
      .write(biome, base.read('biomes/starter.json'))
      .write(region, {
        'landBiomes': ['check/gold'],
        'seaBiomes': ['check/gold'],
        'hydrologyPolicy': {'rainfall': 1.75},
      })
      .write(other, {
        ...base.read(base.dimension),
        'upperDimension': 'other',
        'fluidHeight': 40,
        'focusRegion': 'check/isolated',
      })
      .write(base.dimension, {
        ...base.read(base.dimension),
        'focus': 'starter',
      });

  test('preview focus is local and shares every untouched file', () {
    expect(terrainSource(pack, pack.dimension), same(pack));
    final preview = terrainSource(pack, region);
    final doc = preview.read(preview.dimension);
    expect(doc['focusRegion'], 'check/isolated');
    expect(doc.containsKey('focus'), isFalse);
    expect(pack.read(pack.dimension)['focus'], 'starter');
    final single = terrainSource(preview, biome);
    expect(single.read(single.dimension)['focus'], 'check/gold');
    expect(single.read(single.dimension).containsKey('focusRegion'), isFalse);
    final alternate = terrainSource(pack, other);
    expect(alternate.dimension, other);
    expect(terrainRoofCut(alternate), 89);
    expect(terrainRoofCut(pack), isNull);
    for (final entry in pack.files.entries) {
      expect(alternate.files[entry.key], same(entry.value));
      if (entry.key != pack.dimension) {
        expect(preview.files[entry.key], same(entry.value));
      }
    }
  });

  test('a second dimension owns its biome settings and focused water', () {
    final input = pack
        .write(other, {
          ...pack.read(other),
          'regions': [
            {'region': 'check/isolated', 'weight': 3},
          ],
          'hydrology': {
            'enabled': false,
            'fluids': [
              waterFluid('water', 'water'),
              waterFluid('lava', 'lava'),
            ],
          },
        })
        .write(region, {
          'landBiomes': [
            {'biome': 'check/gold', 'weight': 3},
          ],
          'hydrologyPolicy': {'fluid': 'lava'},
        });
    final plan = BiomePlan(region)
      ..id = 'vent'
      ..name = 'Vent'
      ..water = 'Headwaters'
      ..enableHydrology = true
      ..cave = 'Crystal vaults';
    final result = plan.build(input);
    expect(result.files[input.dimension], same(input.files[input.dimension]));
    expect(result.read(other)['hydrology']['enabled'], isTrue);
    expect(result.read(other)['carvingEnabled'], isTrue);
    for (final path in [region, biome, plan.biomePath]) {
      expect(terrainSource(result, path).dimension, other);
    }
    expect(geographyDimension(result, 'biomes/starter.json'), input.dimension);
    expect(geographyDimension(pack, region), pack.dimension);
  });

  test(
    'focused water follows a direct weighted assignment before children',
    () {
      final input = pack
          .write('biomes/starter.json', {
            ...pack.read('biomes/starter.json'),
            'children': ['starter', 'check/gold'],
          })
          .write(region, {
            'landBiomes': [
              {'biome': 'check/gold', 'weight': 3},
            ],
            'hydrologyPolicy': {'fluid': 'lava'},
          })
          .write(pack.dimension, {
            ...pack.read(pack.dimension),
            'regions': [
              'starter',
              {'region': 'check/isolated', 'weight': 4},
            ],
            'hydrology': {
              'enabled': true,
              'fluids': [
                waterFluid('water', 'water'),
                waterFluid('lava', 'lava'),
              ],
            },
          });
      Set<String> fluids(Pack input) {
        final result = <String>{};
        sketch(
          terrainSource(input, biome),
          const MapRequest('RIVER', size: 128, scale: 12),
          1337,
          groundOffset: (_) => 10,
          sample: (i, biome, height, water) {
            if (water != null) result.add(water.fluid);
          },
        );
        return result;
      }

      expect(fluids(input), {'lava'});
      expect(fluids(input.write(region, {'landBiomes': []})), {'water'});
    },
  );

  test('unassigned region overrides a conflicting biome in offline maps', () {
    const grid = MapRequest('BIOME', size: 32, x: -128, z: -3, scale: 16);
    const explicit = MapRequest(
      'BIOME',
      size: 32,
      x: -128,
      z: -3,
      scale: 16,
      region: 'check/isolated',
    );
    expect(
      sketch(pack, grid, 1337).shares.single.subject.path,
      'biomes/starter.json',
    );
    for (final map in [
      sketch(pack, explicit, 1337),
      for (final path in [region, biome, other])
        sketch(terrainSource(pack, path), grid, 1337),
    ]) {
      expect(map.shares.single.subject.path, biome);
      expect(map.regionAt(null), (-1, -1));
    }
  });

  test(
    'missing or broken resources cannot silently use the main dimension',
    () {
      for (final path in [
        'generators/terrain.json',
        'regions/lost.json',
        'biomes/check/gold',
      ]) {
        expect(() => terrainSource(pack, path), throwsFormatException);
      }
      final broken = Pack(pack.key, {...pack.files, region: Uint8List(0)});
      expect(() => terrainSource(broken, region), throwsFormatException);
      final missing = Pack(pack.key, {...pack.files}..remove(pack.dimension));
      expect(() => terrainSource(missing, biome), throwsFormatException);
    },
  );
}
