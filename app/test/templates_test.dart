import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';

import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/templates.dart';
import 'package:test/test.dart';

void main() {
  final schemas = Schemas(File('lib/assets/schemas.zip').readAsBytesSync());
  final inspector = PackInspector(schemas);
  final source =
      (Creation(Foundation.overworld)
            ..name = 'Ridge route'
            ..key = 'ridge'
            ..trees = true
            ..spawns = true
            ..model = Uint8List.fromList([1, 2, 3]))
          .build();
  StudioTemplate capture(String path, {Set<String> editable = const {}}) {
    final item = StudioTemplate.capture(
      inspector.index(source),
      path,
      'Autumn',
      schemas,
      editable: editable,
    );
    return StudioTemplate.open(item.zip(), schemas);
  }

  test(
    'template selection lists the name and root settings before nested fields',
    () {
      final project = source.write(source.dimension, {
        'deposits': [
          for (var i = 0; i < 30; i++) {'minHeight': i},
        ],
        'fluidHeight': 62,
        'name': 'Ridge route',
      });
      final fields = StudioTemplate.fields(project, project.dimension, schemas);
      expect(fields.map((f) => f.label).take(2), ['name', 'fluidHeight']);
      expect(fields.last.id, '["deposits",29,"minHeight"]');
      expect(fields.last.value, 29);
    },
  );

  test('imports nested biome dependencies without changing existing keys', () {
    const name = '["name"]', high = '["generators",0,"max"]';
    final item = capture('biomes/starter.json', editable: {name, high});
    expect(
      item.source.files.keys,
      unorderedEquals([
        'biomes/starter.json',
        'generators/terrain.json',
        'objects/landmark.iob',
        'procedural/trees/canopy.json',
      ]),
    );
    final result = item.instantiate(source, 'red', {
      name: 'Red forest',
      high: '77',
    });
    final doc = result.read('biomes/red.json');
    expect(doc['name'], 'Red forest');
    expect(doc['generators'].first['max'], 77);
    expect(doc['generators'].first['generator'], 'terrain-2');
    expect(doc['objects'].first['place'], ['landmark-2']);
    expect(doc['proceduralObjects']['recipes'].first['place'], [
      'procedural/trees/canopy-2',
    ]);
    expect(result.files['objects/landmark-2.iob'], [1, 2, 3]);
    for (final e in source.files.entries) {
      expect(result.files[e.key], same(e.value));
    }
    expect(
      () => item.instantiate(source, 'red', {high: 'abc'}),
      throwsFormatException,
    );
    expect(
      () => item.instantiate(source, 'starter', {}),
      throwsFormatException,
    );
    expect(
      () => item.instantiate(source, '../path', {}),
      throwsFormatException,
    );
  });
  test('spawner templates include entities and their loot tables', () {
    final item = capture('spawners/night.json');
    expect(
      item.source.files.keys,
      unorderedEquals([
        'spawners/night.json',
        'entities/stalker.json',
        'loot/drops.json',
      ]),
    );
    final result = item.instantiate(source, 'dawn', {});
    expect(
      result.read('spawners/dawn.json')['spawns'].first['entity'],
      'stalker-2',
    );
    expect(result.read('entities/stalker-2.json')['loot']['tables'], [
      'drops-2',
    ]);
  });
  test('whole projects preserve extra files and redirect self references', () {
    final world =
        (Creation(Foundation.cavernous)
              ..name = 'Cold caverns'
              ..key = 'cave')
            .build()
            .write('extras/note.txt', utf8.encode('mine'));
    final item = StudioTemplate.capture(
      inspector.index(world),
      world.dimension,
      'Cave',
      schemas,
    );
    final copy = StudioTemplate.open(
      item.zip(),
      schemas,
    ).instantiate(null, 'deep', {});
    expect(copy.key, 'deep');
    expect(copy.read(copy.dimension)['upperDimension'], 'deep');
    expect(copy.files['extras/note.txt'], utf8.encode('mine'));
    expect(copy.files.containsKey(world.dimension), isFalse);
    expect(copy.files.keys, isNot(contains('iris-template.json')));
    expect(inspector.index(copy).errors, isEmpty);
  });
  test('rejects private files, incomplete dependencies and ordinary ZIPs', () {
    expect(
      () => source.write('nested/service-account.json', {}),
      throwsFormatException,
    );
    final broken = source.remove('entities/stalker.json');
    expect(
      () => StudioTemplate.capture(
        inspector.index(broken),
        'spawners/night.json',
        'Broken',
        schemas,
      ),
      throwsFormatException,
    );
    expect(
      () => StudioTemplate.open(source.zip(), schemas),
      throwsFormatException,
    );
  });
}
