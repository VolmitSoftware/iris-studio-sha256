import 'dart:io';
import 'dart:math' as math;

import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';

import 'lib/engine.dart';

/// Read the pack exported by tool/noise-graph.cjs and exercise its authored
/// generator, then compare deterministic composition against the native engine.
Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final pack = Pack.unzip(File(args.single).readAsBytesSync());
  const path = 'generators/terrain.json';
  const grid = NoiseRequest(path, size: 64, x: -12, z: 21, span: 96);
  final atlas = NoiseAtlas(
    File('../app/lib/assets/noise.zip').readAsBytesSync(),
  );
  try {
    final samples = NoiseGrid(await engine.noise(pack, 1337, grid), grid.size);
    if (samples.invalid != 0 || samples.min >= samples.max) {
      throw StateError('Empty or invalid generator');
    }
    stdout.writeln(
      'Iris sampled the authored generator from ${samples.min} to ${samples.max}.',
    );
    final chunk = await engine.generate(pack, 1337, -1, 1);
    if (chunk.palette.isEmpty || chunk.x != -1 || chunk.z != 1) {
      throw StateError('Failed to generate the edited terrain.');
    }
    final trial = pack
        .write('expressions/check.json', {
          'expression': '0.5 + 0.4 * sin(x/12) * cos(y/8)',
        })
        .write(path, {
          'seed': 100,
          'opacity': .85,
          'zoom': 1.25,
          'exponent': 1.2,
          'surfaceDetail': .3,
          'offsetX': -3,
          'offsetZ': 12,
          'cliffHeightMin': 19,
          'cliffHeightMax': 19,
          'composite': [
            {
              'seed': 0,
              'style': {'expression': 'check'},
              'zoom': 1.4,
              'opacity': .7,
              'parametric': true,
              'negative': true,
              'fracture': [
                {
                  'seed': 1,
                  'style': {'expression': 'check'},
                  'opacity': .6,
                },
                {
                  'seed': 2,
                  'style': {'expression': 'check'},
                  'enabled': false,
                  'offsetY': 22,
                },
              ],
            },
            {
              'seed': 3,
              'style': {'expression': 'check'},
              'opacity': .35,
              'offsetX': 5,
            },
          ],
        });
    final exact = await engine.noise(trial, 1337, grid);
    final sketch = NoiseSketch(trial, atlas, 1337).sample(grid);
    double error = 0;
    for (int i = 0; i < exact.length; i++) {
      error = math.max(error, (exact[i] - sketch.data[i]).abs());
    }
    if (!error.isFinite || error > .00001) {
      throw StateError(
        'Expression composition differs by $error. First sample ${exact.first} vs ${sketch.data.first}',
      );
    }
    stdout.writeln(
      'Generated a chunk and matched ${exact.length} expression, fracture, cliff and smoothing samples within $error.',
    );
  } finally {
    await engine.close();
  }
}
