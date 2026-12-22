import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:image/image.dart' as im;
import 'package:test/test.dart';

Future<void> main() async {
  final atlas = await repositoryAtlas('..');
  test('raised rail pivots at the center, rescaled to reach both edges', () {
    final rail = atlas.shape('rail', {'shape': 'ascending_north'})!;
    expect(rail.hasPlanes, isTrue);
    expect(rail.boxes, isEmpty);
    for (final z in [.16, .35, .66, .92]) {
      final hits = [
        for (int i = 0; i < 16; i++)
          rail.intersect((i + .5) / 16, 1, z, 0, -1, 0, 0, 1),
      ].nonNulls;
      expect(hits, isNotEmpty);
      expect(hits.first.t, closeTo(z - 1 / 16, 1e-6));
      expect(hits.length, lessThan(16));
    }
  });

  test('powered levers lean opposite ways on the same base', () {
    final off = atlas.shape('lever', {'powered': 'false'})!;
    final on = atlas.shape('lever', {'powered': 'true'})!;
    expect(on.boxes.length, 2);
    expect(on.boxes.first.y1, 2.98 / 16);
    expect(on.boxes.last.z0, lessThan(off.boxes.last.z0));
    expect(on.boxes.last.z1, lessThan(off.boxes.last.z1));
    expect(
      atlas.icon('lever'),
      isNot(equals(atlas.icon('lever', {'powered': 'true'}))),
    );
    final lantern = atlas.shape('lantern', {'waterlogged': 'true'})!;
    expect(lantern.crossed, isFalse);
    expect(lantern.hasPlanes, isTrue);
    expect(lantern.wet, isTrue);
    expect(lantern.intersect(.5, .25, 1, 0, 0, -1, 0, 1), isNotNull);
    expect(lantern.intersect(.05, .25, 1, 0, 0, -1, 0, 1), isNull);
  });

  test('rotated log caps and corner stairs use their own state geometry', () {
    final cap = atlas.face('oak_log', {'axis': 'y'}, 'up').toList()..sort();
    final end = atlas.face('oak_log', {'axis': 'x'}, 'east').toList()..sort();
    final bark = atlas.face('oak_log', {'axis': 'x'}, 'up').toList()..sort();
    expect(end, cap);
    expect(bark, isNot(equals(cap)));
    double upperArea(String shape) => atlas
        .shape('oak_stairs', {'shape': shape})!
        .boxes
        .where((b) => b.y0 == .5)
        .fold<double>(0, (a, b) => a + (b.x1 - b.x0) * (b.z1 - b.z0));
    expect(upperArea('inner_left'), .75);
    expect(upperArea('straight'), .5);
    expect(upperArea('outer_right'), .25);
  });

  test('conditional multipart, inherited textures, rotated cropped UVs and fallback', () {
    final image = im.Image(width: 16, height: 16, numChannels: 4);
    for (final p in image) {
      p.setRgba(p.x * 10, p.y * 10, 0, 255);
    }
    final custom = Atlas(
      File('lib/assets/shapes.zip').readAsBytesSync(),
      {'assets/minecraft/textures/block/stone.png': im.encodePng(image)},
      sourceLabel: 'fixture',
      modelFiles: {
        'assets/minecraft/blockstates/stone.json': jsonEncode({
          'multipart': [
            {
              'when': {
                'AND': [
                  {'facing': 'east|west'},
                  {
                    'OR': [
                      {'lit': 'true'},
                      {'active': 'true'},
                    ],
                  },
                ],
              },
              'apply': [
                {'model': 'block/test'},
              ],
            },
          ],
        }),
        'assets/minecraft/models/block/test.json': jsonEncode({
          'parent': 'block/base',
          'textures': {'sample': 'block/stone'},
        }),
        'assets/minecraft/models/block/base.json': jsonEncode({
          'textures': {'top': '#sample'},
          'elements': [
            {
              'from': [0, 0, 0],
              'to': [16, 8, 16],
              'faces': {
                'up': {
                  'texture': '#top',
                  'rotation': 90,
                  'uv': [4, 8, 12, 16],
                },
              },
            },
          ],
        }),
      },
    );
    expect(custom.shape('stone', {'facing': 'north'}), isNull);
    expect(custom.shape('stone', {'facing': 'east', 'lit': 'false'}), isNull);
    final part = custom.shape('stone', {'facing': 'west', 'active': 'true'})!;
    final hit = part.intersect(.125, 1, .375, 0, -1, 0, 0, 1)!;
    expect(hit.t, .5);
    expect(hit.color & 255, 70);
    expect(hit.color >> 8 & 255, 150);
    expect(custom.render('stone').any((p) => p.a > 0), isTrue);
  });
}
