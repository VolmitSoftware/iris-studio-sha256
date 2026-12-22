import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/samples.dart';

/// Build the small offline gallery after desktop/check_foundations.dart --samples.
Future<void> main(List<String> args) async {
  const path = '../build/foundations';
  final file = File('lib/assets/samples.zip');
  final iconsOnly = args.contains('--regions-only');
  final archive = iconsOnly
      ? ZipDecoder().decodeBytes(file.readAsBytesSync())
      : Archive();
  final Atlas atlas = await repositoryAtlas('..');
  final catalog = LandscapeCatalog(
    File('lib/assets/landscapes.zip').readAsBytesSync(),
  );
  final renderer = Landscape(atlas);
  for (final type in Foundation.values) {
    final key = type.name;
    if (iconsOnly) {
      final data = File('lib/assets/regions/$key.gz').readAsBytesSync();
      final region = RegionVolume.read(Uint8List.fromList(gzip.decode(data)));
      final frame = region
          .renderer(atlas)
          .render(cut: type.roof ? type.sea + 49 : null);
      final thumbnail = im.copyResize(
        im.Image.fromBytes(
          width: frame.width,
          height: frame.height,
          bytes: frame.rgba.buffer,
          numChannels: 4,
        ),
        width: 128,
        height: 128,
        maintainAspect: true,
        interpolation: im.Interpolation.average,
      );
      archive.add(
        ArchiveFile.bytes('$key/region.png', im.encodePng(thumbnail)),
      );
      continue;
    }
    final draft = Creation(type, catalog: catalog)
      ..key = key
      ..name = type.title;
    final source = Pack.unzip(File('$path/$key.zip').readAsBytesSync());
    if (RevisionJournal().changed(source, draft.build()).isNotEmpty) {
      throw StateError('Regenerate the $key samples first.');
    }
    archive.add(
      ArchiveFile.bytes(
        '$key/source',
        utf8.encode(TerrainSamples.fingerprint(source)),
      ),
    );
    // Highlight representative locations instead of a clipped tree canopy or open ocean.
    final featured = switch (type) {
      Foundation.overworld => (12, -10),
      Foundation.standard => (0, 0),
      Foundation.desert => (0, 0),
      Foundation.volcanic => (0, 64),
      Foundation.islands => (0, 0),
      Foundation.continental => (0, 0),
      Foundation.tropical => (0, 64),
      Foundation.fantasy => (72, 9),
      _ => null,
    };
    final scenes = <({Chunk chunk, double score})>[];
    for (var i = 0; i < (type.habitats.isEmpty ? 2 : 9); i++) {
      final raw = File('$path/samples/$key/$i.bin').readAsBytesSync();
      final chunk = Chunk.read(raw);
      final cut = type.roof ? draft.sea + 49 : null;
      final heights = List.generate(256, (c) => chunk.surface(c, cut));
      final cover = <String, int>{};
      for (final (column, y) in heights.indexed) {
        final material = chunk.block(column, y).split('[').first;
        cover[material] = (cover[material] ?? 0) + 1;
      }
      final relief = heights.reduce(math.max) - heights.reduce(math.min);
      final score =
          cover.values.fold<double>(0, (n, v) => n + math.sqrt(v)) +
          math.min(20, relief) +
          (type == Foundation.skylands && i == 0 ||
                  featured == (chunk.x, chunk.z)
              ? 1000
              : 0);
      scenes.add((chunk: chunk, score: score));
    }
    scenes.sort((a, b) => b.score.compareTo(a.score));
    for (final (i, scene) in scenes.indexed) {
      final chunk = scene.chunk;
      final end =
          chunk.start +
          chunk.height * 256 * (chunk.palette.length > 256 ? 2 : 1);
      final raw = chunk.data.buffer.asUint8List(chunk.data.offsetInBytes, end);
      archive.add(ArchiveFile.bytes('$key/$i.bin', raw));
      final image = im.decodePng(
        renderer.surface(chunk, cut: type.roof ? draft.sea + 49 : null),
      )!;
      final square = im.copyResize(
        image,
        width: 100,
        height: 100,
        maintainAspect: true,
        interpolation: im.Interpolation.average,
      );
      archive.add(ArchiveFile.bytes('$key/$i.png', im.encodePng(square)));
    }
    stdout.writeln('$key   ${scenes.length} locations');
  }
  file.writeAsBytesSync(ZipEncoder().encodeBytes(archive));
}
