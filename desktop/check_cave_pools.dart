import 'dart:io';

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/water_config.dart';
import 'package:iris_studio/water_map.dart';

import 'lib/engine.dart';
import 'lib/river_jobs.dart';

/// Use a high density of cave pools so a test that only preserves surface
/// features cannot pass without consulting the completed chunk records.
Future<void> main(List<String> args) async {
  final mixed = args.contains('--mixed');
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
      if (mixed)
        'fluids': [
          waterFluid('water', 'water'),
          waterFluid('lava', 'lava', 'crust'),
          waterFluid('crust', 'obsidian'),
        ],
      'underground': {
        'cavePools': {
          'enabled': true,
          'density': 4,
          if (mixed) ...{'deepFluid': 'lava', 'deepFluidMaxY': 40},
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
    final isolated = volume.caveFluids;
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
    final fluids = <String, int>{};
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        final old = before.at(x, z)?.path;
        final next = after.at(x, z)?.path;
        final i = z * 512 + x;
        final material = after.waterMaterials?[i];
        if (old == next) {
          if (before.waterMaterials?[i] != material) {
            throw StateError('Pool displaced $old material at $x, $z');
          }
          continue;
        }
        if (old != null || next != 'water/cave_pool') {
          throw StateError('Unexpected change at $x, $z from $old to $next');
        }
        for (int y = volume.floor + volume.height - 1; y >= volume.floor; y--) {
          final fluid = caves.block(x, z, y);
          if (fluid != 'water' && fluid != 'lava') continue;
          if (isolated.block(x, z, y) != fluid ||
              material != 'minecraft:$fluid' ||
              volume.block(x, z, y).split('[').first != material ||
              !after.describe(x, z).endsWith('· $fluid')) {
            throw StateError(
              'Pool $material disagrees with $fluid at $x $z Y $y',
            );
          }
          fluids.update(fluid, (n) => n + 1, ifAbsent: () => 1);
          submerged++;
          break;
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
      'Rivers added $pools cave pool columns, $submerged with matching fluids in both 3D views. $fluids',
    );
    if (pools == 0 || submerged != pools) {
      throw StateError('Cave pool mismatch');
    }
    if (showSurfaceMaterials(after, null) != mixed ||
        !fluids.containsKey('water') ||
        mixed != fluids.containsKey('lava')) {
      throw StateError('Unexpected pool colors or materials');
    }
    if (args.contains('--images')) {
      final atlas = await repositoryAtlas('..');
      final colors = waterMaterialImage(after, atlas);
      final image = im.decodePng(colors)!;
      for (int i = 0; i < 512 * 512; i++) {
        final x = i % 512, z = i ~/ 512;
        if (after.at(x, z)?.path != 'water/cave_pool') continue;
        final pixel = image.getPixel(x, z);
        final lava = after.waterMaterials![i] == 'minecraft:lava';
        if (lava ? pixel.r <= pixel.b : pixel.b <= pixel.r) {
          throw StateError('Unexpected pool color at $x $z');
        }
      }
      final prefix = '../build/pools-${mixed ? "mixed" : "water"}';
      final scene = RegionOrbit(isolated.renderer(atlas));
      await File('$prefix.zip').writeAsBytes(pack.zip());
      await File('$prefix-rivers.png').writeAsBytes(colors);
      await File('$prefix-caves.png').writeAsBytes(scene.render().png());
    }
    final highlighted = await rivers(pack, 1, highlight: 'water/cave_pool');
    for (int i = 0; i < 512 * 512; i++) {
      if (highlighted.waterMaterials?[i] != after.waterMaterials?[i]) {
        throw StateError('Highlight changed a pool material at $i');
      }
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
        final sourceIndex =
            (96 + (z * .625).floor()) * 512 + 96 + (x * .625).floor();
        if (zoomed.waterMaterials?[i] != after.waterMaterials?[sourceIndex]) {
          throw StateError('Zoom changed pool material at $x $z');
        }
        checked++;
      }
    }
    if (checked == 0) throw StateError('Missing zoomed pools');
    Future<WorldMap> biomes(bool water) => worker.map(
      pack,
      seed,
      MapRequest(
        'BIOME',
        x: 256,
        z: 256,
        size: 512,
        scale: 1,
        water: water,
        shading: false,
        borders: false,
      ),
    );
    final plain = await biomes(false), overlay = await biomes(true);
    final base = im.decodePng(plain.image)!,
        composite = im.decodePng(overlay.image)!;
    var marked = 0;
    for (final pixel in base) {
      final x = pixel.x, z = pixel.y;
      final feature = after.at(x, z);
      final actual = composite.getPixel(x, z);
      int blend(num original, int shift) => feature == null
          ? original.toInt()
          : (original * .28 + ((feature.color >> shift) & 255) * .72).round();
      if (plain.at(x, z)?.path != overlay.at(x, z)?.path ||
          actual.r != blend(pixel.r, 16) ||
          actual.g != blend(pixel.g, 8) ||
          actual.b != blend(pixel.b, 0)) {
        throw StateError(
          'Biome overlay mismatch at $x $z for ${feature?.path}',
        );
      }
      if (feature?.path == 'water/cave_pool') marked++;
    }
    if (marked != pools || !overlay.complete) {
      throw StateError('Incomplete biome overlay');
    }
    stdout.writeln(
      'Checked all biome pixels and labels, including $marked pools.',
    );
    if (args.contains('--images')) {
      await File('../build/pools-${mixed ? "mixed" : "water"}-biomes.png')
          .writeAsBytes(overlay.image);
    }
    final disabled = await rivers(
      pack.write(pack.dimension, {
        ...pack.read(pack.dimension),
        'hydrology': {'enabled': false},
      }),
      .625,
    );
    if (!disabled.complete ||
        disabled.shares.isNotEmpty ||
        disabled.waterMaterials != null) {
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
