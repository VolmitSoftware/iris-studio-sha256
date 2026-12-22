import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

import 'lib/engine.dart';

/// Compare the long-lived field worker to a full Iris workspace after changes
/// to the authored generator, nested snippets, expressions and image bytes.
/// Run after tool/noise-graph.cjs and the image map fixture check.
Future<void> main(List<String> args) async {
  final home = File('../build/engine-path').readAsStringSync().trim();
  final full = Engine(home), field = Engine(home);
  final inspector = PackInspector(
    Schemas(File('../app/lib/assets/schemas.zip').readAsBytesSync()),
  );
  Pack load(String file) => Pack.unzip(File(file).readAsBytesSync());
  const terrain = 'generators/terrain.json';
  const expression = 'expressions/check.json';
  const image = 'image-maps/m1-0.json';
  const png = 'images/gray.png';
  bool equal(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<Uint8List> compare(
    Pack pack,
    String path, {
    int seed = 1337,
    Uint8List? previous,
  }) async {
    final inputs = NoiseInputs(inspector.index(pack), path);
    final deps = inputs.standalone;
    if (deps == null) throw StateError('Missing dependency for $path');
    final request = NoiseRequest(path, size: 128, span: 96, x: -12, z: 21);
    final values = await Future.wait([
      full.noise(pack, seed, request),
      field.sampleField(deps, seed, request),
    ]);
    final data = Uint8List.view(values.last.buffer);
    if (!equal(Uint8List.view(values.first.buffer), data) ||
        values.last.any((n) => !n.isFinite) ||
        values.last.every((n) => n == values.last.first)) {
      throw StateError('Unexpected or inconsistent field for $path');
    }
    if (previous != null && equal(data, previous)) {
      throw StateError('Stale samples for $path');
    }
    stdout.writeln(
      'Matched ${values.last.length} samples for $path with ${deps.files.keys.join(", ")}',
    );
    return data;
  }

  try {
    final pack = load(args.first);
    final initial = await compare(pack, terrain);
    final edited = pack.write(terrain, {...pack.read(terrain), 'zoom': 1.25});
    final changed = await compare(edited, terrain, previous: initial);
    await compare(edited, terrain, seed: 481, previous: changed);
    final nested = pack
        .write(expression, {'expression': '0.5 + 0.4 * sin(x/12) * cos(y/8)'})
        .write('snippet/style/field.json', {'expression': 'check'})
        .write('snippet/generator/warp.json', {
          'seed': 0,
          'style': 'snippet/style/field',
        })
        .write(terrain, {
          'seed': 100,
          'composite': ['snippet/generator/warp'],
        });
    final linked = await compare(nested, terrain);
    final modified = nested.write(expression, {
      'expression': '0.5 + 0.2 * cos(x/7) * sin(y/13)',
    });
    await compare(modified, terrain, previous: linked);
    await compare(modified, expression);
    final maps = load(args.last);
    final gray = await compare(maps, image);
    await compare(
      maps.write(png, maps.files['images/wide.png']!),
      image,
      previous: gray,
    );
    if (!equal(gray, await compare(maps, image))) {
      throw StateError('Undo left stale image data');
    }
    if (!equal(initial, await compare(pack, terrain))) {
      throw StateError('Reseeding changed the original field');
    }
  } finally {
    await Future.wait([full.close(), field.close()]);
  }
}
