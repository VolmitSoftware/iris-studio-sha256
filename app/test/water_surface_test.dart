import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

void main() {
  test('aquatic decorators preserve both halves, waterlogging and the top threshold', () {
    final pack = (Creation(Foundation.blank)
          ..name = 'Plants'
          ..key = 'plants')
        .build();
    List<String> place(
      String key,
      int room, [
      Map<String, dynamic> settings = const {},
    ]) {
      final plants = WaterPlants<String>(pack, [
        <String, dynamic>{
          'partOf': 'SEA_FLOOR',
          'chance': 1,
          'palette': [
            {'block': key},
          ],
          ...settings,
        },
      ], (id) => id);
      final cells = <String>[];
      final end = plants.place(
        'SEA_FLOOR',
        Random(1337),
        1,
        room + 1,
        (y, block) => cells.add(block),
      );
      expect(end, cells.length + 1);
      return cells;
    }

    expect(place('minecraft:tall_seagrass', 1), isEmpty);
    expect(place('minecraft:tall_seagrass', 2), [
      'minecraft:tall_seagrass[half=lower]',
      'minecraft:tall_seagrass[half=upper]',
    ]);
    expect(place('minecraft:sea_pickle[waterlogged=false]', 1), [
      'minecraft:sea_pickle[waterlogged=true]',
    ]);
    expect(
      place('minecraft:kelp_plant', 3, {
        'stackMin': 5,
        'stackMax': 5,
        'topThreshold': .5,
        'topPalette': [
          {'block': 'minecraft:kelp'},
        ],
      }),
      ['minecraft:kelp_plant', 'minecraft:kelp', 'minecraft:kelp'],
    );
    expect(isWaterSource('minecraft:water[level=8]'), isFalse);
    expect(isWaterSource('minecraft:water[level=0]'), isTrue);
  });

  test('pond sections and the full map region retain submerged stacks, open water, lilies and reeds', () async {
    final base =
        (Creation(Foundation.blank)
              ..name = 'Ponds'
              ..key = 'ponds'
              ..low = 15
              ..high = 42)
            .build();
    final plants = [
      {...waterPlants['Kelp']!, 'chance': 1, 'stackMin': 2, 'stackMax': 2},
      {...waterPlants['Lily pads']!, 'chance': 1},
      {...waterPlants['Reeds']!, 'chance': 1},
    ];
    final hydro = <String, dynamic>{
      'enabled': true,
      'ponds': {
        'seeded': {
          'density': 12,
          'depth': [7, 7],
        },
        'decorators': [waterPlants['Seagrass']],
      },
    };
    final policy = <String, dynamic>{'streams': 'BLOCK', 'decorators': plants};
    final pack = base.write(base.dimension, {
      ...base.read(base.dimension),
      'hydrology': hydro,
      'hydrologyPolicy': policy,
    });
    final section = waterSection(pack, hydro, policy, {}, 1337, pond: true);
    final column = {
      for (final v in section.voxels)
        if (v.x == 0 && v.z == 0) v.y: v.block,
    };
    expect(column[-6], 'minecraft:kelp_plant');
    expect(column[-5], 'minecraft:kelp[age=25]');
    expect(column[0], 'minecraft:water');
    expect(column[1], 'minecraft:lily_pad');
    expect(section.materials.keys, contains('minecraft:sugar_cane'));
    final map = sketch(
      pack,
      const MapRequest('RIVER', x: 256, z: 256, size: 512, scale: 1),
      1337,
    );
    final volume = await estimateRegion((
      pack: pack,
      seed: 1337,
      x: 0,
      z: 0,
    ), () => true);
    expect(volume.palette, isNot(contains('minecraft:seagrass')));
    int wet = 0, stacks = 0, reeds = 0;
    final levels = Int32List(512 * 512);
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        int y = 120;
        String at(int y) => volume.block(x, z, y);
        while (y > volume.floor && at(y) == 'minecraft:air') {
          y--;
        }
        if (map.at(x, z) == null) {
          if (at(y) == 'minecraft:sugar_cane') reeds++;
          if (at(y) == 'minecraft:lily_pad') {
            fail('Lily on dry ground at $x,$z');
          }
          continue;
        }
        wet++;
        if (at(y) != 'minecraft:lily_pad' || at(y - 1) != 'minecraft:water') {
          fail('Missing surface water at $x,$z');
        }
        final i = z * 512 + x;
        if (x > 0 && levels[i - 1] != 0 && levels[i - 1] != y ||
            z > 0 && levels[i - 512] != 0 && levels[i - 512] != y) {
          fail('Tilted basin at $x,$z');
        }
        levels[i] = y;
        while (at(--y) == 'minecraft:water') {}
        if (at(y) == 'minecraft:kelp[age=25]' &&
            at(y - 1) == 'minecraft:kelp_plant') {
          stacks++;
        }
      }
    }
    expect(wet, greaterThan(0));
    expect(stacks, greaterThan(0));
    expect(reeds, greaterThan(0));
  });
}
