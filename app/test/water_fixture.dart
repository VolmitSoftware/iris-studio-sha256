import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/region.dart';

Creation waterDraft() => Creation(Foundation.blank)
  ..key = 'inland'
  ..name = 'Inland trial'
  ..low = 16
  ..high = 65
  ..landShare = 1
  ..rivers = true
  ..waterDensity = 1
  ..climateZones = false;

const plains = 'biomes/starter.json';

Pack mixedWaterPack({bool vegetation = false}) {
  final draft = waterDraft()
    ..scale = .35
    ..regions.add('west')
    ..biomes['basalt'] = Foundation.volcanic
    ..assignments['starter'] = {'starter'}
    ..assignments['west'] = {'basalt'}
    ..channelFluid = 'lava'
    ..pondFluid = 'lava';
  final original = draft.build();
  final plants = [
    {...waterPlants['Kelp']!, 'chance': 1, 'stackMin': 2, 'stackMax': 2},
    {...waterPlants['Lily pads']!, 'chance': 1},
  ];
  return original
      .write(plains, {
        ...original.read(plains),
        'hydrologyPolicy': {'fluid': 'water'},
      })
      .write(original.dimension, {
        ...original.read(original.dimension),
        'decorate': vegetation,
        if (vegetation) 'hydrologyPolicy': {'decorators': plants},
      });
}

({int kelp, int lilies}) checkWaterPlants(
  RegionVolume volume,
  WorldMap rivers,
) {
  int lilies = 0, kelp = 0;
  for (int i = 0; i < 512 * 512; i++) {
    final x = i % 512, z = i ~/ 512;
    if (rivers.at(x, z) == null) continue;
    String at(int y) => volume.block(x, z, y).split('[').first.split(':').last;
    final fluid = rivers.waterMaterials?[i];
    int y = volume.floor + volume.height - 1;
    while (y > volume.floor && at(y).endsWith('air')) {
      y--;
    }
    if (at(y) == 'lily_pad') {
      if (fluid != 'minecraft:water' ||
          at(y - 1) != 'water' ||
          volume.block(x, z, y - 1).contains('level=8')) {
        throw StateError('Lily without still water at $x $z Y $y ($fluid)');
      }
      lilies++;
      y--;
    }
    while (y > volume.floor &&
        const {'water', 'obsidian', 'lava'}.contains(at(y))) {
      y--;
    }
    if (at(y) == 'kelp_plant') {
      throw StateError('Missing kelp tip at $x $z Y $y');
    }
    if (at(y) != 'kelp') continue;
    if (at(y + 1) != 'water') throw StateError('Exposed kelp at $x $z Y $y');
    kelp++;
  }
  if (kelp == 0 || lilies == 0) {
    throw StateError(
      'Expected both aquatic layers, saw $kelp kelp and $lilies lilies',
    );
  }
  return (kelp: kelp, lilies: lilies);
}
