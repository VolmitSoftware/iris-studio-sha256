import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/preview.dart';

import 'lib/engine.dart';

// Exercises the same child process and progress callbacks as the desktop app.
Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final scene = Landscape(
    Atlas(File('../app/lib/assets/VolmitAtlas.zip').readAsBytesSync()),
  );
  for (final arg in args) {
    final root = Directory(arg);
    final pack = Pack.open(<String, Uint8List>{
      for (final item
          in root
              .listSync(recursive: true, followLinks: false)
              .whereType<File>())
        if (!item.path.contains('/.git/'))
          item.path.substring(root.path.length + 1): item.readAsBytesSync(),
    });
    final timer = Stopwatch()..start();
    void report(String text, [double? fraction]) {
      if (fraction == null || fraction == 0) {
        stdout.writeln('${timer.elapsed} $text');
      }
    }

    try {
      final cancelled = engine.generate(
        pack,
        1337,
        0,
        0,
        report: (_, [progress]) {
          if (progress != null && progress > .1) engine.cancel();
        },
      );
      try {
        await cancelled;
        throw StateError('Did not cancel');
      } on PreviewCancelled {
        report('Cancelled staging');
      }
      for (final layer in [
        'BIOME',
        'REGION',
        'HEIGHT',
        'CAVE_LAND',
        'BIOME_LAND',
        'BIOME_SEA',
        'RIVER',
        'OBJECT_LOAD',
        'DECORATOR_LOAD',
        'LAYER_LOAD',
      ]) {
        final map = await engine.map(
          pack,
          1337,
          MapRequest(layer, size: layer == 'BIOME' ? 512 : 128),
          report: report,
        );
        if (layer == 'BIOME' && map.at(256, 256) == null) {
          throw StateError('Missing biome');
        }
        report('$layer ${map.subjects.length} map subjects');
        File('../build/${pack.key}-$layer.png').writeAsBytesSync(map.image);
      }
      final source = pack.files.keys.firstWhere(
        (p) => p.startsWith('generators/') && p.endsWith('.json'),
      );
      final grid = await engine.noise(
        pack,
        1337,
        NoiseRequest(source, size: 64),
        report: report,
      );
      if (grid.length != 4096 || grid.any((v) => !v.isFinite)) {
        throw StateError('Invalid sample in $source');
      }
      report('$source at (0, 0) = ${grid[32 * 64 + 32]}');
      for (final (x, z) in [(0, 0), (-1, 2)]) {
        final chunk = await engine.generate(pack, 1337, x, z, report: report);
        if (chunk.x != x || chunk.z != z || chunk.palette.isEmpty) {
          throw StateError('Unexpected chunk');
        }
        File('../build/${pack.key}-chunk-$x-$z.png')
            .writeAsBytesSync(scene.surface(chunk));
        report(
          '${pack.key} ${chunk.x}, ${chunk.z} ${chunk.height} levels, ${chunk.palette.length} blocks',
        );
      }
    } finally {
      await engine.close();
    }
  }
}
