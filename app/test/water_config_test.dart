import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

void main() {
  test('export issues link back to the original tier and pond settings', () {
    final base =
        (Creation(Foundation.blank)
              ..key = 'water'
              ..name = 'Water')
            .build();
    final inspector = PackInspector(
      Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
    );
    final invalid = base.write(base.dimension, {
      ...base.read(base.dimension),
      'hydrology': {
        'enabled': true,
        'tiers': [
          {'minCatchment': 42000, 'stepHeight': 1},
          {'minCatchment': 1200, 'stepHeight': 2},
        ],
        'ponds': {
          'natural': {'minArea': 65537},
          'decorators': [
            {...waterPlants['Kelp']!, 'partOf': 'NONE'},
          ],
        },
        'underground': {
          'cavePools': {'enabled': false, 'maxDepth': 1, 'deepFluid': ''},
        },
      },
    });
    final result = inspector.index(invalid);
    expect(result.exportErrors, hasLength(3));
    expect(
      [
        for (final message in result.exportErrors)
          result.locations[message]!.trail,
      ],
      unorderedEquals([
        ['hydrology', 'tiers', 0, 'stepHeight'],
        ['hydrology', 'ponds', 'natural', 'minArea'],
        ['hydrology', 'ponds', 'decorators', 0, 'partOf'],
      ]),
    );
    final repaired = invalid.read(base.dimension);
    repaired['hydrology']['ponds']['natural']['minArea'] = 256;
    repaired['hydrology']['ponds']['decorators'][0]['partOf'] = 'SEA_FLOOR';
    repaired['hydrology']['tiers'][0]['stepHeight'] = 2;
    expect(
      inspector.index(invalid.write(base.dimension, repaired)).exportErrors,
      isEmpty,
    );
    expect(inspector.index(invalid).exportErrors, hasLength(3));
  });

  test(
    'dryness fades across the transition, with a hard edge at zero width',
    () {
      expect(zoneWetness(.4, .5, .2, .2), closeTo(.2, 1e-8));
      expect(zoneWetness(.5, .5, .2, .2), closeTo(.6, 1e-8));
      expect(zoneWetness(.6, .5, .2, .2), closeTo(1, 1e-8));
      expect(zoneWetness(.49, .5, 0, .2), .2);
      expect(zoneWetness(.5, .5, 0, .2), 1);
      expect(zoneWetness(0, 0, .2, 0), 1);
    },
  );

  test(
    'only contiguous basins share a head, with no wrapping across a row',
    () async {
      final plan = WaterSketch({});
      WaterColumn cell(int kind) => plan.column({}, {}, kind, 2, 1);
      final water = Int32List.fromList([8, 12, 11, 6, 4, 5, 0, 2, 0]);
      final ground = Int32List.fromList([6, 10, 9, 4, 2, 3, 0, 0, 0]);
      await levelBasins(
        [
          cell(4),
          cell(3),
          cell(3),
          cell(2),
          cell(1),
          cell(5),
          null,
          cell(3),
          null,
        ],
        water,
        ground,
        () => true,
      );
      expect(water, [8, 8, 8, 6, 4, 5, 0, 2, 0]);
      expect(ground, [6, 6, 6, 4, 2, 3, 0, 0, 0]);
    },
  );
}
