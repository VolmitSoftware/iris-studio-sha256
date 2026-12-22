import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_guide.dart';
import 'package:iris_studio/sketch.dart';
import 'package:test/test.dart';

void main() {
  final schemas = Schemas(File('lib/assets/schemas.zip').readAsBytesSync());
  final source =
      (Creation(Foundation.overworld)
            ..key = 'valley'
            ..name = 'Valley')
          .build();
  final dimension = source.read(source.dimension);
  Json field(String key) => schemas.resolve(
    'dimensions',
    schemas.property(schemas.root('dimensions'), key),
  );
  SettingScale? scale(String key, {bool advanced = false, Json? doc}) =>
      SettingScale.forField(
        'dimensions',
        [],
        key,
        field(key),
        doc ?? dimension,
        advanced: advanced,
      );

  test('guided windows follow world bounds without limiting exact fields', () {
    final narrow = scale(
      'fluidHeight',
      doc: {
        'dimensionHeight': {'min': 16, 'max': 96},
      },
    )!;
    expect((narrow.low, narrow.high), (16, 95));
    expect(narrow.fromSlider(42.8), 43);
    expect(narrow.display(43), 'Y 43');
    expect(scale('fluidHeight', advanced: true)!.high, 1024);
    final zoom = scale('continentZoom')!;
    expect(zoom.suggested, isTrue);
    expect(zoom.examples['Continental'], Foundation.continental.scale);
    expect(zoom.display(1.5), '1.5×');
    expect(scale('continentZoom', advanced: true)!.high, 512);
    expect(numericIssue(field('continentZoom'), 64), isNull);
    expect(
      scale('landChance')!.examples['Archipelago'],
      Foundation.islands.chance,
    );
    expect(scale('landChance')!.display(.625), '62.5%');
    expect(numericIssue(field('landChance'), 1.2), 'Maximum 1');
    expect(numericIssue(field('fluidHeight'), 5.4), 'Enter a whole number.');
  });
  test(
    'the three sampling fields only accept the intervals supported by Iris',
    () {
      final inspector = PackInspector(schemas);
      for (final key in [
        'terrainSamplingStep',
        'caveDensitySamplingStep',
        'biomeBoundsSamplingStep',
      ]) {
        final step = key == 'biomeBoundsSamplingStep' ? 4 : 1;
        expect(scale(key), isNull);
        expect(scale(key, advanced: true), isNull);
        final allowed = [step, step * 2, step * 4, step * 8];
        expect(field(key)['enum'], allowed);
        for (final value in [
          ...allowed,
          0,
          -1,
          step * 3,
          step * 16,
          4.5,
          '4',
          null,
          true,
        ]) {
          final revised = source.write(source.dimension, {
            ...dimension,
            key: value,
          });
          final report = inspector.index(revised);
          if (allowed.contains(value)) {
            expect(report.exportErrors, isEmpty);
            expect(numericIssue(field(key), value), isNull);
          } else {
            final problem = report.exportErrors.single;
            expect(problem, contains(key));
            expect(report.locations[problem]!.trail, [key]);
            expect(numericIssue(field(key), value), isNotNull);
          }
        }
      }
    },
  );
  test(
    'map comparison uses the same seed and leaves the active pack unchanged',
    () {
      const request = MapRequest('CONTINENT', size: 72, scale: 16);
      final image = sketch(source, request, 1337).image;
      final doc = withSetting(dimension, ['landChance'], 0);
      final staged = sketch(
        source,
        request,
        1337,
        overrides: {source.dimension: doc},
      ).image;
      expect(staged, isNot(equals(image)));
      expect(
        staged,
        sketch(source.write(source.dimension, doc), request, 1337).image,
      );
      expect(source.read(source.dimension), dimension);
    },
  );
  test('nested noise edits match an applied preview and preserve siblings', () {
    const path = 'generators/terrain.json';
    const request = NoiseRequest(path, size: 56);
    final atlas = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
    final doc = source.read(path);
    final trial = withSetting(doc, ['composite', 0, 'style', 'zoom'], 3);
    final sketch = NoiseSketch(source, atlas, 235);
    final grid = sketch.sample(request, override: trial);
    expect(grid.data, isNot(equals(sketch.sample(request).data)));
    expect(
      grid.data,
      NoiseSketch(source.write(path, trial), atlas, 235).sample(request).data,
    );
    expect(doc, source.read(path));
    expect(settingPointer(['composite', 0, 'a/b~c']), '/composite/0/a~1b~0c');
  });
  test(
    'numeric presets and slider endpoints conform to the bundled schema',
    () {
      int tested = 0;
      for (final type in schemas.types) {
        final root = schemas.root(type);
        for (final entry in (root['properties'] as Json).entries) {
          final s = schemas.resolve(type, entry.value);
          for (final advanced in [false, true]) {
            final control = SettingScale.forField(
              type,
              [],
              entry.key,
              s,
              {},
              advanced: advanced,
            );
            if (control == null) continue;
            tested++;
            for (final n in [
              control.fromSlider(control.low.toDouble()),
              control.fromSlider(control.high.toDouble()),
              ...control.examples.values,
            ]) {
              expect(
                numericIssue(s, n),
                isNull,
                reason: '$type ${entry.key} $n',
              );
            }
          }
        }
      }
      expect(tested, greaterThan(60));
    },
  );
}
