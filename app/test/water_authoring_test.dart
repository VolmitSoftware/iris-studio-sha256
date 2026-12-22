import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

Creation waterDraft() => Creation(Foundation.blank)
  ..key = 'inland'
  ..name = 'Inland trial'
  ..low = 16
  ..high = 65
  ..landShare = 1
  ..rivers = true
  ..waterDensity = 1
  ..climateZones = false;

void main() {
  final inspector = PackInspector(
    Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
  );
  const biome = 'biomes/starter.json';
  const region = 'regions/starter.json';
  const other = 'dimensions/other.json';

  test('water switches are reversible and independent of selection order', () {
    final d = waterDraft();
    final original = d.build();
    final key = d.fingerprint;
    d.waterStyles.addAll(waterTemplates.keys.toList().reversed);
    d.biomePolicies['starter'] = 'Wetlands';
    d.channelFluid = 'lava';
    expect(d.fingerprint, isNot(key));
    final p = d.build();
    final h = p.read(p.dimension)['hydrology'];
    expect(h['climate'], containsPair('enabled', false));
    expect(h['climate']['dryness'], .63);
    expect(h['tiers'].first['minCatchment'], 900);
    expect(h['tiers'].last['delta']['channels'], 3);
    expect(waterRows(h, 'tiers').map((t) => t['fluid']), everyElement('lava'));
    expect(activeFluids(h), {'lava', 'water'});
    expect(p.read(biome)['hydrologyPolicy'], waterPolicies['Wetlands']);
    expect(inspector.index(p).exportErrors, isEmpty);
    d.waterStyles
      ..clear()
      ..addAll(waterTemplates.keys);
    expect(d.build().files, p.files);
    d.rivers = false;
    expect(d.build().read(biome).containsKey('hydrologyPolicy'), isFalse);
    d.rivers = true;
    d.waterStyles.clear();
    d.biomePolicies.clear();
    d.channelFluid = 'water';
    expect(d.build().files, original.files);
    expect(
      waterTemplates['Mountain stream']!['tiers'].first.containsKey('fluid'),
      isFalse,
    );
    d.biomes['spare'] = Foundation.desert;
    d.assignments['starter'] = {'spare', 'starter'};
    d.biomePolicies['spare'] = 'Oasis';
    d.removeBiome('spare');
    expect(d.assignments['starter'], {'starter'});
    expect(d.biomePolicies, isEmpty);
  });

  test('policies follow participating dimensions and refresh after profile edits and undo', () {
    final p = (waterDraft()..channelFluid = 'lava').build();
    final primary = p.write(biome, {
      ...p.read(biome),
      'hydrologyPolicy': {'fluid': 'lava'},
    });
    final shared = primary.write(other, waterDraft().build().read(p.dimension));
    final index = inspector.index(shared);
    expect(index.sharedFluids(biome), {'water'});
    expect(index.sharedFluids(region), {'water'});
    final message = index.exportErrors.single;
    expect(message, contains('other'));
    expect(index.locations[message]!.file, biome);
    expect(index.locations[message]!.trail, ['hydrologyPolicy', 'fluid']);
    final repaired = shared.write(other, p.read(p.dimension));
    expect(inspector.index(repaired).sharedFluids(biome), {'water', 'lava'});
    expect(inspector.index(repaired).exportErrors, isEmpty);
    expect(inspector.index(shared).exportErrors, {message});
    final disabled = shared.write(other, {
      ...shared.read(other),
      'hydrology': {'enabled': false},
    });
    expect(inspector.index(disabled).exportErrors, isEmpty);
    final seam = repaired.write(region, {
      ...p.read(region),
      'hydrologyPolicy': {'fluid': 'crust'},
    });
    final broken = inspector.index(seam);
    expect(broken.locations[broken.exportErrors.single]!.file, region);
  });

  test('focus, nested children and inherited wet banks activate only placed policies', () {
    const extra = 'biomes/extra.json';
    final p = waterDraft().build();
    final spare = p.write(extra, {
      ...p.read(biome),
      'hydrologyPolicy': {
        'wetness': {'min': .7, 'max': .2},
      },
    });
    final inactive = spare.write(region, {
      ...p.read(region),
      'hydrologyPolicy': {
        'shoreBiomes': ['extra'],
      },
    });
    expect(inspector.index(inactive).sharedFluids(extra), isNull);
    expect(inspector.index(inactive).exportErrors, isEmpty);
    for (final edited in [
      inactive.write(p.dimension, {...p.read(p.dimension), 'focus': 'extra'}),
      inactive.write(biome, {
        ...p.read(biome),
        'hydrologyPolicy': {'shoreBiomeWidth': 2},
      }),
      inactive.write(biome, {
        ...p.read(biome),
        'children': ['extra'],
      }),
    ]) {
      final index = inspector.index(edited);
      final issue = index.locations[index.exportErrors.single]!;
      expect(issue.file, extra);
      expect(issue.trail, ['hydrologyPolicy', 'wetness', 'min']);
    }
  });

  test('water ranges distinguish whole blocks from fractional widths', () {
    final bad = waterProblems(
      {
        'density': 1.3,
        'ponds': {
          'freeboard': [0, 2],
          'seeded': {
            'depth': [1.5, 4],
            'channelSpacing': [0, 4],
          },
        },
        'underground': {
          'grottos': {
            'radius': [2.5, 3],
            'headroom': [6, 2],
          },
          'seaInlets': {
            'mouthHalfWidth': [.5, 2],
          },
        },
      },
      {
        'rainfall': 17,
        'pondDensity': -1,
        'wetness': {'max': 1.1},
      },
    );
    expect(
      bad.map((e) => e.trail.join('.')),
      unorderedEquals([
        'hydrology.density',
        'hydrology.ponds.seeded.depth',
        'hydrology.ponds.seeded.channelSpacing',
        'hydrology.underground.grottos.headroom',
        'hydrologyPolicy.rainfall',
        'hydrologyPolicy.pondDensity',
        'hydrologyPolicy.wetness.max',
      ]),
    );
  });

  test('falls use the highest neighboring head and keep the landing intact', () {
    final h = (waterDraft()..channelFluid = 'lava').build().read(
      'dimensions/inland.json',
    )['hydrology'];
    final sketch = WaterSketch(h);
    final lava = sketch.column({}, {'fluid': 'lava'}, 1, 1, 1);
    final pond = sketch.column({}, {}, 3, 1, 1);
    final cells = List<WaterColumn?>.filled(16, null)
      ..[3] = lava
      ..[4] = lava
      ..[5] = pond
      ..[6] = lava
      ..[9] = pond;
    final levels = Int32List(16)
      ..[3] = 80
      ..[4] = 33
      ..[5] = 42
      ..[6] = 45
      ..[9] = 44;
    final falls = sketchFalls(cells, levels, h);
    expect(falls, {
      4: (source: 5, fluid: 'water'),
      5: (source: 6, fluid: 'crust'),
    });
    expect(levels[4], 33);
    expect(cells[4], lava);
    levels[9] = 46;
    expect(sketchFalls(cells, levels, h)[5], (source: 9, fluid: 'water'));
  });

  test('seams cover diagonal and sea contacts without wrapping rows or spreading indefinitely', () {
    final h = (waterDraft()..channelFluid = 'lava').build().read(
      'dimensions/inland.json',
    )['hydrology'];
    final sketch = WaterSketch(h);
    final l = sketch.column({}, {'fluid': 'lava'}, 1, 1, 1);
    final w = sketch.column({}, {}, 3, 1, 1);
    final cells = List<WaterColumn?>.filled(64, null);
    cells[0] = w;
    cells[7] = l;
    for (int i = 9; i <= 14; i++) {
      cells[i] = l;
    }
    cells[63] = l;
    final water = Int32List(64)..[62] = 1;
    sealWaterEdges(cells, water, Int32List(64), h, 1337, -512, 0);
    expect(cells[0]!.fluid, 'water');
    expect(cells[7]!.fluid, 'lava');
    expect(cells[9]!.fluid, 'crust');
    expect(cells[11]!.fluid, 'lava');
    expect(cells[63]!.fluid, 'crust');
  });
}
