import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/region.dart';
import 'region_test.dart' show volume;
import 'package:iris_studio/mojang_io.dart';
import 'package:test/test.dart';

Future<void> main() async {
  final Uint8List bytes = File('lib/assets/shapes.zip').readAsBytesSync();
  final Atlas atlas = await repositoryAtlas('..');
  test('rejects modified archives', () {
    expect(
      () => Atlas(Uint8List.fromList(bytes)..[5] ^= 1, const {}, sourceLabel: 'test'),
      throwsFormatException,
    );
  });
  test('missing images leave faces transparent', () {
    final Atlas bare = Atlas(bytes, const {}, sourceLabel: 'test');
    expect(bare.render('stone').any((p) => p.a > 0), isFalse);
  });
  test(
    'the Studio fluid renderer tints unmarked faces and preserves transparency',
    () {
      final water = atlas.render('water');
      final p = water.getPixel(34, 15);
      expect(p.b, greaterThan(p.g));
      expect(p.g, greaterThan(p.r));
      expect(p.a, inExclusiveRange(0, 255));
      final lava = atlas.render('lava').getPixel(34, 15);
      expect(lava.r, greaterThan(lava.b));
    },
  );
  test('resolves and renders every bundled default state', () {
    expect(atlas.blocks, hasLength(1307));
    for (final block in atlas.blocks) {
      expect(atlas.render(block).any((p) => p.a > 0), isTrue, reason: block);
    }
  });
  test(
    'rotations, transparent faces, tint, partial and multipart geometry',
    () {
      for (final (name, state) in [
        ('grass_block', {'snowy': 'true'}),
        ('oak_stairs', {'facing': 'west'}),
        ('oak_log', {'axis': 'x'}),
        ('oak_fence', {'east': 'true'}),
      ]) {
        expect(
          atlas.icon(name, state),
          isNot(equals(atlas.icon(name))),
          reason: name,
        );
      }
      expect(atlas.properties('oak_stairs')['facing'], contains('west'));
      expect(atlas.render('white_stained_glass').any((p) => p.a > 0 && p.a < 255), isTrue);
      expect(
        atlas.render('grass_block').getPixel(34, 16).g,
        greaterThan(atlas.render('grass_block').getPixel(34, 16).r),
      );
    },
  );
  test('flowers retain cutouts and fluid fills only the gaps', () {
    for (final id in ['poppy', 'brown_mushroom', 'allium']) {
      final tile = atlas.render(id);
      expect(tile.where((p) => p.a > 0).length, inExclusiveRange(0, 800));
    }
    final water = atlas.render('water').getBytes();
    for (final id in ['oak_slab', 'oak_fence']) {
      final dry = atlas.render(id);
      final wet = atlas.render(id, {'waterlogged': 'true'});
      expect(wet.where((p) => p.a == 255).length,
          dry.where((p) => p.a == 255).length);
      expect(wet.where((p) => p.a > 0 && p.a < 255 && p.b > p.r), isNotEmpty);
      expect(wet.getBytes(), isNot(equals(water)));
    }
    expect(atlas.render('water').getBytes(), water);
  });

  test('grass spans a step but cut edges and authored dirt stay exposed', () async {
    for (final material in ['grass_block', 'dirt']) {
      final area = RegionVolume.read(volume(material, terrace: true));
      final renderer = area.renderer(atlas);
      final base = renderer.render();
      for (final scale in [2, 4]) {
        final image = (await renderer.detail(base, scale, 0, () => true))!;
        bool greenSide(int x, int z, int y) {
          final left = (65 + x - z) * scale;
          final top = (12 - y) * scale + (x + z - 1) * scale ~/ 2;
          final color = image.rgba[(top + scale) * image.width + left + scale + scale ~/ 2];
          expect(color >>> 24, 255);
          return ((color >>> 8) & 255) > (color & 255);
        }
        expect(greenSide(28, 28, 9), material == 'grass_block');
        expect(greenSide(63, 28, 8), isFalse);
      }
    }
  });

  test('a gap exposes a block behind the canopy at both resolutions', () async {
    final snow = RegionVolume.read(volume('snow_block')).renderer(atlas);
    final dirt = RegionVolume.read(volume('dirt')).renderer(atlas);
    final first = snow.render();
    final second = dirt.render();
    // The same leaf blocks cover both samples. The exposed interior differs.
    final pos = (28 + 50 - 16 + 1) * first.width + 65;
    expect(first.rgba[pos], isNot(second.rgba[pos]));
    final high = await snow.detail(first, 4, 0, () => true);
    final other = await dirt.detail(second, 4, 0, () => true);
    expect(high!.width, first.width * 4);
    expect(high.rgba, isNot(equals(other!.rgba)));
    expect(await snow.detail(first, 2, 0, () => false), isNull);
    for (final y in [-16, 5, -8, 10, -2, 7]) {
      snow.render(cut: y, turn: 1, stride: 2);
    }
    expect(snow.render(turn: 4).rgba, first.rgba);
    expect(snow.render(turn: 1).rgba, isNot(equals(first.rgba)));
  });
}
