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
  test('field PNG preserves all palette stops and invalid sample markers', () {
    final data = Float32List.fromList([
      for (int i = 0; i < 128 * 128; i++) (i % 512) / 255 - 1,
    ]);
    for (final colours in NoiseColours.values) {
      for (final invalid in [false, true]) {
        data[0] = invalid ? double.nan : -1;
        final png = NoiseGrid(data, 128).image(colours: colours);
        final image = im.decodePng(png)!;
        for (int i = 0; i < 512; i++) {
          final p = image.getPixel(i % 128, i ~/ 128);
          final rgb = p.r.toInt() << 16 | p.g.toInt() << 8 | p.b.toInt();
          expect(rgb, colours.color(data[i]));
        }
      }
    }
  });

  test('short snippet keys resolve in the generator and style folders', () {
    final draft = pack.write(path, {'composite': ['snippet/hill']})
      .write('snippet/generator/hill.json', {'style': 'snippet/height'})
      .write('snippet/style/height.json', {'expression': 'fixed'})
      .write('expressions/fixed.json', {'expression': '0.375'});
    expect(NoiseSketch(draft, atlas, 123).sampler(path)(0, 0), .375);
  });
  test('branch moves reindex nested destinations and preserve snippets', () {
    final graph = NoiseGraph(
      pack
          .write(path, {
            'composite': [
              {
                'custom': 42,
                'fracture': ['snippet/generator-layer/river'],
              },
              {
                'fracture': [
                  <String, dynamic>{'seed': 80},
                ],
              },
            ],
          })
          .read(path),
    );
    for (final target in <List<int>>[
      [],
      [0],
      [0, 0],
      [1, 9],
      [-1],
    ]) {
      expect(() => graph.connect([0], target), throwsFormatException);
    }
    expect(graph.canConnect([1], [0, 0]), isFalse);
    expect(graph.canConnect([0, 0], [0]), isFalse);
    final moved = graph.connect([0], [1, 0]);
    expect(moved, [0, 0, 0]);
    expect(graph.at(moved)['custom'], 42);
    expect(graph.at([...moved, 0]), 'snippet/generator-layer/river');
    expect(graph.connect([...moved, 0], []), [1]);
    expect(graph.at(moved).containsKey('fracture'), isFalse);
    expect(graph.at([1]), 'snippet/generator-layer/river');
    expect(graph.canConnect([0], [0, 0]), isFalse);
    expect(graph.connect(moved, [0]), [0, 1]);
    expect(graph.at([0, 0]).containsKey('fracture'), isFalse);
  });

  test('fractures ignore disabled children and center on half opacity', () {
    final source = pack
        .write('expressions/ramp.json', {'expression': 'x'})
        .write('expressions/constant.json', {'expression': '0.75'});
    final sample = NoiseSketch(source, atlas, 42).sampler(
      path,
      override: {
        'composite': [
          {
            'style': {'expression': 'ramp'},
            'offsetX': 8,
            'zoom': 2,
            'fracture': [
              {'enabled': false, 'offsetY': 63},
              {
                'style': {'expression': 'constant'},
                'opacity': .4,
              },
            ],
          },
        ],
      },
    );
    expect(sample(3, 9), closeTo((3 + .1) / 2 + 8, 1e-12));
  });

  test('negative lattice interpolation, cliff steps and cell controls', () {
    final sketch = NoiseSketch(
      pack.write('expressions/curve.json', {'expression': '(x*x+y*y)/100'}),
      atlas,
      -13,
    );
    double sample(Map<String, dynamic> settings) => sketch.sampler(
      path,
      override: {
        'composite': [
          {
            'style': {'expression': 'curve'},
          },
        ],
        ...settings,
      },
    )(-3, -3);
    expect(sample({}), closeTo(.18, 1e-12));
    expect(sample({'surfaceDetail': 0}), closeTo(.36, 1e-12));
    expect(sample({'surfaceDetail': .5}), closeTo(.27, 1e-12));
    expect(
      sample({'cliffHeightMin': 17, 'cliffHeightMax': 17}),
      closeTo(51 / 255, 1e-12),
    );
    expect(
      sample({
        'cellFractureShuffle': 0,
        'cellPercentSize': 0,
        'cellFractureHeight': .25,
      }),
      closeTo(.045, 1e-12),
    );
    final cells = sketch.sampler(
      path,
      override: {
        'composite': [
          {
            'style': {'expression': 'curve', 'cellularFrequency': 1},
          },
        ],
      },
    );
    expect(cells(0, 0), cells(.01, .01));
    expect(cells(0, 0), isNot(cells(512, 512)));
  });

  test(
    'selected statistics use only finite samples inside half-open bounds',
    () {
      final grid = NoiseGrid(
        Float32List.fromList([75, -1, .5, 80, double.nan, 2, 33, 21, 34]),
        3,
      );
      final stats = NoiseStats(grid, const MapBounds(1, 0, 3, 2));
      expect(stats.invalid, 1);
      expect(stats.count, 3);
      expect(stats.clipped, 2);
      expect(stats.mean, .5);
      expect([stats.min, stats.max], [-1, 2]);
      expect(stats.histogram.first, 1);
      expect(stats.histogram.last, 1);
      expect(stats.histogram.reduce((a, b) => a + b), 3);
      expect(NoiseStats(grid, const MapBounds(1, 1, 2, 2)).mean, isNaN);
      for (final box in const [
        MapBounds(1, 0, 1, 2),
        MapBounds(-1, 0, 1, 2),
        MapBounds(0, 0, 4, 3),
      ]) {
        expect(() => NoiseStats(grid, box), throwsFormatException);
      }
    },
  );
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
