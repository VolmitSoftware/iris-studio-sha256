import 'package:iris_studio/creation.dart';
import 'package:iris_studio/materials.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'layers'
            ..name = 'Layers')
          .build();
  test('all material presets produce independent textured layer stacks', () {
    for (final name in materialPresets.keys) {
      final layers = materialLayers(name);
      final first = PaletteSample(pack, layers, 33);
      expect(first.unresolved, isEmpty);
      expect(first.counts.length, greaterThan(1));
      expect(first.model.voxels, PaletteSample(pack, layers, 33).model.voxels);
      layers.first['palette'].clear();
      expect(materialLayers(name).first['palette'], isNotEmpty);
    }
  });
  test(
    'snippets and block references preserve states and use layer weights',
    () {
      final input = pack
          .write('blocks/wood.json', {
            'block': 'minecraft:oak_log',
            'data': {'axis': 'x'},
          })
          .write('snippet/biome-palette/litter.json', {
            'palette': [
              {'block': 'wood', 'weight': 9},
              {'block': 'minecraft:dirt'},
            ],
          });
      final sample = PaletteSample(input, [
        'snippet/biome-palette/litter',
      ], 301);
      expect(sample.counts['minecraft:oak_log[axis=x]'], greaterThan(245));
      expect(sample.counts['minecraft:dirt'], greaterThan(0));
      expect(sample.unresolved, isEmpty);
    },
  );
}
