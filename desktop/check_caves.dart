import 'dart:io';

import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';

import 'lib/engine.dart';

Future<void> main() async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  var pack =
      (Creation(Foundation.overworld)
            ..name = 'Underground'
            ..key = 'underground')
          .build();
  final dim = pack.read(pack.dimension);
  dim['caves'] = [
    for (final (i, _) in caveTemplates.entries.indexed) 'trial-$i',
  ];
  pack = pack.write(pack.dimension, dim);
  for (final (i, t) in caveTemplates.values.indexed) {
    pack = pack.write('caves/trial-$i.json', t);
  }
  try {
    for (final (i, name) in [...caveTemplates.keys, 'Combined'].indexed) {
      final key = i < caveTemplates.length ? 'caves/trial-$i.json' : null;
      final data = await engine.cave(pack, 1337, CavePosition(key, offset: i));
      stdout.writeln('$name · ${data.counts}');
      if (!data.exact || data.counts.reduce((a, b) => a + b) != 262144) {
        throw StateError('Invalid volume');
      }
      if (data.counts[CaveCell.rock.index] == CaveVolume.total ||
          (name == 'Flooded chambers' &&
              data.counts[CaveCell.water.index] == 0) ||
          (name == 'Magma tubes' && data.counts[CaveCell.lava.index] == 0)) {
        throw StateError('Missing cave geometry or fluid for $name');
      }
      if (name == 'Noise network' && data.density == null) {
        throw StateError('Missing density');
      }
      for (final mode in CavePlane.values) {
        File('../build/cave-$i-${mode.name}.png')
            .writeAsBytesSync(data.render(mode, 52));
      }
    }
    final chunk = await engine.generate(pack, 1337, 0, 0);
    stdout.writeln('Generated ${chunk.height} levels');
    File('../build/caves.zip').writeAsBytesSync(pack.zip());
  } finally {
    await engine.close();
  }
}
