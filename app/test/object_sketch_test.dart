import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/water_config.dart';
import 'package:test/test.dart';

import 'object_fixture.dart';

void main() {
  Future<RegionVolume> render(Pack pack) =>
      estimateRegion((pack: pack, seed: 1337, x: -32, z: 0), () => true);
  Future<RegionDifference> diff(RegionVolume a, RegionVolume b) async =>
      (await RegionDifference.compare(a, b, () => true))!;
  test('sampling dense placements keeps the exported density intact', () async {
    const density = 1000000;
    final edit = rule(create(), density: density);
    int reports = 0;
    final area = await estimateRegion(
      (pack: edit.preview, seed: 1337, x: -32, z: 0),
      () => true,
      onSampled: () => reports++,
    );
    expect(reports, 1);
    expect(area.palette.any((id) => id.contains('oak_stairs')), isTrue);
    expect(edit.draft.read(region)['objects'].single['density'], density);
  });

  test(
    'waterlogging follows the channel profile independently of the ocean',
    () async {
      for (final liquid in ['water', 'lava']) {
        final base = create();
        final pack = base.write(base.dimension, {
          ...base.read(base.dimension),
          'fluidPalette': waterFluid(
            'ocean',
            liquid == 'water' ? 'lava' : 'water',
          )['palette'],
          'hydrologyPolicy': {'ponds': 'BLOCK', 'fluid': 'channel'},
          'hydrology': {
            'enabled': true,
            'fluids': [waterFluid('channel', liquid)],
            'tiers': [
              {
                'name': 'major',
                'minCatchment': 0,
                'halfWidth': [16, 16],
                'depthRatio': .7,
              },
            ],
          },
        });
        final a = await render(terrainSource(pack, region));
        final b = await render(
          rule(pack, underwater: true, density: 3).preview,
        );
        final delta = await diff(a, b);
        expect(delta.columns, greaterThan(10));
        final point = delta.nearest!;
        expect(a.block(point.x + 512, point.z, point.y), 'minecraft:$liquid');
        expect(
          b.block(point.x + 512, point.z, point.y),
          'minecraft:oak_stairs[facing=east,waterlogged=${liquid == "water"}]',
        );
      }
    },
  );
  test('region anchors preserve unrelated terrain, random ground cover and signed coordinates', () async {
    final pack = create();
    final a = await render(terrainSource(pack, region));
    final b = await render(rule(pack).preview);
    final changes = await diff(a, b);
    expect(changes.blocks, 1024);
    expect(changes.columns, 1024);
    final p = changes.nearest!;
    expect(p.x, isNegative);
    expect(p.y, 161);
    expect(b.block(p.x + 512, p.z, p.y), contains('oak_stairs'));
    expect(
      (await diff(a, await render(rule(pack, chance: 0).preview))).blocks,
      0,
    );
    expect(
      (await diff(a, await render(rule(pack, separation: 48).preview))).columns,
      inInclusiveRange(1, 200),
    );
    expect(
      (await diff(a, await render(rule(pack, density: 2).preview))).columns,
      greaterThan(1900),
    );
    expect(await RegionDifference.compare(a, b, () => false), isNull);
  });

  test('submerged stairs retain state and water above, onwater uses the fluid level', () async {
    final pack = create(elevation: -12);
    final a = await render(pack);
    final b = await render(rule(pack, owner: biome, underwater: true).preview);
    final changes = await diff(a, b);
    expect(changes.blocks, 1024);
    final p = changes.nearest!;
    expect(p.y, 53);
    expect(
      b.block(p.x + 512, p.z, p.y),
      'minecraft:oak_stairs[facing=east,waterlogged=true]',
    );
    expect(b.block(p.x + 512, p.z, p.y - 1), contains('water'));
    expect(b.block(p.x + 512, p.z, p.y + 1), contains('water'));
    expect((await diff(a, await render(rule(pack).preview))).blocks, 0);
    final floating = await render(rule(pack, afloat: true, shift: 1).preview);
    expect((await diff(a, floating)).nearest!.y, 64);
    final hot = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'fluidPalette': {
        'palette': [
          {'block': 'minecraft:lava'},
        ],
      },
    });
    final submerged = await render(
      rule(hot, owner: biome, underwater: true).preview,
    );
    expect(submerged.block(p.x + 512, p.z, p.y + 1), 'minecraft:lava');
    expect(
      submerged.block(p.x + 512, p.z, p.y),
      'minecraft:oak_stairs[facing=east,waterlogged=false]',
    );
  });

  test(
    'a specific recipe variant changes the terrain and matches repeat renders',
    () async {
      final pack = create().write(
        'procedural/tree.json',
        recipeTemplate('Branching oak'),
      );
      final first = rule(
        pack,
        owner: biome,
        key: 'procedural/tree#0',
        separation: 60,
      ).preview;
      final second = rule(
        pack,
        owner: biome,
        key: 'procedural/tree#2',
        separation: 60,
      ).preview;
      final b = await render(second);
      expect((await diff(await render(first), b)).blocks, isPositive);
      expect((await diff(await render(second), b)).blocks, 0);
      expect(b.palette.any((s) => s.contains('oak_leaves')), isTrue);
    },
  );

  test(
    'ceiling placements use a real opening and do not affect the surface',
    () async {
      final pack = create(caves: true);
      final a = await render(pack),
          b = await render(rule(pack, mode: 'CEILING_HANG', shift: 0).preview);
      final changes = await diff(a, b);
      expect(changes.blocks, isPositive);
      final p = changes.nearest!;
      expect(p.y, lessThan(159));
      expect(a.block(p.x + 512, p.z, p.y), contains('air'));
      expect(a.block(p.x + 512, p.z, p.y + 1), isNot(contains('air')));
    },
  );
}
