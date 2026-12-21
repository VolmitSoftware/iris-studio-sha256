import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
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
}
