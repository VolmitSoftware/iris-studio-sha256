import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

Atlas fixture() {
  final png = im.Image(width: 16, height: 16, numChannels: 4);
  im.fill(png, color: im.ColorRgba8(220, 10, 20, 255));
  const sizes = {
    'stone': ([8, 4, 4], [24, 12, 12]),
    'dirt': ([4, -8, 4], [12, 8, 12]),
  };
  return Atlas(
    File('lib/assets/shapes.zip').readAsBytesSync(),
    {'assets/minecraft/textures/block/stone.png': im.encodePng(png)},
    sourceLabel: 'fixture',
    modelFiles: {
      for (final name in sizes.keys)
        'assets/minecraft/blockstates/$name.json': jsonEncode({
          'variants': {
            '': {'model': 'block/$name'},
          },
        }),
      for (final entry in sizes.entries)
        'assets/minecraft/models/block/${entry.key}.json': jsonEncode({
          'elements': [
            {
              'from': entry.value.$1,
              'to': entry.value.$2,
              'faces': {
                for (final side in [
                  'north',
                  'east',
                  'south',
                  'west',
                  'up',
                  'down',
                ])
                  side: {
                    'texture': 'block/stone',
                    'uv': [0, 0, 16, 16],
                  },
              },
            },
          ],
        }),
    },
  );
}

Future<void> main() async {
  final atlas = fixture();
  RegionOrbit scene(Model model) =>
      RegionOrbit(RegionVolume.model(model).renderer(atlas))
        ..yaw = 0
        ..pitch = 0;

  test('a raised rail reaches above its cell at the high end', () async {
    final client = await repositoryAtlas('..');
    const block = 'rail[shape=ascending_north]';
    final model = Model()..voxels.add((x: 0, y: 0, z: 0, block: block));
    final rail = client.shape('rail', {'shape': 'ascending_north'})!;
    expect(rail.overhang!.y1, closeTo(1 + 1 / 16, 1e-6));
    final camera = RegionOrbit(RegionVolume.model(model).renderer(client))
      ..yaw = 0
      ..pitch = 0;
    final image = camera.render();
    final unit = 624 / math.sqrt2;
    final row = (320 - unit * (.5 + .03)).floor();
    final col = image.rgba.indexWhere((v) => v != 0, row * 640) - row * 640;
    expect(col, inInclusiveRange(0, 639));
    camera.grab(col + .5, row + .5, 1);
    final point = camera.anchor!;
    expect(point.y, greaterThan(1));
    expect(point.y + point.z, closeTo(1 + 1 / 16, 1e-6));
  });

  test('natural edges extend, without projecting water outside the owner', () {
    RegionOrbit single(String block) =>
        scene(Model()..voxels.add((x: 0, y: 0, z: 0, block: block)));
    final camera = single('stone');
    final frame = camera.render();
    final wet = single('stone[waterlogged=true]').render();
    const index = 320 * 640 + 485;
    expect(frame.rgba[index], isNot(0));
    expect(wet.rgba[index], frame.rgba[index]);
    expect(wet.rgba[240 * 640 + 485], 0);
    camera.grab(485, 320, 1);
    expect(camera.anchor!.x, closeTo(1.25, .01));
    expect(camera.anchor!.z, .75);
    expect(single('dirt').render().rgba[485 * 640 + 320], isNot(0));
  });

  test(
    'orbit, Walk and highlight agree on a neighboring face and its occlusion',
    () {
      RegionOrbit make(String neighbor) => scene(
        Model()
          ..voxels.addAll([
            (x: 0, y: 0, z: 0, block: 'air'),
            for (int y = 1; y <= 3; y++) (x: 0, y: y, z: 0, block: 'stone'),
            (x: 1, y: 2, z: 0, block: neighbor),
            (x: 3, y: 0, z: 3, block: 'air'),
          ]),
      );
      int walk(RegionOrbit camera) =>
          (RegionWalk(camera)
                ..x = 1.25
                ..y = 1
                ..z = 3.5
                ..yaw = 0
                ..pitch = 0)
              .render(1, 1)
              .rgba
              .first;
      final camera = make('air');
      expect(camera.area.block(1, 0, 2), 'air');
      final frame = camera.render();
      final unit = 624 / (4 * math.sqrt2);
      final u = 320 - unit * .75, v = 320 - unit * .5;
      final index = v.floor() * 640 + u.floor();
      for (int y = 1; y <= 3; y++) {
        expect(
          frame.rgba[(320 - (y - 1.5) * unit).floor() * 640 + u.floor()],
          isNot(0),
        );
      }
      camera.grab(u, v, 1);
      expect(camera.anchor!.z, .75);
      final visible = walk(camera);
      final blocked = make('gold_block')..grab(u, v, 1);
      expect(blocked.anchor!.z, 1);
      expect(walk(blocked), isNot(visible));
      blocked
        ..highlight = 'stone'
        ..anchor = null
        ..grab(u, v, 1);
      expect(blocked.anchor!.z, .75);
      expect(blocked.render().rgba[index], frame.rgba[index]);
      for (final range in [(0, 0), (1, 3)]) {
        camera
          ..anchor = null
          ..bounds = camera.area.limits.withRange('X', range)
          ..grab(u, v, 1);
        expect(camera.anchor, isNull);
        expect(camera.render().rgba[index], 0);
        expect(walk(camera), isNot(visible));
      }
    },
  );

  test(
    'regional crop can cut through a hanging element or remove its owner',
    () async {
      final region = await RegionVolume.estimate(
        -32,
        0,
        -64,
        64,
        ['air', 'dirt'],
        (x, z, emit) {
          emit(0, 0);
          if (x == 256 && z == 256) {
            emit(32, 1);
            emit(33, 0);
          }
        },
        () => true,
      );
      final camera = RegionOrbit(region.renderer(atlas))
        ..yaw = 0
        ..pitch = 0;
      final focus = (x: (-257, -256), y: (-33, -32), z: (255, 256));
      camera
        ..pivot = focus
        ..bounds = focus;
      final unit = math.min(
        (camera.width - 16) / (2 * math.sqrt2),
        (camera.height - 12) / 2,
      );
      final u = camera.width / 2 + unit * .5,
          v = camera.height / 2 + unit * .25;
      camera.grab(u, v, 1);
      expect(camera.anchor!.y, closeTo(31.75, 1e-6));
      expect(camera.anchor!.z, closeTo(256.75, 1e-6));
      for (final y in [-33, -32]) {
        camera
          ..anchor = null
          ..bounds = focus.withRange('Y', (y, y))
          ..grab(u, v, 1);
        expect(camera.anchor, isNull);
      }
    },
  );
}
