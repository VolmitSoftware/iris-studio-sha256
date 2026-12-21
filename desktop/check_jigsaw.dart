import 'dart:io';
import 'dart:convert';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/jigsaw_kits.dart';

import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/atlas.dart';

import 'lib/engine.dart';

Future<void> main() async {
  final atlas = Atlas(
    File('../app/lib/assets/VolmitAtlas.zip').readAsBytesSync(),
  );
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  var pack =
      (Creation(Foundation.overworld)
            ..name = 'Crossroads'
            ..key = 'crossroads')
          .build();
  for (final (i, name) in jigsawTemplates.indexed) {
    pack = pack.insertKit('scene-$i', name, parent: pack.dimension);
  }
  File('../build/crossroads.zip').writeAsBytesSync(pack.zip());
  try {
    for (final (i, name) in jigsawTemplates.indexed) {
      for (final seed in [1337, 1, 2, 15, 83, -31]) {
        final data = await engine.assemble(
          pack,
          1337,
          'structures/scene-$i.json',
          seed,
        );
        File('../build/assembly-$i-$seed.json')
            .writeAsStringSync(jsonEncode(data));
        final result = data['replay'];
        final replay = JigReplay.read(data);
        if (replay.placed.length != data['transforms'].length) {
          throw StateError('Transform count mismatch');
        }
        final last = replay.steps.length - 1;
        if (seed == 1337) {
          File('../build/jig-$i.png').writeAsBytesSync(replay.draw(last));
          File('../build/jig-model-$i.png').writeAsBytesSync(
            replay.model(pack, last, roof: i < 2 ? 1 : null).render(atlas),
          );
        }
        for (final n in replay.placed) {
          final step = replay.steps[n], p = step.placement!;
          final box = JigBox.around(
            JigGraph(pack).dimensions(p.object),
            p.point,
            p.turn,
          );
          if (box.caption != step.bounds?.caption) {
            throw StateError('Unexpected bounds for ${p.object}');
          }
        }
        stdout.writeln(
          '$name $seed  ${result["outcome"]}   ${result["steps"].length} steps  ${data["diagnostics"]}',
        );
        if (!result['outcome'].startsWith('COMPLETE') ||
            data['transforms'].length < 2) {
          throw StateError('No assembly');
        }
      }
    }
    final chunk = await engine.generate(pack, 1337, 0, 0);
    stdout.writeln('Generated ${chunk.height} levels.');
  } finally {
    await engine.close();
  }
}
