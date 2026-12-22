import 'package:iris_studio/creation.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/water_config.dart';
import 'package:test/test.dart';

void main() {
  Creation blank() => Creation(Foundation.blank)
    ..key = 'coast'
    ..name = 'Caldera coast';

  test(
    'Blank keeps four resources until the author requests separate coasts',
    () {
      final design = blank();
      expect(design.build().files, hasLength(4));
      final original = design.fingerprint;
      design
        ..customCoast = true
        ..rivers = true
        ..regions.add('west')
        ..rainfall = .75
        ..regionClimates['west'] = 'Tropical'
        ..seaMaterial = 'Volcanic stone'
        ..shoreMaterial = 'Sandstone'
        ..shallowDepth = 9
        ..deepDepth = 31
        ..beachWidth = 7;
      expect(design.fingerprint, isNot(original));
      final pack = Pack.unzip(design.build().zip());
      final west = pack.read('regions/west.json');
      expect(west['hydrologyPolicy'], climatePolicy('Tropical'));
      expect(pack.read('regions/starter.json')['hydrologyPolicy'], {
        'rainfall': .75,
        'pondDensity': .75,
      });
      expect(west['shoreMinimumWidth'], 7);
      expect(west['seaBiomes'], ['coast/sea']);
      expect(west['shoreBiomes'], ['coast/shore']);
      final sea = pack.read('biomes/coast/sea.json');
      expect(sea['generators'].single, {
        'generator': 'terrain',
        'min': -31,
        'max': -9,
      });
      expect(sea['layers'], materialLayers('Volcanic stone'));
      expect(
        pack.read('biomes/coast/shore.json')['layers'],
        materialLayers('Sandstone'),
      );
      expect(
        pack.files.keys,
        containsAll(['generators/flat.json', 'generators/terrain.json']),
      );
      design.removeRegion('west');
      expect(design.regionClimates, isEmpty);
      design.customCoast = false;
      expect(design.build().files, hasLength(4));
    },
  );

  test('only automatic depths adapt to raising the floor', () {
    final design = blank()
      ..customCoast = true
      ..floor = 48;
    expect(design.deepDepth, 15);
    design.floor = 0;
    expect(design.deepDepth, 38);
    design
      ..deepDepth = 31
      ..floor = 48;
    expect(design.errors.single, contains('below the build floor'));
    design
      ..deepDepth = 5
      ..shallowDepth = 6;
    expect(design.errors.single, contains('shallow depth first'));
    design
      ..shallowDepth = 4
      ..beachWidth = 65;
    expect(design.errors.single, contains('shore width'));
  });
}
