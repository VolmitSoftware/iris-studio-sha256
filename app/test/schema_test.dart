import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final schemas = Schemas(
    File('lib/assets/schemas.zip').readAsBytesSync(),
    File('lib/assets/registry.zip').readAsBytesSync(),
  );
  test('all registered settings and snippet roots have typed controls', () {
    var fields = 0;
    final names = <String>{};
    for (final type in schemas.types) {
      final root = schemas.root(type);
      void walk(Json node) {
        for (final entry in (node['properties'] as Json? ?? {}).entries) {
          fields++;
          names.add(entry.key);
          final options = schemas.choices(type, entry.value);
          expect(options, isNotEmpty, reason: '$type/${entry.key}');
          for (final option in options) {
            expect(option['type'], isIn([...Schemas.freeTypes, 'integer']));
            expect(option['x-free'], isNull, reason: '$type/${entry.key}');
            if (option['type'] == 'array') expect(option['items'], isNotNull);
            final initial = schemas.initial(type, option);
            final actual = Schemas.kind(initial);
            expect(
              actual == option['type'] ||
                  (option['type'] == 'number' && actual == 'integer'),
              isTrue,
              reason: '$type/${entry.key} ${option['type']} $initial',
            );
          }
        }
        for (final sub in node['anyOf'] ?? const []) {
          walk(sub);
        }
      }

      walk(root);
      for (final def in root['definitions'].values) {
        walk(def);
      }
    }
    expect(fields, 2873);
    expect(names, hasLength(1021));
    expect(schemas.snippets, hasLength(73));
    for (final type in schemas.snippets.keys) {
      expect(
        schemas.resolve(type, schemas.root(type))['properties'],
        isNotEmpty,
        reason: type,
      );
    }
  });

  test('finds state-only properties, typed arrays, registries and curves', () async {
    final Atlas atlas = await repositoryAtlas('..');
    final block = schemas.resolve('blocks', schemas.root('blocks'));
    expect(block['properties']['data']['x-states'], isTrue);
    expect(
      schemas.states('minecraft:oak_stairs', atlas).keys,
      containsAll(['facing', 'shape', 'half', 'waterlogged']),
    );
    expect(schemas.registry['blocks'], hasLength(1311));
    final derivative = schemas.resolve(
      'biomes',
      schemas.root('biomes')['properties']['derivative'],
    );
    expect(schemas.registryValues(derivative), contains('minecraft:plains'));
    final type = schemas.resolve(
      'entities',
      schemas.root('entities')['properties']['type'],
    );
    expect(schemas.registryValues(type), contains('minecraft:zombie'));
    final recipe = Creation(Foundation.overworld).tree();
    final length = schemas.at('procedural', recipe, [
      'parts',
      0,
      'stem',
      'length',
    ]);
    expect(schemas.choices('procedural', length).map((n) => n['x-label']), [
      'Constant',
      'Range',
      'Keyframes',
      'Min and max',
      'Curve',
    ]);
    expect(
      schemas.resolve('procedural', length, [
        [0, 1],
        [1, 0],
      ])['x-label'],
      'Keyframes',
    );
    final choices = schemas.choices(
      'dimensions',
      schemas.root('dimensions')['properties']['regions']['items'],
    );
    expect(choices.map((c) => c['type']), ['string', 'object']);
    expect(choices.first['x-target'], 'regions');
  });

  test('traces nested, weighted and snippet dependencies and rewrites renames atomically', () {
    final input =
        (Creation(Foundation.blank)
              ..key = 'land'
              ..name = 'Land')
            .build();
    final region = input.read('regions/starter.json')
      ..['landBiomes'] = [
        {'biome': 'starter', 'weight': 2},
      ];
    final biome = input.read('biomes/starter.json')
      ..['layers'] = ['snippet/biome-palette/clay'];
    final pack = input
        .write('regions/starter.json', region)
        .write('biomes/starter.json', biome)
        .write('snippet/biome-palette/clay.json', {
          'palette': [
            {'block': 'clay'},
          ],
        });
    final inspect = PackInspector(schemas);
    final index = inspect.index(pack);
    expect(index.errors, isEmpty);
    expect(
      index.dependencies(pack.dimension),
      contains('snippet/biome-palette/clay.json'),
    );
    final renamed = index.rename('biomes/starter.json', 'biomes/new/sub.json');
    final updated = renamed.read('regions/starter.json');
    expect(updated['landBiomes'][0], {'biome': 'new/sub', 'weight': 2});
    expect(updated['seaBiomes'], ['new/sub']);
    expect(region['seaBiomes'], ['starter']);
    expect(inspect.index(renamed).errors, isEmpty);
    expect(
      inspect
          .index(renamed.remove('snippet/biome-palette/clay.json'))
          .errors
          .single,
      contains('clay.json'),
    );
  });
}
