import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/samples.dart';

import 'lib/engine.dart';

/// Rebuild aligned region samples, optionally limiting to named foundations.
/// Without --write the checked-in volumes are left untouched.
Future<void> main(List<String> args) async {
  const assets = '../app/lib/assets';
  final home = File('../build/engine-path').readAsStringSync().trim();
  final catalog = LandscapeCatalog(
    File('$assets/landscapes.zip').readAsBytesSync(),
  );
  final samples = TerrainSamples(File('$assets/samples.zip').readAsBytesSync());
  final selected = args.where((arg) => arg != '--write').toSet();
  final engine = Engine(home);
  try {
    for (final type in Foundation.values) {
      if (selected.isNotEmpty && !selected.contains(type.name)) continue;
      final source =
          (Creation(type, catalog: catalog)
                ..key = type.name
                ..name = type.title)
              .build();
      if (TerrainSamples.fingerprint(source) != samples.version(type)) {
        throw StateError('Rebuild the ${type.name} chunk samples first.');
      }
      final (x, z) = switch (type) {
        Foundation.overworld => (12, -10),
        Foundation.tropical || Foundation.volcanic => (0, 64),
        Foundation.fantasy => (72, 9),
        _ => (0, 0),
      };
      final timer = Stopwatch()..start();
      final data = await engine.generateRegion(source, 1337, x, z);
      final region = RegionVolume.read(data);
      final chunk = await engine.generate(source, 1337, x, z);
      if (region.width != 512 ||
          region.x != (x >> 5) * 32 ||
          region.z != (z >> 5) * 32 ||
          region.height != chunk.height ||
          region.floor != chunk.minY) {
        throw StateError('Unexpected ${type.name} dimensions');
      }
      int matching = 0;
      for (int col = 0; col < 256; col++) {
        for (int y = 0; y < chunk.height; y++) {
          if (region.block(
                (x - region.x) * 16 + col ~/ 16,
                (z - region.z) * 16 + col % 16,
                y + region.floor,
              ) ==
              chunk.block(col, y)) {
            matching++;
          }
        }
      }
      final ratio = matching / (256 * chunk.height);
      stdout.writeln(
        '${type.name}  ${timer.elapsedMilliseconds}ms  ${(ratio * 100).toStringAsFixed(2)}% matching standalone chunk',
      );
      // Adjacent chunks can place objects that cross the sample boundary.
      if (ratio < .95) {
        throw StateError('Unexpected differences for ${type.name}');
      }
      if (args.contains('--write')) {
        final output = File('$assets/regions/${type.name}.gz');
        await output.parent.create(recursive: true);
        final tmp = File('${output.path}.part');
        await tmp.writeAsBytes(Uint8List.fromList(gzip.encode(data)));
        await tmp.rename(output.path);
      }
    }
  } finally {
    await engine.close();
  }
}
