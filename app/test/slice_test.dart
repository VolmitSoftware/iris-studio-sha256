import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

class _Atlas implements Atlas {
  @override
  List<String> get blocks => [];
  @override
  Uint32List face(String block, Map<String, String> state, String direction) =>
      Uint32List(256)..fillRange(0, 256, 0xffef3d25);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('saved cameras preserve the three cuts and reject corrupt ranges', () {
    const limits = (x: (-512, -1), y: (-64, 319), z: (0, 511));
    const cuts = (x: (-402, -70), y: (23, 23), z: (10, 120));
    const camera = SliceCamera(
      x: -32,
      z: 0,
      yaw: 1.5,
      pitch: -.8,
      bounds: cuts,
      limits: limits,
      pivot: cuts,
      anchor: (x: 2.5, y: 12, z: 40, u: 6, v: 26.5),
      axis: 'X',
      section: true,
      level: -153,
    );
    final data = jsonDecode(jsonEncode(camera));
    final saved = SliceCamera.read(data)!;
    expect(saved.toJson(), equals(camera.toJson()));
    data['bounds']['x'] = [-513, -2];
    expect(SliceCamera.read(data), isNull);
    data['bounds']['x'] = [-1, -20];
    expect(SliceCamera.read(data), isNull);
    expect(SliceCamera.read({}), isNull);
  });
  test(
    'six faces clip complete runs from above and below, including refined rays',
    () async {
      const box = (x: (3, 6), y: (-4, -1), z: (8, 11));
      final area = RegionVolume.field(
        16,
        -8,
        (x, y, z) =>
            box.x.contains(x) && box.y.contains(y - 8) && box.z.contains(z)
            ? 0xff0000
            : 0x0000ff,
      );
      expect(area.limits.parse(box.coordinates), box);
      for (final value in [
        {
          'x': [2, 1],
        },
        {
          'z': [-1, 3],
        },
        {
          'y': [0, 8],
        },
        {
          'q': [1, 3],
        },
      ]) {
        expect(() => area.limits.parse(value), throwsFormatException);
      }
      final renderer = area.renderer(_Atlas());
      final camera = RegionOrbit(renderer)
        ..bounds = box
        ..pivot = box;
      for (final axis in ['X', 'Y', 'Z']) {
        final layer = renderer.section(axis, box.along(axis).$1, bounds: box);
        expect(layer.rgba.where((pixel) => pixel != 0), hasLength(16));
      }
      for (final pitch in [-1.5, -.5, 0.0, .5, 1.5]) {
        for (final yaw in [0.0, math.pi / 2, math.pi, 4.1]) {
          camera
            ..yaw = yaw
            ..pitch = pitch;
          final frame = camera.render();
          expect(frame.rgba[320 * 640 + 320] & 255, greaterThan(0));
          expect(frame.rgba.any((p) => p & 0xff0000 != 0), isFalse);
        }
      }
      final detail = await camera.refine(
        null,
        const RegionCrop(300, 300, 40, 40, 4),
        () => true,
      );
      expect(
        detail!.rgba.every((p) => p & 255 > 0 && p & 0xff0000 == 0),
        isTrue,
      );
    },
  );
  test('camera orbits the picked face and scales angular travel with zoom', () {
    final scene = RegionOrbit(
      RegionVolume.field(16, 0, (x, y, z) => 0x123456).renderer(_Atlas()),
    );
    scene.grab(245, 213, 16);
    final first = scene.anchor!;
    final start = scene.yaw;
    scene.turn(20, 12, zoom: 32);
    expect(start - scene.yaw, closeTo(.005, 1e-12));
    scene.grab(245, 213, 16);
    final after = scene.anchor!;
    expect(first.x, closeTo(after.x, 1e-7));
    expect(first.y, closeTo(after.y, 1e-7));
    expect(first.z, closeTo(after.z, 1e-7));
  });
  test(
    'sparse models preserve signed coordinates and non-square dimensions',
    () {
      final model = Model()
        ..voxels.addAll([
          (x: -6, y: -3, z: 4, block: 'stone'),
          (x: 3, y: -2, z: 5, block: 'stone'),
        ]);
      final area = RegionVolume.model(model);
      expect(area.limits, (x: (-6, 3), y: (-3, -2), z: (4, 5)));
      final camera = RegionOrbit(area.renderer(_Atlas()))
        ..bounds = (x: (3, 3), y: (-3, -3), z: (4, 5));
      expect(camera.render().rgba.every((v) => v == 0), isTrue);
      camera.bounds = (x: (3, 3), y: (-2, -2), z: (5, 5));
      expect(camera.render().rgba.any((v) => v != 0), isTrue);
    },
  );
  test('walk collides with walls, climbs one step, jumps, lands and stays inside limits', () {
    final volume = RegionVolume.field(
      16,
      -4,
      (x, y, z) =>
          y <= 1 || z == 6 && y <= 2 || z == 4 && y <= 6 ? 0x336699 : 0,
    );
    final camera = RegionOrbit(volume.renderer(_Atlas()));
    final player = RegionWalk(camera);
    expect(player.spawn(), isTrue);
    expect(player.y, 2);
    player
      ..yaw = 0
      ..keys.add('W');
    for (int i = 0; i < 45; i++) {
      player.step(.03);
    }
    expect(player.z, greaterThanOrEqualTo(5.29));
    expect(player.z, lessThan(5.4));
    player.keys
      ..clear()
      ..add('SPACE');
    player.step(.1);
    expect(player.y, greaterThan(2));
    player.keys.clear();
    for (int i = 0; i < 30; i++) {
      player.step(.04);
    }
    expect(player.grounded, isTrue);
    player.yaw = math.pi;
    final original = player.render(90, 60);
    player.fov = 105;
    expect(player.render(90, 60).rgba, isNot(equals(original.rgba)));
    expect(player.spawn(hit: (x: 10, y: 3, z: 6, u: 0, v: 0)), isTrue);
    expect(player.y, 3);
    expect(player.x, 10.5);
  });
}
