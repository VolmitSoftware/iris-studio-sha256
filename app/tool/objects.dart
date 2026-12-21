import 'dart:io';

import 'package:iris_studio/iob.dart';

void main(List<String> arguments) {
  for (final root in arguments) {
    var objects = 0, blocks = 0, tiles = 0;
    for (final file in Directory(
      '$root/objects',
    ).listSync(recursive: true, followLinks: false).whereType<File>()) {
      if (!file.path.endsWith('.iob')) continue;
      try {
        final object = FixedObject.read(file.readAsBytesSync());
        objects++;
        blocks += object.model.voxels.length;
        tiles += object.tiles;
      } catch (e) {
        stderr.writeln('${file.path} · $e');
        exitCode = 1;
      }
    }
    stdout.writeln(
      '$root · $objects models, $blocks visible blocks, $tiles tile records',
    );
  }
}
