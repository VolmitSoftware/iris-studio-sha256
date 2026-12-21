import 'dart:io';

import 'package:iris_studio/components.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/jigsaw_kits.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final inspector = PackInspector(
    Schemas(
      File('lib/assets/schemas.zip').readAsBytesSync(),
      File('lib/assets/registry.zip').readAsBytesSync(),
    ),
  );
  Creation draft(Foundation kind) => Creation(kind)
    ..name = kind.title
    ..key = 'project';
  test('each starter and biome insertion resolves its resource references', () {
    final minimal = draft(Foundation.blank).build();
    for (final style in Foundation.values) {
      final world = Pack.unzip(draft(style).build().zip());
      expect(inspector.index(world).errors, isEmpty, reason: style.title);
      final attached = minimal.insertBiome(
        'regions/starter.json',
        'test',
        style,
      );
      expect(inspector.index(attached).errors, isEmpty, reason: style.title);
      if (style == Foundation.skylands) {
        expect(
          attached.read('biomes/test.json')['floatingChildBiomes'][0]['biome'],
          'test',
        );
      }
      if (style.roof) {
        expect(world.read(world.dimension)['upperDimension'], world.key);
      }
      if (style.hasCoast) {
        expect(
          world.files.keys,
          containsAll(['biomes/coast/shore.json', 'biomes/coast/sea.json']),
        );
      }
      if (style.fluid == 'lava') {
        expect(
          world.read(world.dimension)['fluidPalette']['palette'][0]['block'],
          'minecraft:lava',
        );
      }
    }
  });
  test(
    'switching foundations reverts defaults and preserves a custom material',
    () {
      final d = draft(Foundation.underworld);
      expect(d.sea, 36);
      d.rock = 'tuff';
      d.preset(Foundation.standard);
      expect(
        [d.environment, d.fluid, d.rock, d.trees, d.sea],
        ['NORMAL', 'water', 'tuff', true, 63],
      );
      d.preset(Foundation.blank);
      expect([d.trees, d.caves, d.rivers], [false, false, false]);
    },
  );
  test('manual pools, cave and structure choices survive round-trip', () {
    final d = draft(Foundation.blank)
      ..biomes['mist'] = Foundation.frozen
      ..regions.add('highlands')
      ..assignments['starter'] = {'mist'}
      ..assignments['highlands'] = {'starter', 'mist'}
      ..caves = true
      ..caveTemplate = 'Crystal vaults'
      ..kit = jigsawTemplates.last
      ..spacing = 48;
    final p = Pack.unzip(d.build().zip());
    expect(p.read('regions/highlands.json')['landBiomes'], ['starter', 'mist']);
    expect(p.read('regions/starter.json')['landBiomes'], ['mist']);
    expect(p.read('biomes/mist.json')['generators'][0]['generator'], 'terrain');
    expect(p.read('caves/halls.json')['cavern']['height'], 54);
    expect(p.read(p.dimension)['structures'][0]['spacing'], 48);
    expect(inspector.index(p).errors, isEmpty);
    d.spacing = 8;
    expect(d.build, throwsFormatException);
    d.kit = null;
    expect(d.errors, isEmpty);
  });
  test('both bare and namespaced air identifiers produce empty cells', () {
    for (final key in ['air', 'cave_air', 'void_air']) {
      expect(isAir(key), isTrue);
      expect(isAir('minecraft:$key'), isTrue);
    }
    expect(isAir('minecraft:stone'), isFalse);
  });
}
