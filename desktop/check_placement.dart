import 'dart:io';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_map.dart';

import 'lib/engine.dart';

Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final pack = Pack.unzip(File(args.first).readAsBytesSync());
  final file = pack.dimension;
  final doc = pack.read(file);
  final placement = doc['structures'][0];
  final key = placement['structures'].first as String;
  Future<Set<StartChunk>> starts(
    Pack input,
    String target, {
    int x = 0,
    int seed = 1337,
  }) async {
    final r = MapRequest(
      'BIOME',
      structure: target,
      x: x,
      size: 256,
      scale: 8,
      water: false,
    );
    final map = await engine.map(input, seed, r);
    final checked = PreviewMap.decode(PreviewMap.encode(map, seed), r, seed);
    if (!map.exact || checked.starts.length != map.starts.length) {
      throw StateError('Candidate data did not survive transfer');
    }
    stdout.writeln(
      '$target seed $seed at $x: ${checked.starts.length} candidate chunks',
    );
    return checked.starts.toSet();
  }

  try {
    final all = await starts(pack, '*');
    final base = await starts(pack, key);
    if (base.isEmpty || !all.containsAll(base)) {
      throw StateError('Missing placement');
    }
    final overlap = await starts(pack, key, x: -512);
    if (!overlap.containsAll(base.where((p) => p.x < 32)) ||
        !base.containsAll(overlap.where((p) => p.x >= -64))) {
      throw StateError('Starts shifted while panning');
    }
    if ((await starts(pack, key, seed: 1842)).difference(base).isEmpty ||
        !(await starts(pack, key)).containsAll(base)) {
      throw StateError('Seed mismatch');
    }
    if (pack.files.containsKey('structures/old-mill.json') &&
        (await starts(pack, 'old-mill')).isEmpty) {
      throw StateError('Missing region placement');
    }
    placement['distribution'] = 'DENSITY';
    placement['density'] = 0;
    if ((await starts(pack.write(file, doc), key)).isNotEmpty) {
      throw StateError('Zero density');
    }
    placement['distribution'] = 'CONCENTRIC_RINGS';
    placement['ringCount'] = 6;
    placement['ringDistance'] = 12;
    placement['ringSpread'] = 3;
    if ((await starts(pack.write(file, doc), key)).length != 6) {
      throw StateError('Ring count');
    }
  } finally {
    await engine.close();
  }
}
