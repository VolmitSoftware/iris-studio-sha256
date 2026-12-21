import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final inspector = PackInspector(
    Schemas(
      File('lib/assets/schemas.zip').readAsBytesSync(),
      File('lib/assets/registry.zip').readAsBytesSync(),
    ),
  );
  final input =
      (Creation(Foundation.blank)
            ..key = 'coast'
            ..name = 'Coast')
          .build();
  test('only reachable links are repaired, preserving weights and history', () {
    final source = input
        .write('regions/starter.json', {
          'landBiomes': [
            'lost',
            {'biome': 'lost', 'weight': 4},
          ],
          'future': 'kept',
        })
        .write('regions/draft.json', {
          'landBiomes': ['lost'],
        });
    final index = inspector.index(source);
    expect(index.exportErrors, hasLength(2));
    final issue = index.broken.values.first;
    expect(index.matchingIssues(issue), hasLength(2));
    expect(() => index.repair(issue, source.dimension), throwsStateError);
    const target = 'biomes/starter.json';
    final single = index.repair(issue, target);
    expect(inspector.index(single).exportErrors, hasLength(1));
    final repaired = index.repair(issue, target, all: true);
    expect(repaired.read('regions/starter.json'), {
      'landBiomes': [
        'starter',
        {'biome': 'starter', 'weight': 4},
      ],
      'future': 'kept',
    });
    expect(
      repaired.files['regions/draft.json'],
      same(source.files['regions/draft.json']),
    );
    expect(inspector.index(repaired).exportErrors, isEmpty);
    final history = History(source)
      ..edit(repaired)
      ..undo();
    expect(history.current, same(source));
  });
  test('state warnings link to their setting and allow export', () {
    const file = 'biomes/starter.json';
    final source = input.write(file, {
      'layers': [
        {
          'palette': [
            {
              'block': 'minecraft:oak_stairs[facing=west]',
              'data': {'half': 'sideways'},
            },
            {'block': 'minecraft:missing_material'},
            {'block': 'minecraft:oak_stairs[facing=sideways]'},
            {'block': 'custom:roof'},
          ],
        },
      ],
      'extraField': true,
    });
    final index = inspector.index(source);
    expect(index.exportErrors, isEmpty);
    expect(index.compatibility, hasLength(3));
    expect(index.locations[index.compatibility.first]!.trail, [
      'layers',
      0,
      'palette',
      0,
      'data',
      'half',
    ]);
    expect(index.unrecognized.keys, contains(file));
    expect(inspector.index(input).compatibility, isEmpty);
    expect(inspector.index(source).compatibility, hasLength(3));
  });
  test('replacing a missing object preserves a procedural permutation', () {
    final source = input
        .write('biomes/starter.json', {
          'objects': [
            {
              'place': ['procedural/oak#2'],
            },
          ],
        })
        .write('procedural/elm.json', {'parts': []});
    final index = inspector.index(source);
    final repaired = index.repair(
      index.broken.values.single,
      'procedural/elm.json',
    );
    expect(repaired.read('biomes/starter.json')['objects'][0]['place'], [
      'procedural/elm#2',
    ]);
    expect(inspector.index(repaired).exportErrors, isEmpty);
  });

  test('reusable block chains inherit states and diagnose reachable loops', () {
    final linked = input
        .write('biomes/starter.json', {
          'layers': [
            {
              'palette': [
                {
                  'block': 'roof',
                  'data': {'facing': 'west'},
                },
              ],
            },
          ],
        })
        .write('blocks/roof.json', {
          'block': 'steps',
          'data': {'half': 'top'},
        })
        .write('blocks/steps.json', {
          'block': 'minecraft:oak_stairs',
          'data': {'facing': 'east'},
        });
    final view = resolveBlock(linked, 'roof', {'facing': 'west'});
    expect(view.id, 'minecraft:oak_stairs');
    expect(view.states, {'half': 'top', 'facing': 'west'});
    expect(inspector.index(linked).reachable, contains('blocks/steps.json'));
    final sample = PaletteSample(
      linked,
      linked.read('biomes/starter.json')['layers'],
      1,
    );
    expect(sample.counts.keys.single, view.key);
    final cycle = linked.write('blocks/steps.json', {'block': 'roof'});
    expect(resolveBlock(cycle, 'roof').cyclic, isTrue);
    expect(
      inspector.index(cycle).exportErrors.single,
      contains('circular block reference'),
    );
    expect(inspector.index(linked).exportErrors, isEmpty);
  });
}
