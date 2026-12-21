import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';

import 'lib/engine.dart';

Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final scene = Landscape(
    Atlas(File('../app/lib/assets/VolmitAtlas.zip').readAsBytesSync()),
  );
  for (final type in Foundation.values) {
    final draft = Creation(type)
      ..key = type.name
      ..name = type.title;
    final pack = Pack.unzip(draft.build().zip());
    if (type == Foundation.overworld) {
      final trees =
          (Creation(type)
                ..key = 'forest'
                ..name = 'Forest'
                ..trees = true)
              .build();
      final variants = await engine.models(trees, 'procedural/trees/canopy');
      if (variants.length != 6) throw StateError('Missing variants');
      File('../build/tree.png')
          .writeAsBytesSync(variants.first.render(scene.atlas));
    }
    final chunk = await engine.generate(pack, 1337, 0, 0);
    if (type == Foundation.blank &&
        chunk.surface(0, null) + chunk.minY != 159) {
      throw StateError('Incorrect starter height');
    }
    File('../build/${type.name}.png').writeAsBytesSync(scene.surface(chunk));
    stdout.writeln('${type.name} ${chunk.palette}');
  }
  await engine.close();
}
