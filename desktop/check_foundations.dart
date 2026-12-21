import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

import 'lib/engine.dart';

/// Generate raw volumes offline. Count material runs, enclosed spaces, and
/// elevated solid spans instead of inferring the terrain from the map color.
Future<void> main(List<String> args) async {
  final home = File('../build/engine-path').readAsStringSync().trim();
  final schemas = Schemas(
    File('../app/lib/assets/schemas.zip').readAsBytesSync(),
    File('../app/lib/assets/registry.zip').readAsBytesSync(),
  );
  final inspector = PackInspector(schemas);
  final atlas = Atlas(
    File('../app/lib/assets/VolmitAtlas.zip').readAsBytesSync(),
  );
  final preview = Landscape(atlas);
  final dir = Directory('../build/foundations')..createSync();
  final failures = <String>[];
  final capture = args.contains('--samples');
  final selected = args.where((arg) => arg != '--samples').toSet();
  final samples = Directory('${dir.path}/samples');
  if (capture) samples.createSync(recursive: true);
  final catalog = LandscapeCatalog(
    File('../app/lib/assets/landscapes.zip').readAsBytesSync(),
  );
  for (final preset in [
    Foundation.skylands,
    Foundation.cavernous,
    Foundation.underworld,
    ...Foundation.values.where((t) => t != Foundation.skylands && !t.roof),
  ]) {
    if (selected.isNotEmpty && !selected.contains(preset.name)) continue;
    final draft = Creation(preset, catalog: catalog)
      ..name = preset.title
      ..key = preset.name;
    final source = draft.build();
    final output = '${dir.path}/${preset.name}';
    File('$output.zip').writeAsBytesSync(source.zip());
    final pack = Pack.unzip(source.zip());
    final errors = inspector.index(pack).exportErrors;
    if (errors.isNotEmpty) failures.add('$preset registry $errors');
    final engine = Engine(home);
    try {
      int elevated = 0, covered = 0, air = 0, water = 0, lava = 0, solid = 0;
      final surfaces = <int>{};
      bool captured = false;
      final scenes = <Chunk>[];
      final detail =
          capture && preset.habitats.isNotEmpty ||
          preset.roof ||
          preset == Foundation.skylands ||
          preset == Foundation.islands ||
          preset == Foundation.volcanic;
      for (final (x, z) in [
        (0, 0),
        (-7, 12),
        if (detail) ...[
          (12, -10),
          (-28, 4),
          (29, 28),
          (-53, -10),
          (36, -64),
          (0, 64),
          (72, 9),
        ],
      ]) {
        final chunk = await engine.generate(pack, 1337, x, z);
        if (capture) scenes.add(chunk);
        final previous = elevated;
        for (int col = 0; col < 256; col++) {
          int gap = 0, highest = chunk.minY;
          bool found = false, sky = false, cavity = false;
          for (int y = 0; y < chunk.height; y++) {
            final worldY = y + chunk.minY;
            final b = chunk.block(col, y);
            if (isAir(b)) {
              gap++;
              if (worldY < draft.sea && worldY > chunk.minY + 10) air++;
              continue;
            }
            if (b.contains(':water') || b == 'water') water++;
            if (b.contains(':lava') || b == 'lava') lava++;
            if (found && gap >= 30 && worldY > draft.sea + 30) sky = true;
            if (found && gap >= 12 && worldY > draft.sea + 6) cavity = true;
            found = true;
            solid++;
            highest = worldY;
            gap = 0;
          }
          if (sky) elevated++;
          if (cavity && highest >= draft.ceiling - 5) covered++;
          surfaces.add(highest);
        }
        if (!captured &&
            (preset != Foundation.skylands || elevated > previous)) {
          File('$output.png').writeAsBytesSync(
            preview.surface(chunk, cut: preset.roof ? draft.sea + 49 : null),
          );
          if (capture) {
            scenes.remove(chunk);
            scenes.insert(0, chunk);
          }
          captured = true;
        }
      }
      if (capture) {
        final folder = Directory('${samples.path}/${preset.name}')
          ..createSync(recursive: true);
        for (final (i, chunk) in scenes.indexed) {
          File('${folder.path}/$i.bin').writeAsBytesSync(
            chunk.data.buffer.asUint8List(
              chunk.data.offsetInBytes,
              chunk.data.lengthInBytes,
            ),
          );
        }
      }
      final levels = surfaces.toList()..sort();
      stdout.writeln(
        '${draft.name}   ${levels.first}…${levels.last}   spans $elevated   roof $covered   air $air   lava $lava   water $water',
      );
      if (solid == 0) failures.add('$preset no terrain');
      if (preset == Foundation.skylands && elevated == 0) {
        failures.add('missing islands');
      }
      if (preset.roof && covered == 0) failures.add('$preset missing ceiling');
      if (preset.caves && air == 0) failures.add('$preset no carving');
      if (preset.fluid == 'lava' && lava == 0) failures.add('$preset no lava');
      if (preset == Foundation.islands && water == 0) failures.add('no ocean');
      if (preset == Foundation.sandbox && surfaces.length != 1) {
        failures.add('sandbox varies');
      }
    } catch (e) {
      failures.add('$preset $e');
      stderr.writeln('$preset $e');
    } finally {
      await engine.close();
    }
  }
  if (failures.isNotEmpty) throw StateError(failures.join('\n'));
}
