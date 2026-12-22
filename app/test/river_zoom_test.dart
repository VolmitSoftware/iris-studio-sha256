import 'dart:io';

import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:test/test.dart';

import 'water_fixture.dart';

void main() {
  test(
    'zoom and pan keep river features, fluids and beds on their MCA blocks',
    () async {
      final pack = mixedWaterPack();
      final noise = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
      Future<WorldMap> map(
        String layer,
        int x,
        int z,
        double scale, {
        CaveWater? pools,
        int seed = 1337,
      }) => estimateTerrainMap(
        pack,
        seed,
        MapRequest(layer, x: x, z: z, scale: scale, size: 512),
        () => true,
        noise: noise,
        pools: pools,
      );
      final west = await map('RIVER', -256, 256, 1);
      final westBed = await map('HEIGHT', -256, 256, 1);
      final westBiomes = await map('BIOME', -256, 256, 1);
      final east = await map('RIVER', 256, 256, 1);
      final eastBed = await map('HEIGHT', 256, 256, 1);
      final eastBiomes = await map('BIOME', 256, 256, 1);
      for (final (cx, cz, scale) in [
        (-244, 250, .25),
        (-17, 205, .715),
        (-16, 256, 1.0),
      ]) {
        final rivers = await map('RIVER', cx, cz, scale);
        final terrain = await map('HEIGHT', cx, cz, scale);
        final biomes = await map('BIOME', cx, cz, scale);
        int wet = 0;
        for (int i = 0; i < 512 * 512; i++) {
          final x = (cx + (i % 512 - 256) * scale).floor();
          final z = (cz + (i ~/ 512 - 256) * scale).floor();
          final j = z * 512 + x % 512;
          final source = x < 0 ? west : east;
          final bed = x < 0 ? westBed : eastBed;
          final land = x < 0 ? westBiomes : eastBiomes;
          if (rivers.labels.getInt16(i * 2) != source.labels.getInt16(j * 2) ||
              rivers.waterMaterials?[i] != source.waterMaterials?[j] ||
              terrain.heights![i] != bed.heights![j] ||
              biomes.labels.getInt16(i * 2) != land.labels.getInt16(j * 2)) {
            fail('Inconsistent sample at $x,$z on zoom $scale');
          }
          if (rivers.waterMaterials?[i] != null) wet++;
        }
        expect(wet, greaterThan(0));
      }
      final pools = CaveWater(-512, 0);
      final dry = Iterable.generate(512 * 512)
          .firstWhere((i) => west.labels.getInt16(i * 2) < 0);
      pools.columns[dry] = 'minecraft:lava';
      final withPool = await map('RIVER', -256, 256, 1, pools: pools);
      expect(withPool.waterMaterials![dry], 'minecraft:lava');
      final reset = await map('RIVER', -256, 256, 1);
      expect(reset.waterMaterials?[dry], isNull);
      expect(west.waterMaterials?[dry], isNull);
      expect(reset.image, west.image);
      expect(
        (await map('RIVER', -256, 256, 1, seed: 234)).image,
        isNot(equals(west.image)),
      );
    },
  );
}
