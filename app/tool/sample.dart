import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';

void main(List<String> args) {
  final dir = Directory(args.first)..createSync(recursive: true);
  final full = Creation(Foundation.overworld)
    ..key = 'valley'
    ..name = 'River Valley'
    ..regions.add('highlands')
    ..biomes['hills'] = Foundation.frozen
    ..trees = true
    ..flowers = true
    ..caves = true
    ..rivers = true
    ..spawns = true;
  if (args.length > 1) {
    full.model = File(args[1]).readAsBytesSync();
    full.jigsaw = true;
  }
  for (final draft in [
    Creation(Foundation.blank)
      ..name = 'Blank'
      ..key = 'blank',
    full,
  ]) {
    final pack = Pack.unzip(draft.build().zip());
    if (pack.health.errors.isNotEmpty) {
      throw StateError(pack.health.errors.join('\n'));
    }
    for (final file in pack.files.entries) {
      File('${dir.path}/${pack.key}/${file.key}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(file.value);
    }
  }
}
