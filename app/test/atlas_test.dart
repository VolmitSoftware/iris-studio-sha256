import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:test/test.dart';

void main() {
  final bytes = File('lib/assets/VolmitAtlas.zip').readAsBytesSync();
  final atlas = Atlas(bytes);
  test('rejects modified archives', () {
    expect(
      () => Atlas(Uint8List.fromList(bytes)..[5] ^= 1),
      throwsFormatException,
    );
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
      expect(atlas.render('glass').any((p) => p.a > 0 && p.a < 255), isTrue);
      expect(
        atlas.render('grass_block').getPixel(34, 16).g,
        greaterThan(atlas.render('grass_block').getPixel(34, 16).r),
      );
    },
  );
}
