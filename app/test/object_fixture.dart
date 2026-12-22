import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_placement.dart';
import 'package:iris_studio/pack.dart';

const biome = 'biomes/starter.json', region = 'regions/starter.json';
final model = encodeFixedObject(1, 1, 1, [
  (
    x: 0,
    y: 0,
    z: 0,
    block: 'minecraft:oak_stairs[facing=east,waterlogged=false]',
  ),
]);
Pack create({int elevation = 96, bool caves = false}) =>
    (Creation(Foundation.blank)
          ..key = 'trial'
          ..name = 'Trial'
          ..low = elevation
          ..high = elevation
          ..caves = caves
          ..flowers = true)
        .build()
        .write('objects/test.iob', model);
ObjectPlacement rule(
  Pack pack, {
  String owner = region,
  String key = 'test',
  double chance = 1,
  int density = 1,
  int shift = 2,
  int separation = 0,
  String mode = 'CENTER_HEIGHT',
  bool underwater = false,
  bool afloat = false,
}) => ObjectPlacement(
  pack,
  owner,
  key,
  chance: chance,
  density: density,
  mode: mode,
  shift: shift,
  separation: separation,
  underwater: underwater,
  onwater: afloat,
);
