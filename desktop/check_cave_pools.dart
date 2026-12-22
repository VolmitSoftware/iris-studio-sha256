import 'dart:io';

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';

import 'lib/engine.dart';
import 'lib/river_jobs.dart';

/// Use a high density of cave pools so a test that only preserves surface
/// features cannot pass without consulting the completed chunk records.
Future<void> main() async {
  final source =
      (Creation(Foundation.blank)
            ..key = 'pools'
            ..name = 'Cave pools'
            ..caveTemplate = 'Winding passages'
            ..caves = true)
          .build();
  final pack = source.write(source.dimension, {
    ...source.read(source.dimension),
    'hydrology': {
      'enabled': true,
      'density': 1,
      'climate': {'enabled': false},
      'underground': {
        'cavePools': {
          'enabled': true,
          'density': 4,
          'minArea': 1,
          'freeboard': [0, 0],
          'streamChance': 0,
        },
      },
    },
  });
  final parent = Engine(File('../build/engine-path').readAsStringSync().trim());
  final worker = GeographyWorker(parent);
  const seed = 1337;
  Future<WorldMap> rivers(Pack revision, double scale, {String? highlight}) {
    final request = MapRequest(
      'RIVER',
      x: 256,
      z: 256,
      size: 512,
      scale: scale,
      shading: false,
      borders: false,
      highlight: highlight,
    );
    return followWater(
      sample: () => worker.map(revision, seed, request),
      active: () => true,
      progressive: true,
      partial: (_) {},
    );
  }

  try {
    final before = await rivers(pack, 1);
    stdout.writeln(
      'Surface plan complete. ${before.shares.map((s) => (s.subject.name, s.fraction))}',
    );
    final stream = RegionStream(0, 0);
    late RegionVolume volume;
    for (int i = 0; i < 16; i++) {
      final data = await worker.liveRegion(
        pack,
        seed,
        i ~/ 4 * 8,
        i % 4 * 8,
        (text, [value]) {},
        chunks: 8,
      );
      volume = stream.append(RegionVolume.read(data));
    }
    final caves = volume.cavities;
    final after = await rivers(pack, 1);
    if (!after.request.matches(before.request) ||
        !after.complete ||
        !before.complete ||
        !after.exact ||
        volume.width != 512) {
      throw StateError('Expected complete one-block maps and an Iris region');
    }
    final pixels = im.decodePng(after.image)!;
    int pools = 0, submerged = 0;
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        final old = before.at(x, z)?.path;
        final next = after.at(x, z)?.path;
        if (old == next) continue;
        if (old != null || next != 'water/cave_pool') {
          throw StateError('Unexpected change at $x, $z from $old to $next');
        }
        for (int y = volume.floor; y < volume.floor + volume.height; y++) {
          if (caves.block(x, z, y) == 'water' &&
              volume.block(x, z, y).split('[').first.endsWith('water')) {
            submerged++;
            break;
          }
        }
        pools++;
        final pixel = pixels.getPixel(x, z);
        final rgb =
            pixel.r.toInt() << 16 | pixel.g.toInt() << 8 | pixel.b.toInt();
        if (rgb != after.at(x, z)!.color) {
          throw StateError('Unpainted pool at $x $z');
        }
      }
    }
    stdout.writeln(
      'Rivers added $pools cave pool columns, $submerged with enclosed water in both 3D views.',
    );
    if (pools == 0 || submerged != pools) {
      throw StateError('Cave pool mismatch');
    }
    final zoomed = await rivers(pack, .625, highlight: 'water/cave_pool');
    var checked = 0;
    for (int i = 0; i < 512 * 512; i++) {
      final x = i % 512, z = i ~/ 512;
      final label = zoomed.at(x, z)?.path;
      final original = after
          .at(96 + (x * .625).floor(), 96 + (z * .625).floor())
          ?.path;
      if (label == 'water/cave_pool' || original == 'water/cave_pool') {
        if (label != original) throw StateError('Pool moved on zoom at $x $z');
        checked++;
      }
    }
    if (checked == 0) throw StateError('Missing zoomed pools');
    final disabled = await rivers(
      pack.write(pack.dimension, {
        ...pack.read(pack.dimension),
        'hydrology': {'enabled': false},
      }),
      .625,
    );
    if (!disabled.complete || disabled.shares.isNotEmpty) {
      throw StateError('Stale pool overlay');
    }
    stdout.writeln(
      'Matched $checked zoomed pool samples and cleared the plan on disable.',
    );
  } finally {
    worker.cancel();
    await parent.close();
  }
}
