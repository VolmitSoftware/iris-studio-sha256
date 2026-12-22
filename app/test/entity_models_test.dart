import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/entity_textures.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

void main() {
  final shapes = File('lib/assets/shapes.zip').readAsBytesSync();
  Uint8List sheet(int w, int h) {
    final image = im.Image(width: w, height: h, numChannels: 4);
    im.fill(image, color: im.ColorRgba8(240, 240, 240, 255));
    return im.encodePng(image);
  }

  final full = sheet(64, 64), half = sheet(64, 32);
  final atlas = Atlas(
    shapes,
    Atlas.blockImages({
      for (final path in entityFiles)
        path: wideEntityFiles.contains(path) ? half : full,
    }),
    sourceLabel: 'fixture',
  );

  test(
    'only known entity textures at the expected aspect ratio are accepted',
    () {
      const chest = '${entityPrefix}chest/normal.png';
      const skeleton = '${entityPrefix}skeleton/skeleton.png';
      expect(
        Atlas.blockImages({
          chest: full,
          skeleton: half,
          '${entityPrefix}chest/../chest/normal.png': full,
          '${entityPrefix}player/wide/other.png': full,
          '${entityPrefix}creeper/creeper.png': full,
          '${entityPrefix}shulker/shulker.png': half,
        }).keys,
        unorderedEquals([chest, skeleton]),
      );
      final fallback = Atlas(shapes, {skeleton: half}, sourceLabel: 'partial');
      expect(fallback.shape('chest', {})?.hasPlanes, isNot(true));
    },
  );

  test(
    'a waterlogged chest has a solid inset front and a flush rotating latch',
    () {
      final south = atlas.shape('chest', {
        'facing': 'south',
        'waterlogged': 'true',
      })!;
      expect(south.wet, isTrue);
      expect(south.intersect(.5, .5, 1, 0, 0, -1, 0, 1)!.t, closeTo(0, 1e-6));
      expect(
        south.intersect(.3, .5, 1, 0, 0, -1, 0, 1)!.t,
        closeTo(1 / 16, 1e-6),
      );
      expect(south.intersect(.02, .5, 1, 0, 0, -1, 0, 1), isNull);
      final west = atlas.shape('chest', {'facing': 'west'})!;
      expect(west.intersect(0, .5, .5, 1, 0, 0, 0, 1)!.t, closeTo(0, 1e-6));
      expect(west.wet, isFalse);
      for (final side in ['left', 'right']) {
        final half = atlas.shape('chest', {'type': side, 'facing': 'south'})!;
        final left = side == 'left';
        expect(left ? half.boxes.last.x0 : half.boxes.last.x1, left ? 0 : 1);
        expect(
          half.intersect(left ? 0 : 1, .5, .5, left ? 1 : -1, 0, 0, 0, .5),
          isNull,
        );
      }
    },
  );

  test('mounts, shulker lids and pot silhouette follow the block state', () {
    expect(
      atlas.shape('blue_shulker_box', {'facing': 'south'})!.boxes.last.z0,
      .25,
    );
    expect(
      atlas.shape('blue_shulker_box', {'facing': 'down'})!.boxes.last.y1,
      .75,
    );
    expect(atlas.shape('decorated_pot', {})!.overhang!.y1, 17 / 16);
    expect(
      atlas.shape('creeper_wall_head', {'facing': 'east'})!.boxes.first.x1,
      .5,
    );
    expect(atlas.shape('piglin_head', {})!.boxes, hasLength(6));
    expect(atlas.shape('conduit', {})!.boxes.single.y0, 5 / 16);
  });

  test('banner icons keep the cloth inside the frame at every rotation', () {
    for (final (name, state) in [
      for (int i = 0; i < 16; i++) ('red_banner', {'rotation': '$i'}),
      for (final dir in ['north', 'east', 'south', 'west'])
        ('blue_wall_banner', {'facing': dir}),
    ]) {
      final icon = atlas.render(name, state);
      expect(
        icon.where(
          (p) => p.a > 0 && (p.x < 1 || p.y < 1 || p.x >= 67 || p.y >= 67),
        ),
        isEmpty,
      );
      expect(
        icon.any(
          (p) => p.a > 0 && (name.startsWith('red') ? p.r > p.b : p.b > p.r),
        ),
        isTrue,
      );
      expect(atlas.shape(name, state)!.overhang, isNotNull);
    }
  });

  void framed(im.Image image) {
    expect(image.any((p) => p.a > 0), isTrue);
    expect(
      image.any(
        (p) =>
            p.a > 0 &&
            (p.x == 0 ||
                p.y == 0 ||
                p.x == image.width - 1 ||
                p.y == image.height - 1),
      ),
      isFalse,
    );
  }

  test('dragon head turns, mounts and drops the jaw while keeping its icon inside the frame', () {
    final rest = atlas.shape('dragon_head', {})!;
    final powered = atlas.shape('dragon_head', {'powered': 'true'})!;
    expect(rest.boxes, hasLength(7));
    expect(rest.overhang!.z1, closeTo(26 / 16, 1e-6));
    expect(powered.overhang!.y0, lessThan(rest.overhang!.y0));
    expect(rest.intersect(.5, .3, 2, 0, 0, -1, 0, 2)!.t, closeTo(6 / 16, 1e-6));
    for (int i = 0; i < 16; i++) {
      framed(
        atlas.render('dragon_head', {'rotation': '$i', 'powered': 'true'}),
      );
    }
    for (final dir in ['north', 'south', 'east', 'west']) {
      final state = {'facing': dir};
      final wall = atlas.shape('dragon_wall_head', state)!;
      expect(wall.boxes.first.y0, closeTo(.25, 1e-6));
      final b = wall.overhang!;
      final front = switch (dir) {
        'north' => 1 - b.z0,
        'south' => b.z1,
        'east' => b.x1,
        _ => 1 - b.x0,
      };
      expect(front, closeTo(22 / 16, 1e-6));
      framed(atlas.render('dragon_wall_head', state));
    }
  });

  test('statue poses and weathering use one model for icons, ray hits and overhangs', () async {
    final client = await repositoryAtlas('..');
    const name = 'copper_golem_statue';
    final standing = client.shape(name, {'facing': 'south'})!;
    expect(standing.boxes, hasLength(9));
    expect(standing.overhang!.y1, 1.5);
    expect(standing.intersect(.5, 2, .5, 0, -1, 0, 0, 2)!.t, closeTo(.5, 1e-6));
    final poses = <String>{};
    for (final pose in ['standing', 'sitting', 'running', 'star']) {
      for (final dir in ['north', 'south', 'east', 'west']) {
        final state = {'facing': dir, 'copper_golem_pose': pose};
        final shape = client.shape(name, state)!;
        expect(shape.overhang!.y0, closeTo(0, 1e-6));
        framed(client.render(name, state));
        final wet = {...state, 'waterlogged': 'true'};
        expect(client.shape(name, wet)!.wet, isTrue);
        final icon = client.render(name, wet);
        framed(icon);
        expect(icon.any((p) => p.b > p.r && p.a > 0), isTrue);
        expect(icon.any((p) => p.r > p.b && p.a > 0), isTrue);
        if (dir == 'south') poses.add(client.icon(name, state).toString());
      }
    }
    expect(poses, hasLength(4));
    final variants = <String>{};
    for (final key in statueSheets.keys) {
      final icon = client.icon(key);
      expect(client.icon('waxed_$key'), icon);
      variants.add(icon.toString());
    }
    expect(variants, hasLength(4));
    final model = Model()..voxels.add((x: 0, y: 0, z: 0, block: name));
    final orbit = RegionOrbit(RegionVolume.model(model).renderer(client))
      ..yaw = 0
      ..pitch = 0;
    final frame = orbit.render();
    final top = frame.rgba.indexWhere((v) => v != 0);
    expect(top, greaterThanOrEqualTo(0));
    orbit.grab(top % 640 + .5, top ~/ 640 + .5, 1);
    expect(orbit.anchor!.y, greaterThan(1.4));
  });

  test(
    'client sheets resolve with block models and preserve copper variants',
    () async {
      final client = await repositoryAtlas('..');
      for (final block in [
        ...chestSheets.keys,
        ...headSheets.keys,
        'light_blue_shulker_box',
        'conduit',
        'red_banner',
        'decorated_pot',
      ]) {
        expect(client.shape(block, {})?.hasPlanes, isTrue, reason: block);
        expect(client.render(block).any((p) => p.a > 0), isTrue, reason: block);
      }
      expect(
        client.icon('waxed_oxidized_copper_chest'),
        client.icon('oxidized_copper_chest'),
      );
      expect(
        client.icon('copper_chest'),
        isNot(equals(client.icon('oxidized_copper_chest'))),
      );
      expect(
        client.icon('skeleton_skull'),
        isNot(equals(client.icon('skeleton_skull', {'rotation': '4'}))),
      );
    },
  );
}
