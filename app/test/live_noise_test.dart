import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

class _Worker implements NoiseWorker {
  final requests = <Completer<Float32List>>[];
  int cancelled = 0;
  @override
  void cancel() => cancelled++;
  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
    requests.add(Completer<Float32List>());
    return requests.last.future;
  }
}

class _FieldWorker extends _Worker implements StandaloneNoiseWorker {
  final subsets = <Pack>[];
  final full = <Pack>[];
  @override
  Future<Float32List> sampleField(
    Pack dependencies,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
    subsets.add(dependencies);
    return super.noise(dependencies, seed, grid, report: report);
  }

  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
    full.add(pack);
    return super.noise(pack, seed, grid, report: report);
  }
}

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'sample'
            ..name = 'Sample')
          .build();
  const path = 'generators/terrain.json';
  const a = NoiseRequest(path, size: 2);
  const b = NoiseRequest(path, x: 17, size: 2);
  Future<void> tick() => Future<void>.delayed(Duration.zero);

  test(
    'refinement preserves every value and cancels a superseded field',
    () async {
      final atlas = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
      final data = pack.write(path, {
        'composite': noiseTemplates['Eroded cliffs'],
        'surfaceDetail': .5,
      });
      final sketch = NoiseSketch(data, atlas, 8712);
      const request = NoiseRequest(
        path,
        size: 128,
        span: 183.5,
        x: -754,
        z: -2,
      );
      for (final node in [
        null,
        [0],
        [0, 0],
      ]) {
        final grid = await sketch.refine(request, () => true, solo: node);
        expect(
          grid!.data,
          orderedEquals(sketch.sample(request, solo: node).data),
        );
      }
      var checks = 0;
      expect(await sketch.refine(request, () => ++checks == 1), isNull);
      expect(checks, 2);
    },
  );

  test('tracks nested snippets, expressions and image bytes across unrelated edits', () async {
    final inspector = PackInspector(
      Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
    );
    const layer = 'snippet/generator/warp';
    const style = 'snippet/style/field';
    final source = pack
        .write(path, {
          'composite': [
            {
              'style': {'expression': 'ridge'},
              'fracture': [layer],
            },
          ],
        })
        .write('$layer.json', {'style': style})
        .write('$style.json', {'imageMap': 'field'})
        .write('image-maps/field.json', {'source': 'input'});
    final missing = NoiseInputs(inspector.index(source), path);
    expect(missing.standalone, isNull);
    final expr = source.write('expressions/ridge.json', {'expression': 'x'});
    expect(missing.matches(expr, path), isFalse);
    final draft = expr.write('images/input.png', Uint8List(5));
    expect(
      NoiseInputs(inspector.index(expr), path).matches(draft, path),
      isFalse,
    );
    final inputs = NoiseInputs(inspector.index(draft), path);
    expect(inputs.standalone!.files, hasLength(6));
    for (final file in [
      path,
      '$layer.json',
      '$style.json',
      'expressions/ridge.json',
      'image-maps/field.json',
      'images/input.png',
    ]) {
      expect(inputs.standalone!.files[file], same(draft.files[file]));
      expect(
        inputs.matches(draft.write(file, {}), path),
        isFalse,
        reason: file,
      );
    }
    final unrelated = draft.write('biomes/other.json', {'name': 'Other'});
    expect(inputs.matches(unrelated, path), isTrue);
    final worker = _Worker();
    final live = LiveNoise(worker, () {}, delay: Duration.zero);
    live.follow(draft, 8, a, inputs: inputs);
    await tick();
    live.follow(unrelated, 8, a, inputs: inputs);
    await tick();
    expect(worker.requests, hasLength(1));
    expect(worker.cancelled, 0);
    worker.requests.single.complete(Float32List(4));
    await tick();
    expect(live.grid, isNotNull);
    live.dispose();
  });

  test(
    'a field worker never uses stale inputs or trims engine expressions',
    () async {
      final inspector = PackInspector(
        Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
      );
      const expr = 'expressions/height.json';
      const request = NoiseRequest(expr, size: 2);
      final source = pack.write(expr, {'expression': 'sin(x)'});
      final worker = _FieldWorker();
      final live = LiveNoise(worker, () {}, delay: Duration.zero);
      addTearDown(live.dispose);
      final original = NoiseInputs(inspector.index(source), expr);
      live.follow(source, 1, request, inputs: original);
      await tick();
      expect(worker.subsets.single.files.keys, [expr]);
      final updated = source.write(expr, {'expression': 'cos(x)'});
      live.follow(updated, 1, request, inputs: original);
      await tick();
      expect(worker.full.single, same(updated));
      expect(worker.cancelled, 1);
      worker.requests.first.complete(Float32List(4));
      await tick();
      expect(live.grid, isNull);
      for (final row in [
        {
          'variables': [
            {'engineValue': 'HEIGHT'},
          ],
        },
        {
          'functions': [
            {'engineStreamValue': 'HEIGHT'},
          ],
        },
        {'variables': 'invalid'},
      ]) {
        final dynamicField = source.write(expr, {
          'expression': 'height',
          ...row,
        });
        final inputs = NoiseInputs(inspector.index(dynamicField), expr);
        expect(inputs.standalone, isNull);
        expect(inputs.matches(dynamicField.write(path, {}), expr), isFalse);
        live.follow(dynamicField, 1, request, inputs: inputs);
        await tick();
        expect(worker.full.last, same(dynamicField));
      }
      expect(worker.subsets, hasLength(1));
      worker.requests.last.complete(Float32List(4));
      await tick();
      expect(live.grid, isNotNull);
    },
  );

  test(
    'coalesces edits, discards stale results and reuses the settled field',
    () async {
      final worker = _Worker();
      var updates = 0;
      final live = LiveNoise(worker, () => updates++, delay: Duration.zero);
      live.follow(pack, 8, a);
      live.follow(pack, 9, a);
      await tick();
      expect(worker.requests, hasLength(1));
      live.follow(pack, 9, b);
      expect(worker.cancelled, 1);
      await tick();
      worker.requests.last.complete(Float32List.fromList([1, 2, 3, 4]));
      await tick();
      worker.requests.first.completeError(const FormatException('old result'));
      await tick();
      expect(live.grid!.stats.mean, 2.5);
      expect(live.error, isNull);
      expect(live.pending, isFalse);
      live.follow(pack, 9, const NoiseRequest(path, x: 17, size: 2));
      await tick();
      expect(worker.requests, hasLength(2));
      expect(updates, 1);
      live.follow(pack.write(path, {'seed': 1}), 9, b);
      await tick();
      expect(worker.requests, hasLength(3));
      live.dispose();
      worker.requests.last.complete(Float32List(4));
      await tick();
      expect(updates, 1);
    },
  );

  test(
    'one window can close while another detects invalid data and recovers',
    () async {
      final worker = _Worker(), other = _Worker();
      final live = LiveNoise(worker, () {}, delay: Duration.zero);
      final window = LiveNoise(
        other,
        () => fail('closed'),
        delay: Duration.zero,
      );
      live.follow(pack, 1, a);
      window.follow(pack, 2, b);
      window.dispose();
      await tick();
      expect(other.requests, isEmpty);
      expect(worker.cancelled, 0);
      worker.requests.single.complete(Float32List(3));
      await tick();
      expect(live.error, contains('Incomplete'));
      expect(live.pending, isFalse);
      live.follow(pack, 1, b);
      await tick();
      worker.requests.last.complete(Float32List(4));
      await tick();
      expect(live.error, isNull);
      expect(live.grid!.max, 0);
      live.dispose();
    },
  );
}
