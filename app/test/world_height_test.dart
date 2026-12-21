import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_guide.dart';
import 'package:test/test.dart';

void main() {
  final schemas = Schemas(File('lib/assets/schemas.zip').readAsBytesSync());
  final inspector = PackInspector(schemas);
  final draft = Creation(Foundation.blank)
    ..key = 'ice'
    ..name = 'Ice';
  final pack = draft.build();
  final dimension = pack.read(pack.dimension)
    ..remove('logicalHeight')
    ..remove('dimensionHeight');
  Pack withHeight(Json values) =>
      pack.write(pack.dimension, {...dimension, ...values});
  WorldHeight limits(Json fields) => WorldHeight.read(fields);

  test('omitted height and partial ranges inherit different Iris defaults', () {
    final world = limits({});
    expect(
      (world.floor, world.ceiling, world.logical, world.sea),
      (-64, 320, 256, 63),
    );
    expect(
      limits({
        'dimensionHeight': {'max': 272},
      }).floor,
      16,
    );
    expect(
      limits({
        'dimensionHeight': {'min': -224},
      }).ceiling,
      32,
    );
    expect(
      limits({
        'dimensionHeight': {'min': -64},
      }).issue,
      contains('logicalHeight'),
    );
    expect(
      limits({
        'dimensionHeight': {'min': '-64.5', 'max': '320'},
      }).floor,
      -64,
    );
    expect(
      limits({'dimensionHeight': <String, dynamic>{}, 'logicalHeight': 0})
          .issue,
      isNull,
    );
    expect(limits({'logicalHeight': 384}).issue, isNull);
    for (final bad in [-1, 385, 12.5, 'two', true]) {
      expect(
        withHeight({'logicalHeight': bad}).health.heightIssues,
        isNotEmpty,
      );
    }
    for (final bad in [
      null,
      [],
      0,
      'snippet/missing',
      'nonsense',
      {'max': true},
      {'min': 'NaN'},
    ]) {
      expect(
        withHeight({'dimensionHeight': bad}).health.heightIssues,
        isNotEmpty,
      );
    }
  });
  test(
    'validate floor and span separately, including the engine boundaries',
    () {
      for (final (floor, top) in [
        (-2032, 2032),
        (2016, 2032),
        (0, 16),
        (0, 4064),
      ]) {
        final p = withHeight({
          'dimensionHeight': {'min': floor, 'max': top},
          'logicalHeight': top - floor,
        });
        expect(p.health.configurationErrors, isEmpty);
      }
      for (final (floor, top) in [
        (-2048, 0),
        (2032, 2048),
        (0, 0),
        (0, 4080),
        (-65, 319),
        (0, 47),
      ]) {
        expect(WorldHeight(floor, top, 0, 0).boundsIssue, isNotNull);
      }
      final tall = Creation(Foundation.blank)
        ..key = 'tall'
        ..name = 'Tall'
        ..floor = -2032
        ..ceiling = 2032;
      expect(tall.errors, isEmpty);
      expect(tall.build().health.configurationErrors, isEmpty);
    },
  );
  test(
    'short and qualified range links feed guided bounds and export health',
    () {
      const file = 'snippet/range/cold/ice.json';
      for (final name in ['snippet/cold/ice', 'snippet/range/cold/ice']) {
        final p = withHeight({'dimensionHeight': name, 'logicalHeight': 80})
            .write(file, {'max': 96});
        final doc = p.read(p.dimension);
        final index = inspector.index(p);
        expect(index.exportErrors, isEmpty);
        expect(index.reachable, contains(file));
        final scale = SettingScale.forField(
          'dimensions',
          [],
          'fluidHeight',
          schemas.resolve(
            'dimensions',
            schemas.property(schemas.root('dimensions'), 'fluidHeight'),
          ),
          doc,
          advanced: false,
          pack: p,
        )!;
        expect((scale.low, scale.high), (16, 95));
        final invalid = p.write(file, {'min': 1, 'max': 97});
        expect(inspector.index(invalid).exportErrors.join(), contains('floor'));
        expect(inspector.index(p.remove(file)).exportErrors, isNotEmpty);
        expect(p.write(file, [1, 2]).health.heightIssues, isNotEmpty);
        const WorldHeight(16, 96, 70, 48).apply(doc, WorldHeight.read(doc, p));
        expect(doc['dimensionHeight'], name);
        expect(doc['fluidHeight'], 48);
        const WorldHeight(0, 256, 256, 48).apply(doc, WorldHeight.read(doc, p));
        expect(doc['dimensionHeight'], {'min': 0, 'max': 256});
        expect(p.read(file), {'max': 96});
      }
    },
  );
  test('repair a snippet reference containing a file extension', () {
    const file = 'snippet/range/flat.json';
    final p = withHeight({'dimensionHeight': file})
        .write(file, {'min': 0, 'max': 256});
    final doc = p.read(p.dimension);
    inspector.index(p).broken.values.single.retarget(doc, file);
    expect(doc['dimensionHeight'], 'snippet/range/flat');
    expect(inspector.index(p.write(p.dimension, doc)).exportErrors, isEmpty);
  });
  test(
    'one revision retains unknown values and reverses all limits together',
    () {
      final p = withHeight({
        'dimensionHeight': {'min': -64, 'max': 320, 'extra': true},
        'custom': 17,
      });
      final doc = p.read(p.dimension);
      const WorldHeight(0, 128, 128, 40).apply(doc, WorldHeight.read(doc, p));
      expect(doc['dimensionHeight'], {'min': 0, 'max': 128, 'extra': true});
      expect(doc['custom'], 17);
      final h = History(p)..edit(p.write(p.dimension, doc));
      h.undo();
      expect(h.current, p);
      h.redo();
      expect(h.current.read(p.dimension), doc);
    },
  );
}
