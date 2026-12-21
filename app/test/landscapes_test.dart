import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/components.dart';
import 'package:iris_studio/templates.dart';
import 'package:iris_studio/geography.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/samples.dart';
import 'package:test/test.dart';

void main() {
  final catalog = LandscapeCatalog(
    File('lib/assets/landscapes.zip').readAsBytesSync(),
  );
  final inspector = PackInspector(
    Schemas(
      File('lib/assets/schemas.zip').readAsBytesSync(),
      File('lib/assets/registry.zip').readAsBytesSync(),
    ),
  );
  Creation start(Foundation kind) => Creation(kind, catalog: catalog)
    ..key = 'example'
    ..name = 'Example';
  test('generated samples match each default pack and stay out of exports', () {
    final samples = TerrainSamples(
      File('lib/assets/samples.zip').readAsBytesSync(),
    );
    for (final kind in Foundation.values) {
      final project =
          (start(kind)
                ..key = kind.name
                ..name = kind.title)
              .build();
      expect(
        samples.version(kind),
        TerrainSamples.fingerprint(project),
        reason: kind.title,
      );
      expect(project.files.keys.where((s) => s.endsWith('.bin')), isEmpty);
      final seen = <(int, int)>{};
      final count = samples.count(kind);
      expect(count, kind.habitats.isEmpty ? 2 : 9);
      for (var i = 0; i < count; i++) {
        final chunk = samples.chunk(kind, i);
        expect(seen.add((chunk.x, chunk.z)), isTrue);
        expect(chunk.minY, -64);
        expect(chunk.height, 384);
        expect(chunk.block(0, chunk.surface(0, null)), isNotEmpty);
        expect(samples.icon(kind, i).take(4), [137, 80, 78, 71]);
      }
    }
  });
  test(
    'all curated landscapes ship with complete editable resource graphs',
    () {
      final seen = <String>{};
      for (final kind in Foundation.values) {
        final d = start(kind);
        seen.addAll(d.habitats);
        final source = Pack.unzip(d.build().zip());
        final index = inspector.index(source);
        expect(index.exportErrors, isEmpty, reason: kind.title);
        expect(
          index.reachable,
          containsAll(source.files.keys),
          reason: kind.title,
        );
        if (d.habitats.isEmpty) {
          expect(source.files, hasLength(4));
        } else {
          expect(
            index.targets('biomes').length,
            greaterThanOrEqualTo(10),
            reason: kind.title,
          );
          expect(index.targets('generators').length, greaterThan(2));
          expect(index.targets('objects'), isNotEmpty, reason: kind.title);
          if (d.caves) expect(index.targets('caves').length, greaterThan(1));
        }
      }
      expect(seen, containsAll(catalog.regions.keys));
    },
  );
  test(
    'selecting a subset omits unused definitions and preserves shared links',
    () {
      final d = start(Foundation.standard)
        ..caves = false
        ..trees = false
        ..decorateHabitats = false;
      d.habitats
        ..clear()
        ..add('orchards');
      d.assignments['wild/orchards'] = {'temperate/meadows'};
      final p = d.build();
      final index = inspector.index(p);
      expect(index.exportErrors, isEmpty);
      expect(p.read('regions/wild/orchards.json')['landBiomes'], [
        'temperate/meadows',
      ]);
      expect(
        p.files,
        isNot(contains('biomes/temperate/golden-poplar-grove.json')),
      );
      expect(index.targets('caves'), isEmpty);
      expect(index.targets('objects'), isEmpty);
      d.preset(Foundation.underworld);
      expect(d.habitats, contains('souls'));
      expect(d.assignments, isEmpty);
      d.preset(Foundation.blank);
      expect(d.habitats, isEmpty);
    },
  );

  test('all regional biomes have a preview and searchable names', () {
    for (final r in catalog.regions.values) {
      final pack = catalog.components(r.source, only: r);
      expect(r.matches(r.caves.first.toUpperCase()), isTrue);
      for (final key in r.keys) {
        final model = biomeSketch(pack, pack.read('biomes/$key.json'), 310);
        expect(model.voxels, isNotEmpty, reason: key);
      }
    }
  });
  test('rejects mixed editions and empty land pools', () {
    final d = start(Foundation.tropical);
    d.habitats.add('souls');
    expect(d.build, throwsFormatException);
    d.restoreHabitats();
    d.assignments['wild/caldera'] = {};
    expect(d.build, throwsFormatException);
    d.restoreHabitats();
    final p = d.build();
    final water = p.read(p.dimension)['hydrology'];
    expect(
      [for (final f in water['fluids']) f['name']],
      ['water', 'lava', 'crust'],
    );
    expect(
      p.read('biomes/tropical/volcanoes.json')['hydrologyPolicy']['fluid'],
      'lava',
    );
  });

  test(
    'components copy into other editions without clobbering names or links',
    () {
      final library = inspector.index(catalog.components('underworld'));
      final startPack = start(Foundation.frozen).build();
      final template = StudioTemplate.capture(
        library,
        'regions/wild/souls.json',
        'Soul glass barrens',
        inspector.schemas,
      );
      final pack = template
          .instantiate(startPack, 'polar', {})
          .attach(startPack.dimension, 'regions/polar.json');
      expect(
        pack.read('regions/polar.json')['landBiomes'],
        contains('frozen/ice-spikes-2'),
      );
      expect(
        pack.read('biomes/frozen/ice-spikes-2.json')['name'],
        'Underworld Ice Spikes',
      );
      for (final f in startPack.files.keys.where(
        (f) => f != startPack.dimension,
      )) {
        expect(pack.files[f], same(startPack.files[f]), reason: f);
      }
      final graph = inspector.index(pack);
      expect(graph.exportErrors, isEmpty);
      expect(graph.reachable, containsAll(pack.files.keys));
      for (final role in BiomeRole.values) {
        final placed = pack.attach(
          'regions/starter.json',
          'biomes/frozen/ice-spikes-2.json',
          role: role,
        );
        expect(
          placed.read('regions/starter.json')[role.field],
          contains('frozen/ice-spikes-2'),
        );
      }
    },
  );
}
