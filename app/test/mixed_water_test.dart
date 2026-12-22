import 'dart:io';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:test/test.dart';

import 'water_fixture.dart';

void main() {
  test(
    'underwater and floating decorators stay in the water of a mixed region',
    () async {
      final pack = Pack.unzip(mixedWaterPack(vegetation: true).zip());
      final noise = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
      final rivers = await estimateTerrainMap(
        pack,
        1337,
        const MapRequest('RIVER', x: -256, z: 256, size: 512, scale: 1),
        () => true,
        noise: noise,
      );
      final volume = await estimateRegion(
        (pack: pack, seed: 1337, x: -32, z: 0),
        () => true,
        noise: noise,
      );
      checkWaterPlants(volume, rivers);
    },
  );

  test(
    'a biome fluid override survives export and matches the western 3D region',
    () async {
      final pack = Pack.unzip(mixedWaterPack().zip());
      final noise = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
      Future<WorldMap> frame(String layer) => estimateTerrainMap(
        pack,
        1337,
        MapRequest(layer, x: -256, z: 256, size: 512, scale: 1),
        () => true,
        noise: noise,
      );
      final rivers = await frame('RIVER');
      final biomes = await frame('BIOME');
      final heights = (await frame('HEIGHT')).heights!;
      final volume = await estimateRegion(
        (pack: pack, seed: 1337, x: -32, z: 0),
        () => true,
        noise: noise,
      );
      final counts = <String, int>{};
      int underCrust = 0;
      for (int i = 0; i < heights.length; i++) {
        final x = i % 512, z = i ~/ 512;
        var y = heights[i] + 1;
        final base = volume.block(x, z, y);
        final profile = rivers.waterMaterials![i];
        if (rivers.at(x, z) == null) {
          if (profile != null || base != 'minecraft:air') {
            fail('Unexpected $base at ${x - 512}, $z Y $y');
          }
          continue;
        }
        final biome = biomes.at(x, z)!.path;
        if (biome == plains
            ? base != 'minecraft:water'
            : base != 'minecraft:lava' && base != 'minecraft:obsidian') {
          fail('Unexpected $base for $biome at ${x - 512}, $z Y $y');
        }
        while (y + 1 < volume.floor + volume.height &&
            volume.block(x, z, y + 1) != 'minecraft:air') {
          y++;
        }
        final top = volume.block(x, z, y).split('[').first;
        if (top != profile) {
          fail('Rivers shows $profile over $top at ${x - 512}, $z Y $y');
        }
        if (base == 'minecraft:water' && top == 'minecraft:obsidian') {
          underCrust++;
        }
        counts.update(top, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(
        counts.keys,
        unorderedEquals([
          'minecraft:water',
          'minecraft:lava',
          'minecraft:obsidian',
        ]),
      );
      expect(underCrust, greaterThan(0));
      expect(rivers.visible.materials, counts);
    },
  );
}
