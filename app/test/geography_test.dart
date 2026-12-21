import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketch.dart';
import 'package:test/test.dart';

void main() {
  final inspector = PackInspector(
    Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
  );
  final pack =
      (Creation(Foundation.standard)
            ..name = 'Sample'
            ..key = 'sample')
          .build();
  test('a new region starts with an assigned land biome, including weighted entries', () {
    expect(pack.firstLandBiome(pack.dimension), 'starter');
    final next = pack.addRegion(
      pack.dimension,
      'ash',
      'Ash',
      'Volcanic',
      'starter',
    );
    final weighted = next
        .write(pack.dimension, {
          'regions': [
            {'region': 'ash', 'weight': 8},
          ],
        })
        .write('regions/ash.json', {
          'landBiomes': [
            {'biome': 'starter', 'weight': 2},
          ],
        });
    expect(weighted.firstLandBiome(pack.dimension), 'starter');
    expect(
      () => next.addRegion(
        pack.dimension,
        'ash',
        'Duplicate',
        'Volcanic',
        'starter',
      ),
      throwsFormatException,
    );
  });
  test(
    'every preset produces linked editable terrain and a surface sketch',
    () {
      for (final name in BiomePlan.presets.keys) {
        final plan = BiomePlan('regions/starter.json')
          ..preset(name)
          ..id = 'summer'
          ..name = 'Warm lands'
          ..cave = 'Crystal vaults';
        final result = plan.build(pack);
        final index = inspector.index(result);
        expect(index.errors, isEmpty, reason: name);
        expect(index.reachable, containsAll(plan.files));
        expect(
          biomeSketch(result, result.read(plan.biomePath), 37).voxels,
          isNotEmpty,
        );
        expect(() => plan.build(result), throwsFormatException);
        expect(
          result.files['biomes/starter.json'],
          same(pack.files['biomes/starter.json']),
        );
      }
    },
  );
  test('sketch respects rarity, mixed weighted lists and weights over 100', () {
    var source = pack.addRegion(
      pack.dimension,
      'rare',
      'Rare',
      'Temperate',
      'starter',
    );
    final dim = source.read(source.dimension);
    source = source.write(
      'regions/rare.json',
      source.read('regions/rare.json')..['rarity'] = 100,
    );
    double share() {
      final map = sketch(
        source,
        const MapRequest('REGION', size: 110, scale: 44),
        1337,
      );
      return map.shares
              .where((s) => s.subject.path == 'regions/rare.json')
              .firstOrNull
              ?.fraction ??
          0;
    }

    expect(share(), lessThan(.1));
    source = source.write(
      source.dimension,
      dim
        ..['regions'] = [
          'starter',
          {'region': 'rare', 'weight': 1},
        ],
    );
    expect(share(), inExclusiveRange(.2, .8));
    source = source.write(
      source.dimension,
      dim
        ..['regions'] = [
          {'region': 'starter', 'weight': 100},
          {'region': 'rare', 'weight': 1000},
        ],
    );
    expect(share(), greaterThan(.85));
  });
}
