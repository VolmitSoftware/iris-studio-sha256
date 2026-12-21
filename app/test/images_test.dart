import 'dart:typed_data';
import 'dart:io';

import 'package:image/image.dart' as im;
import 'package:test/test.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

void main() {
  final pack =
      (Creation(Foundation.blank)
            ..name = 'Swatch'
            ..key = 'swatch')
          .build();
  final schemas = Schemas(File('lib/assets/schemas.zip').readAsBytesSync());
  final inspector = PackInspector(schemas);
  final pixels = im.Image(width: 3, height: 1, numChannels: 3)
    ..setPixelRgb(0, 0, 0, 1, 3)
    ..setPixelRgb(1, 0, 0, 1, 6)
    ..setPixelRgb(2, 0, 0, 1, 9);
  final source = PngSource(im.encodePng(pixels));
  test('raw RGB decoding, floor and mirror coordinates', () {
    final field = ImageField(source, {
      'type': 'RGB_HEIGHT',
      'outOfBounds': 'MIRROR',
    });
    expect(field.sample(-.1, 0), closeTo(259 / 16777215, 1e-9));
    expect(field.sample(3, 0), field.sample(2, 0));
    expect(field.sample(-2, 0), field.sample(1, 0));
    expect(() => PngSource(Uint8List(60)), throwsFormatException);
    expect(
      () => ImageField(source, {'type': 'GRAYSCALE_HEIGHT'}),
      throwsFormatException,
    );
  });
  test('exact colors win and overlapping non-exact matches are ambiguous', () {
    final map = ImageField(source, {
      'type': 'COLOR_MAP',
      'colors': {'#000103': 'a', '#000109': 'b'},
      'outOfBounds': 'CLAMP',
      'colorTolerance': 7,
    });
    expect(map.target(0, 0), 'a');
    expect(map.target(1, 0), ImageField.ambiguous);
    expect(map.target(2, 0), 'b');
    expect(map.conflicts, 1);
  });
  test('XY placement is reversible through rotation and mirroring', () {
    for (final angle in [0, 90, 180, 270]) {
      final p = ImagePlacement({
        'rotation': 'DEG_$angle',
        'origin': {'x': 9, 'z': -23},
        'sourceOrigin': {'x': 5, 'z': 9},
        'blocksPerPixel': 2.25,
        'mirrorX': true,
      });
      final pos = p.world(-8, 15);
      final back = p.image(pos.x, pos.z);
      expect(back.x, closeTo(-8, 1e-12));
      expect(back.z, closeTo(15, 1e-12));
    }
  });
  test(
    'binding names stay local and map and legend targets follow renames',
    () {
      final dim = pack.read(pack.dimension);
      final binding = MapBindings(dim);
      binding.add('cover', 'coverage', 'MASK');
      binding.add('sectors', 'colours', 'REGION');
      binding.applyMask('sectors', 'cover');
      expect(() => binding.remove('cover'), throwsFormatException);
      binding.rename('cover', 'edge');
      expect(binding.binding('sectors')!['masks'].first['map'], 'edge');
      expect(
        () => binding.add('other', 'colours', 'REGION'),
        throwsFormatException,
      );
      final setup = pack
          .write(pack.dimension, dim)
          .write('images/input.png', source.bytes)
          .write('image-maps/colours.json', {
            'type': 'COLOR_MAP',
            'source': 'input',
            'colors': {'#000103': 'starter'},
            'unknownColor': 'IGNORE',
            'outOfBounds': 'CLAMP',
          })
          .write(
            'images/bw.png',
            im.encodePng(im.Image(width: 1, height: 1, numChannels: 1)),
          )
          .write('image-maps/coverage.json', {
            'type': 'GRAYSCALE_MASK',
            'source': 'bw',
          });
      final index = inspector.index(setup);
      expect(index.errors, isEmpty);
      expect(index.usedBy.keys, isNot(contains('image-maps/edge.json')));
      final changed = index.rename(
        'regions/starter.json',
        'regions/continent.json',
      );
      expect(
        changed.read('image-maps/colours.json')['colors']['#000103'],
        'continent',
      );
      final remapped = inspector
          .index(changed)
          .rename('image-maps/coverage.json', 'image-maps/coverage2.json');
      expect(remapped.read(pack.dimension)['imageMaps'][0]['map'], 'coverage2');
      expect(
        remapped.read(pack.dimension)['imageMaps'][1]['masks'][0]['map'],
        'edge',
      );
      expect(inspector.index(remapped).errors, isEmpty);
    },
  );
}
