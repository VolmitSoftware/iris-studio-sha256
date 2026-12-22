import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:test/test.dart';

void main() async {
  final atlas = await repositoryAtlas('..');
  test('legacy chains use the client model in all three axes with water', () {
    final icons = <String>{};
    for (final axis in ['x', 'y', 'z']) {
      final state = {'axis': axis, 'waterlogged': 'true'};
      final shape = atlas.shape('chain', state)!;
      expect(shape.hasPlanes, isTrue);
      expect(shape.wet, isTrue);
      final icon = atlas.icon('chain', state);
      expect(icon, atlas.icon('iron_chain', state));
      icons.add(icon.toString());
    }
    expect(icons, hasLength(3));
  });
  test('water tint follows depth without filling the chain cutouts', () {
    final water = atlas.render('water');
    final dry = atlas.render('chain');
    final wet = atlas.render('chain', {'waterlogged': 'true'});
    int gaps = 0, shaded = 0;
    double low = 1, high = 0;
    for (final a in dry) {
      final b = wet.getPixel(a.x, a.y), c = water.getPixel(a.x, a.y);
      if (c.a == 0) continue;
      if (a.a == 0) {
        expect(b.toList(), c.toList());
        gaps++;
      } else if (a.a == 255 && (a.b - c.b).abs() > 30) {
        final fraction = (b.b - a.b) / (c.b - a.b);
        expect(fraction, inInclusiveRange(-.04, c.aNormalized + .04));
        if (fraction < low) low = fraction;
        if (fraction > high) high = fraction;
        shaded++;
      }
    }
    expect(gaps, greaterThan(100));
    expect(shaded, greaterThan(20));
    expect(high - low, greaterThan(.25));
  });
  test('portal has two recessed surfaces and gateway covers all six faces', () {
    final portal = atlas.shape('end_portal', {})!;
    expect(portal.hasPlanes, isTrue);
    expect(portal.intersect(.4, 1, .7, 0, -1, 0, 0, 1)!.t, closeTo(.25, 1e-6));
    expect(portal.intersect(.4, 0, .7, 0, 1, 0, 0, 1)!.t, closeTo(.375, 1e-6));
    expect(portal.intersect(.4, .5, 0, 0, 0, 1, 0, 1), isNull);
    expect(atlas.shape('end_gateway', {}), isNull);
    for (final side in ['up', 'down', 'east', 'west', 'north', 'south']) {
      final face = atlas.face('end_gateway', {}, side);
      expect(face.every((p) => p >>> 24 == 255), isTrue);
      expect(face.toSet().length, greaterThan(8));
      expect(face.any((p) => (p >> 8 & 255) > (p & 255)), isTrue);
    }
    expect(atlas.icon('end_portal'), isNot(equals(atlas.icon('end_gateway'))));
  });
}
