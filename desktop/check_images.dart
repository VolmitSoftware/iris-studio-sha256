import 'dart:io';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/resources.dart';

import 'lib/engine.dart';

Future<void> main() async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final pack = Pack.unzip(File('../build/images.zip').readAsBytesSync());
  int checked = 0;
  double worst = 0;
  try {
    for (final file in pack.files.keys.where(
      (k) => k.startsWith('image-maps/'),
    )) {
      final offline = ImageField.load(pack, loadKey(file));
      final grid = NoiseRequest(file, span: 256, size: 64);
      final samples = await engine.noise(pack, 1337, grid);
      for (int i = 0; i < samples.length; i++) {
        final x = (i % 64 - 32) * 4.0, z = (i ~/ 64 - 32) * 4.0;
        final local = offline.sample(x, z);
        final error = (samples[i] - local).abs();
        if (error > worst) worst = error;
        if (!error.isFinite || error > 1e-5) {
          throw StateError('$file [$x,$z] local $local, Iris ${samples[i]}');
        }
        checked++;
      }
    }
    stdout.writeln(
      'Checked $checked scalar samples, largest difference $worst',
    );
  } finally {
    await engine.close();
  }
}
