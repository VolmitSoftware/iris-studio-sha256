import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/expression.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise.dart';
import 'package:test/test.dart';

void main() {
  final atlas = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'field'
            ..name = 'Field')
          .build();
  const path = 'generators/terrain.json';
  test('the atlas contains every style and all templates are renderable', () {
    expect(atlas.names.toSet(), hasLength(186));
    for (final name in atlas.names) {
      expect(atlas.source(name, 0)(1, -35), inInclusiveRange(0, 1));
    }
    for (final template in noiseTemplates.keys) {
      final doc = pack.read(path);
      NoiseGraph(doc).replace(template);
      final result = NoiseSketch(
        pack.write(path, doc),
        atlas,
        1337,
      ).sample(const NoiseRequest(path, size: 48));
      expect(result.min, lessThan(result.max), reason: template);
      expect(result.invalid, 0);
      expect(im.decodePng(result.image())!.width, 48);
      expect(im.decodePng(result.image(relief: true, turn: 3))!.width, 704);
    }
  });
  test(
    'duplicates keep independent children and deletion drops empty fracture',
    () {
      final graph = NoiseGraph(pack.read(path));
      final child = graph.add(
        [0],
        {
          'seed': 49,
          'style': {'style': 'STATIC'},
        },
      );
      expect(graph.at(child)['seed'], 49);
      final copy = graph.move([0], 1, duplicate: true);
      expect(copy, [1]);
      graph.at([1, 0])['seed'] = 511;
      expect(graph.at([0, 0])['seed'], 49);
      graph.move([0, 0], 0, remove: true);
      expect(graph.at([0]).containsKey('fracture'), isFalse);
      expect(graph.nodes().toList(), [
        [0],
        [1],
        [1, 0],
      ]);
      graph.move([1], -1);
      expect(graph.at([0, 0])['seed'], 511);
    },
  );
  test(
    'Paralithic precedence, lazy branches, constants and 2D coordinates',
    () {
      double sample(String s) =>
          Formula(s, {'radius': (_, _) => 20}).parse()(3, 4);
      expect(sample('2 ^ 3 ^ 2'), 64);
      expect(sample('-2 ** 2'), 4);
      expect(sample('if(0,1/0,|1 - 7|)'), 6);
      expect(sample('1 || 0 && 0'), 0);
      expect(sample('sin(pi/2)+sqrt(x*x+y*y) / radius'), 1.25);
      expect(sample('1e-3 * 1e3 + z'), 0);
      expect(sample('x <= y && y != 5'), 1);
      expect(
        sample(expressionTemplates['Rings']!),
        closeTo(.5 + math.sin(5 / 16) * .5, 1e-9),
      );
      expect(() => sample('1+'), throwsFormatException);
      expect(() => sample('f(2)'), throwsFormatException);
    },
  );
  test('non-finite and out-of-range samples are counted separately', () {
    final grid = NoiseGrid(Float32List.fromList([.2, 2, -.1, double.nan]), 2);
    expect(grid.invalid, 1);
    expect(grid.clipped, 2);
    expect(grid.histogram.reduce((a, b) => a + b), 3);
    expect(NoiseColours.terrain.color(double.nan), 0xff2daa);
    expect(NoiseColours.signed.color(-1), 0x173b66);
    expect(NoiseColours.terrain.color(1), 0xf4f1de);
  });
}
