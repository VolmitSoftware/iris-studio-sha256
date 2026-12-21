import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';

void main(List<String> args) {
  for (final arg in args) {
    final root = Directory(arg);
    final files = <String, Uint8List>{};
    for (final item
        in root
            .listSync(recursive: true, followLinks: false)
            .whereType<File>()) {
      final name = item.path
          .substring(root.path.length + 1)
          .replaceAll(Platform.pathSeparator, '/');
      if (!name.split('/').contains('.git')) {
        files[name] = item.readAsBytesSync();
      }
    }
    final pack = Pack.open(files);
    stdout.writeln(
      '${pack.key} · ${files.length} files, ${pack.health.errors.length} errors',
    );
    stdout.writeln(pack.health.errors.take(14).join('\n'));
    final roundTrip = Pack.unzip(pack.zip());
    for (final entry in files.entries) {
      final data = roundTrip.files[entry.key]!;
      if (data.length != entry.value.length) {
        throw StateError('Length changed for ${entry.key}');
      }
      for (var i = 0; i < data.length; i++) {
        if (data[i] != entry.value[i]) {
          throw StateError('Byte $i changed for ${entry.key}');
        }
      }
    }
    stdout.writeln('Verified every file in ${pack.key}');
  }
}
