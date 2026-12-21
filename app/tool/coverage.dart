import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

void main(List<String> args) {
  final schemas = Schemas(
    File('lib/assets/schemas.zip').readAsBytesSync(),
    File('lib/assets/registry.zip').readAsBytesSync(),
  );
  stdout.writeln(
    '${schemas.types.length} types, ${schemas.snippets.length} snippet types',
  );
  final inspector = PackInspector(schemas);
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
    final idx = inspector.index(pack);
    stdout.writeln(
      '${pack.key} ${idx.byType.keys.length} types, ${idx.reachable.length} reachable, ${idx.uses.values.expand((e) => e).length} links, ${idx.errors.length} errors, ${idx.notes.length} notes. ${timer.elapsed}',
    );
    stdout.writeln(idx.errors.take(9).join('\n'));
    stdout.writeln(idx.notes.take(4).join('\n'));
    stdout.writeln(
      'Unlisted keys ${idx.unrecognized.values.expand((v) => v).toSet()}',
    );
    stdout.writeln(
      'Missing targets ${idx.usedBy.keys.where((p) => !pack.files.containsKey(p)).map((p) => p.split("/").first).toSet()}',
    );
  }
}
