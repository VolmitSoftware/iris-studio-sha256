import 'package:image/image.dart' as im;
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water_config.dart';
import 'package:test/test.dart';

void main() {
  final source =
      (Creation(Foundation.blank)
            ..key = 'caves'
            ..name = 'Pools'
            ..caves = true
            ..rivers = true)
          .build();
  final deep = <String, dynamic>{
    'enabled': true,
    'density': 4,
    'freeboard': [0, 0],
    'fluid': 'water',
    'deepFluid': 'lava',
    'deepFluidMaxY': -20,
  };
  final hydro = <String, dynamic>{
    'enabled': true,
    'density': 1,
    'fluids': [
      waterFluid('water', 'water'),
      waterFluid('lava', 'lava', 'crust'),
      waterFluid('crust', 'obsidian'),
    ],
    'underground': {'cavePools': deep},
  };
  final dim = {...source.read(source.dimension), 'hydrology': hydro};
  final pack = source.write(source.dimension, dim);

  test('disabled mantle hydrology leaves enclosed floors dry', () {
    const site = 128 * 64 + 64;
    for (final config in [
      {...dim, 'useMantle': false},
      {
        ...dim,
        'disabledComponents': ['RIVER_HYDROLOGY'],
      },
    ]) {
      final gaps = <int, List<CaveRun>>{
        site: [(43, 58, 0)],
      };
      expect(
        fillCavePools(
          gaps,
          pack,
          config,
          -64,
          1337,
          (_) => fail('registered a disabled fluid'),
          (_) => null,
        ),
        isEmpty,
      );
      expect(gaps[site], [(43, 58, 0)]);
    }
  });

  test(
    'zoomed-out pools retain individual lava hazards and biome identity',
    () async {
      const size = 32;
      final pools = CaveWater(-512, 0);
      for (int z = 0; z < 64; z += 2) {
        for (int x = 0; x < 64; x += 2) {
          pools.columns[(z + 1) * 512 + x + 1] = 'minecraft:lava';
          pools.columns[(z + 1) * 512 + x] = 'minecraft:water';
        }
      }
      expect(
        pools.overview(-512, 0, 4, 16).values,
        everyElement('minecraft:lava'),
      );
      expect(pools.overview(0, 0, 4, 16), isEmpty);
      expect(
        pools.overview(-514, -2, 4, 2).keys,
        unorderedEquals([5, 6, 7, 9, 10, 11, 13, 14, 15]),
      );
      Future<WorldMap> render(
        String layer, {
        bool water = true,
        String display = 'PICKS',
        bool history = true,
      }) => estimateTerrainMap(
        pack,
        1337,
        MapRequest(
          layer,
          x: -480,
          z: 32,
          size: size,
          scale: 2,
          water: water,
          borders: false,
          shading: false,
          display: display,
        ),
        () => true,
        pools: history ? pools : null,
      );
      final river = await render('RIVER');
      final biome = await render('BIOME');
      final plain = await render('BIOME', water: false);
      final base = await render('BIOME', history: false);
      final noise = await render('BIOME', display: 'NOISE');
      expect(noise.image, plain.image);
      expect(biome.waterMaterials, isNull);
      final image = im.decodePng(biome.image)!;
      final dry = im.decodePng(plain.image)!;
      final surface = im.decodePng(base.image)!;
      int count = 0;
      for (final pixel in image) {
        final x = pixel.x, z = pixel.y;
        expect(biome.at(x, z)?.path, plain.at(x, z)?.path);
        if (river.at(x, z)?.path != 'water/cave_pool') {
          expect(pixel.toList(), surface.getPixel(x, z).toList());
          continue;
        }
        count++;
        expect(river.waterMaterials?[z * size + x], 'minecraft:lava');
        final old = dry.getPixel(x, z);
        expect(pixel.r, (old.r * .28 + 102 * .72).round());
        expect(pixel.g, (old.g * .28 + 86 * .72).round());
        expect(pixel.b, (old.b * .28 + 196 * .72).round());
      }
      expect(count, greaterThan(0));
    },
  );

  test(
    'a deep pool stops at its cutoff, spills stay dry and local policy wins',
    () {
      const site = 128 * 64 + 64;
      final gaps = <int, List<CaveRun>>{
        site: [(43, 58, 0)],
        site + 1: [(44, 60, 0)],
        site + 2: [(45, 60, 0)],
        site + 3: [(42, 60, 0)],
        site - 10: [(43, 58, 0)],
        127: [(43, 58, 0)],
      };
      final pools = fillCavePools(
        gaps,
        pack,
        dim,
        -64,
        1337,
        (block) => block == 'minecraft:lava' ? 2 : 1,
        (i) => i == site - 10 ? 'water' : null,
      );
      expect(pools[site], (43, 45, 2));
      expect(pools[site + 1], (44, 45, 2));
      expect(gaps[site], [(43, 45, 2), (45, 58, 0)]);
      expect(pools[site - 10], (43, 47, 1));
      expect(pools[127], isNull);
      expect(pools[site + 2], isNull);
    },
  );

  test(
    'the western offline region returns actual enclosed pool blocks to Rivers',
    () async {
      CaveWater? recorded;
      final volume = await estimateRegion(
        (pack: pack, seed: 1337, x: -32, z: 0),
        () => true,
        onPools: (data) => recorded = data,
      );
      final pools = recorded!;
      const r = MapRequest(
        'RIVER',
        x: -256,
        z: 256,
        scale: 1,
        size: 512,
        shading: false,
      );
      final before = await estimateTerrainMap(pack, 1337, r, () => true);
      final after = await estimateTerrainMap(
        pack,
        1337,
        r,
        () => true,
        pools: pools,
      );
      final found = <String>{};
      for (final entry in pools.columns.entries) {
        final i = entry.key, x = i % 512, z = i ~/ 512;
        if (before.at(x, z) != null) {
          expect(after.at(x, z)?.path, before.at(x, z)?.path);
          expect(after.waterMaterials?[i], before.waterMaterials?[i]);
          continue;
        }
        expect(after.at(x, z)?.path, 'water/cave_pool');
        expect(after.waterMaterials?[i], entry.value);
        expect(pools.at(x - 512, z), entry.value);
        expect(pools.at(x, z), isNull);
        final name = entry.value.split(':').last;
        expect(
          Iterable.generate(
            volume.height,
            (j) => volume.caveFluids.block(x, z, j + volume.floor),
          ),
          contains(name),
        );
        found.add(name);
      }
      expect(found, isNotEmpty);
      final dry = pack.write(pack.dimension, {
        ...dim,
        'hydrology': {
          ...hydro,
          'underground': {
            'cavePools': {'enabled': false},
          },
        },
      });
      await estimateRegion(
        (pack: dry, seed: 1337, x: -32, z: 0),
        () => true,
        onPools: (_) => fail('disabled cave pools'),
      );
    },
  );
}
