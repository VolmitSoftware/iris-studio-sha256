import 'dart:convert';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/project_search.dart';
import 'package:test/test.dart';

void main() {
  const file = 'biomes/woods.json';
  final source = Pack('valley', {
    'dimensions/valley.json': encodeDocument({'fluidHeight': 65, 'offset': -3}),
    file: encodeDocument({
      'layers': [
        {
          'palette': [
            {'block': 'minecraft:oak_stairs'},
            {'block': 'minecraft:oak_stairs'},
          ],
        },
      ],
      'custom_key': true,
      'flags': ['oak', 'birch'],
    }),
    'biomes/bad.json': utf8.encode('{'),
    'images/bg.png': utf8.encode('{"ignore":true}'),
  });
  final search = ProjectSearch();
  test(
    'nested keys, values and list positions preserve exact resource trails',
    () {
      final hits = search
          .find(source, source.files.keys, 'oak stairs')
          .toList();
      expect(hits, hasLength(2));
      expect(hits.first.file, file);
      expect(hits.first.hit.steps, ['layers', 0, 'palette', 0, 'block']);
      expect(hits.last.hit.label, 'layers › #1 › palette › #2 › block');
      expect(
        search.find(source, [file], 'palette #2 block').single.hit,
        same(hits.last.hit),
      );
      expect(search.find(source, [file], 'birch').single.hit.steps, [
        'flags',
        1,
      ]);
      expect(
        search.find(source, source.files.keys, 'fluid height').single.hit.value,
        '65',
      );
      expect(search.find(source, [file], 'customKey').single.hit.value, 'true');
      expect(search.find(source, source.files.keys, 'ignore'), isEmpty);
      expect(
        search.find(source, source.files.keys, '-3').single.hit.value,
        '-3',
      );
    },
  );
  test(
    'edited files alone invalidate existing hits and undo restores them',
    () {
      final before = search.find(source, source.files.keys, 'customKey').single;
      final next = source.write(file, {'newSetting': 'hello'});
      expect(search.find(next, next.files.keys, 'customKey'), isEmpty);
      expect(
        search.find(next, next.files.keys, 'hello').single.hit.label,
        'newSetting',
      );
      expect(
        search.find(source, source.files.keys, 'customKey').single.hit,
        same(before.hit),
      );
      expect(search.find(next.remove(file), [file], 'hello'), isEmpty);
    },
  );
}
