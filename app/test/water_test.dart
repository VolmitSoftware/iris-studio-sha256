import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..name = 'Hills'
            ..key = 'hills'
            ..regions.add('summer'))
          .build();
  final schemas = Schemas(File('lib/assets/schemas.zip').readAsBytesSync());
  final inspector = PackInspector(schemas);
  test('water presets patch existing fields without resetting other tiers or settings', () {
    final h = <String, dynamic>{'density': .72, 'persist': false};
    for (final name in waterTemplates.keys) {
      applyWaterTemplate(h, name);
      expect(waterIssues(h), isEmpty, reason: name);
      expect(h['enabled'], true);
      expect(h['density'], .72);
      expect(h['persist'], isFalse);
    }
    expect(h['tiers'], hasLength(3));
    expect(h['tiers'][2]['delta']['channels'], 3);
    expect(h['tiers'][0]['waterfallMinDrop'], 4);
    expect(riverTiers[0].containsKey('waterfallMinDrop'), isFalse);
    expect(h['underground']['cavePools']['streamChance'], .65);
    expect(h['underground']['grottos']['enabled'], true);
    final water = waterSection(pack, h, {}, h['tiers'][0], 72);
    expect(
      water.materials.keys,
      containsAll(['minecraft:gravel', 'minecraft:water']),
    );
    expect(water.voxels, waterSection(pack, h, {}, h['tiers'][0], 72).voxels);
  });
  test('pond materials fill every layer under the water and honor the seeded shape', () {
    final config = <String, dynamic>{
      'ponds': {
        'seeded': {
          'radius': [6, 6],
          'depth': [5, 5],
        },
        'materials': {
          'bed': {
            'palette': [
              {'block': 'minecraft:clay'},
            ],
          },
        },
      },
      'fluids': [waterFluid('hot', 'lava')],
    };
    final pond = waterSection(
      pack,
      config,
      {'fluid': 'hot'},
      riverTiers.first,
      42,
      pond: true,
    );
    final column = {
      for (final cell in pond.voxels)
        if (cell.x == 0 && cell.z == 0) cell.y: cell.block,
    };
    expect(column.length, 9);
    expect(column[-5], 'minecraft:clay');
    for (int y = -4; y <= 0; y++) {
      expect(column[y], 'minecraft:lava');
    }
    for (final x in [0, 4, 6, 8]) {
      final ys = pond.voxels
          .where((c) => c.x == x && c.z == 0)
          .map((c) => c.y)
          .toSet();
      expect(ys, containsAll([for (int y = -8; y <= 0; y++) y]));
    }
  });

  test(
    'biome source policies apply to the same water mask as the river map',
    () {
      final wet = pack.write(pack.dimension, {
        ...pack.read(pack.dimension),
        'landChance': 1,
        'hydrology': {'enabled': true, 'density': 1},
      });
      final empty = wet.write('biomes/starter.json', {
        ...wet.read('biomes/starter.json'),
        'hydrologyPolicy': waterPolicies['No local sources'],
      });
      const request = MapRequest('RIVER', size: 128, x: 256, z: 256, scale: 4);
      expect(sketch(wet, request, 1337).shares, isNotEmpty);
      expect(sketch(empty, request, 1337).shares, isEmpty);
    },
  );

  test('child policies inherit along the selected path, using complete wetness bounds and explicit empty lists', () {
    const starter = 'biomes/starter.json', child = 'biomes/tree-line.json';
    final sample = pack
        .write(pack.dimension, {
          ...pack.read(pack.dimension),
          'hydrologyPolicy': {
            'rainfall': .8,
            'shoreBiomes': ['sandy'],
          },
        })
        .write('regions/starter.json', {
          'landBiomes': ['starter'],
          'hydrologyPolicy': {'rainfall': 1.2},
        })
        .write('regions/summer.json', {
          'landBiomes': ['starter'],
          'hydrologyPolicy': {'rainfall': 1.9},
        })
        .write(starter, {
          'children': ['tree-line'],
          'hydrologyPolicy': {
            'wetness': {'max': .35},
            'pondDensity': 2,
          },
        })
        .write(child, {
          'hydrologyPolicy': {
            'wetness': {'min': .7},
            'shoreBiomes': [],
          },
        });
    final index = inspector.index(sample);
    final a = WaterPolicy(index, child, {}),
        b = WaterPolicy(index, child, {starter: 'regions/summer.json'});
    expect(a.values['rainfall'], 1.2);
    expect(b.values['rainfall'], 1.9);
    expect(a.sources['pondDensity'], starter);
    expect(a.values['shoreBiomes'], isEmpty);
    expect(a.viaValue(starter), 'regions/starter.json');
    final h = {
      'climate': {'enabled': true},
    };
    final wet = a.at(1, h), dry = a.at(.2, h);
    expect(wet.wetness, 1);
    expect(dry.wetness, .7);
    expect(dry.drawdown, 2);
    expect(dry.rain, closeTo(.84, .001));
    expect(dry.ponds, 1.4);
  });
  test('invalid profiles, tier limits, freeboard and wetness are reported separately', () {
    final h = <String, dynamic>{
      'fluids': [
        waterFluid('water', 'water'),
        waterFluid('lava', 'lava', 'edge'),
        waterFluid('edge', 'obsidian'),
      ],
      'tiers': [
        {'minCatchment': 2, 'stepHeight': 2},
        {
          'minCatchment': 2,
          'stepHeight': 1,
          'delta': {'channels': 1},
        },
      ],
      'underground': {
        'cavePools': {
          'maxDepth': 2,
          'freeboard': [1, 2],
        },
      },
    };
    expect(activeFluids(h), {'water', 'lava'});
    final issues = waterIssues(h, {
      'fluid': 'edge',
      'wetness': {'min': .8, 'max': .4},
    });
    expect(issues, hasLength(6));
    expect(issues.join(' '), contains('freeboard'));
    expect(issues.join(' '), contains('edge'));
  });
  test(
    'schema controls pick named profiles, including deep pools and seams',
    () {
      final doc = {
        'hydrology': {
          'tiers': [
            {'fluid': 'water'},
          ],
          'fluids': [
            {'seam': 'edge'},
          ],
          'underground': {
            'cavePools': {'deepFluid': 'lava'},
          },
        },
      };
      for (final keys in [
        ['hydrology', 'tiers', 0, 'fluid'],
        ['hydrology', 'fluids', 0, 'seam'],
        ['hydrology', 'underground', 'cavePools', 'deepFluid'],
      ]) {
        final spec = schemas.resolve(
          'dimensions',
          schemas.at('dimensions', doc, keys),
        );
        expect(spec['x-fluid-profile'], isTrue);
        expect(spec['x-block'], isNull);
      }
    },
  );
  test('river sketches return water labels and respect disabled hydrology, density and scale', () {
    const request = MapRequest('RIVER', size: 160, scale: 6);
    final empty = sketch(pack, request, 310);
    expect(empty.shares, isEmpty);
    final draft = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'hydrology': {'enabled': true, 'density': 0},
    });
    expect(sketch(draft, request, 310).shares, isEmpty);
    final wet = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'hydrology': {'enabled': true, 'density': 1},
    });
    final sample = sketch(wet, request, 310);
    expect(sample.shares, isNotEmpty);
    expect(
      sample.shares.every((s) => s.subject.path.startsWith('water/')),
      isTrue,
    );
    expect(
      sketch(wet, const MapRequest('RIVER', size: 32, scale: 32), 310).shares,
      isEmpty,
    );
  });

  test(
    'region navigation uses the center sample and floors negative coordinates',
    () {
      final map = sketch(
        pack,
        const MapRequest('RIVER', size: 32, scale: 1, x: -512, z: 0),
        42,
      );
      expect(map.regionAt(null), (-1, 0));
      expect(map.regionAt(const MapBounds(15, 15, 16, 16)), (-2, -1));
      expect(map.regionAt(const MapBounds(16, 16, 22, 22)), (-1, 0));
    },
  );

  test('sea assignments respect positive and negative generator heights', () async {
    for (final offset in [12,-12]) {
      final source = (Creation(Foundation.blank)
        ..name='Tide'
        ..key='tide'
        ..landShare=0
        ..low=offset
        ..high=offset).build();
      final sea=WorldHeight.read(source.read(source.dimension),source).sea;
      final grid=sketch(source,const MapRequest('HEIGHT',size:32),1337);
      expect(grid.heights!.toSet(),{sea+offset});
      final region=await estimateRegion((pack:source,seed:1337,x:0,z:0),()=>true);
      expect(region.block(128,128,sea)=='minecraft:water',offset<0);
      expect(region.block(128,128,sea+offset),isNot('minecraft:water'));
      expect(region.block(128,128,sea+offset+1),offset<0 ? 'minecraft:water' : 'minecraft:air');
    }
  });

  for (final rx in [-1, 0]) {
    test(
      'offline channels match every mapped column in region $rx,0',
      () async {
        final draft = pack.write(pack.dimension, {
          ...pack.read(pack.dimension),
          'landChance': 1,
          'hydrologyPolicy': {'ponds': 'BLOCK', 'fluid': 'hot'},
          'hydrology': {
            'enabled': true,
            'fluids': [waterFluid('hot', 'lava')],
            'tiers': [
              {
                'name': 'major',
                'minCatchment': 0,
                'halfWidth': [10, 10],
                'depthRatio': .6,
                'inset': 1,
                'bankBand': 8,
                'materials': {
                  'shoreDepth': 3,
                  'shore': {
                    'palette': [
                      {'block': 'minecraft:red_sandstone'},
                    ],
                  },
                  'bank': {
                    'palette': [
                      {'block': 'minecraft:calcite'},
                    ],
                  },
                  'bed': {
                    'palette': [
                      {'block': 'minecraft:obsidian'},
                    ],
                  },
                },
              },
            ],
          },
        });
        final map = sketch(
          draft,
          MapRequest('RIVER', x: rx * 512 + 256, z: 256, size: 512, scale: 1),
          1337,
        );
        final region = await estimateRegion((
          pack: draft,
          seed: 1337,
          x: rx * 32,
          z: 0,
        ), () => true);
        int expected = 0, matched = 0, deep = 0, extra = 0;
        int shores = 0, banks = 0;
        for (int z = 0; z < 512; z++) {
          for (int x = 0; x < 512; x++) {
            int y = region.floor + region.height - 1;
            while (y > region.floor &&
                region.block(x, z, y) == 'minecraft:air') {
              y--;
            }
            // A higher channel supplies falling lava above the still column.
            while (y > region.floor && region.block(x,z,y)=='minecraft:lava[level=8]') {
              if (map.at(x,z) == null) fail('Unexpected fall on dry land at $x $z');
              y--;
            }
            final lava = region.block(x, z, y) == 'minecraft:lava';
            if (map.at(x, z) == null) {
              if (lava) extra++;
              if (region.block(x,z,y)=='minecraft:red_sandstone') {
                shores++;
                if (region.block(x,z,y-2)!='minecraft:red_sandstone' ||
                    region.block(x,z,y-3)=='minecraft:red_sandstone') {
                  fail('Wrong shore depth at $x, $z');
                }
              } else if (region.block(x,z,y)=='minecraft:calcite') {
                banks++;
              }
              continue;
            }
            expected++;
            final level = y;
            while (y > region.floor &&
                region.block(x, z, y) == 'minecraft:lava') {
              y--;
            }
            if (lava && region.block(x, z, y) == 'minecraft:obsidian') {
              matched++;
            }
            if (level - y == 6) deep++;
          }
        }
        expect(expected, greaterThan(0));
        expect(matched, expected);
        expect(extra, 0);
        expect(shores, greaterThan(0));
        expect(banks, greaterThan(0));
        expect(deep, greaterThan(0));
      },
    );
  }
}
