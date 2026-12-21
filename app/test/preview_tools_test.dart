import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/caves.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/preview_link.dart';
import 'package:iris_studio/preview_tools.dart';
import 'package:test/test.dart';

void main() {
  final source = Pack('valley', {
    for (final path in [
      'dimensions/valley.json',
      'generators/valley.json',
      'expressions/island.json',
      'image-maps/coast.json',
      'caves/halls.json',
      'procedural/tree.json',
      'objects/arch.iob',
      'structures/city.json',
      'objects/notes.json',
    ])
      path: encodeDocument({'seed': 42}),
  });
  const noise = NoiseTool(
    -123,
    NoiseRequest('generators/valley.json', x: -175, z: 65, span: 4.25, size: 2),
  );
  const cave = CaveTool(
    -123,
    CavePosition('caves/halls.json', x: -12, y: 200, z: 4, offset: -47),
  );
  const tree = ModelTool('procedural/tree.json', -452);
  const fixed = ModelTool('objects/arch.iob', null);
  const layout = AssemblyTool(-40, 'structures/city.json', -81);

  test('desktop only accepts supported, bounded controls for its snapshot', () {
    for (final tool in <PreviewTool>[
      noise,
      cave,
      tree,
      fixed,
      layout,
      const NoiseTool(0, NoiseRequest('expressions/island.json')),
      const NoiseTool(0, NoiseRequest('image-maps/coast.json')),
      const CaveTool(11, CavePosition(null)),
    ]) {
      final data = Map.fromEntries(tool.options.entries.toList().reversed);
      expect(PreviewTool.parse(source, data).matches(tool.options), isTrue);
    }
    for (final data in [
      {...noise.options, 'x': -30000001},
      {...noise.options, 'z': 1.75},
      {...noise.options, 'span': double.nan},
      {...noise.options, 'size': 481},
      {...noise.options, 'size': 0},
      {...noise.options, 'seed': 9007199254740992},
      {...noise.options, 'tool': 'export'},
      {...noise.options, 'path': 'objects/arch.iob'},
      {...noise.options, 'path': 'generators/missing.json'},
      {...noise.options, 'path': '../generators/valley.json'},
      {...tree.options, 'block': 'sand'},
      {...tree.options, 'path': 'dimensions/valley.json'},
      {...fixed.options, 'path': 'objects/notes.json'},
      {...fixed.options, 'seed': -123},
      {...layout.options, 'layout': '-81'},
      {...cave.options, 'path': null},
      {...cave.options, 'y': 30000001},
      {...cave.options}..remove('offset'),
    ]) {
      expect(
        () => PreviewTool.parse(source, data),
        throwsFormatException,
        reason: '$data',
      );
    }
  });

  test('a variation seed only changes the temporary recipe', () {
    final snapshot = tree.snapshot(source);
    expect(tree.key, 'procedural/tree');
    expect(fixed.key, 'arch');
    expect(snapshot.read(tree.path)['seed'], -452);
    expect(source.read(tree.path)['seed'], 42);
    expect(snapshot.files[fixed.path], same(source.files[fixed.path]));
    expect(fixed.snapshot(source), same(source));
  });

  test('noise preserves signed and non-finite samples in network order', () {
    final values = Float32List.fromList([-2, 0.5, double.infinity, double.nan]);
    final data = noise.encode(values);
    expect(base64Decode(data['samples']).take(4), [0xc0, 0, 0, 0]);
    final result = noise.decode(data);
    expect(result.take(3), values.take(3));
    expect(result.last.isNaN, isTrue);
    expect(() => noise.decode({'samples': 'AA=='}), throwsFormatException);
  });

  test(
    'caves preserve clamped height, derived seed, biome labels and density',
    () {
      for (final detailed in [false, true]) {
        final cube = CaveVolume(
          -44,
          30,
          -28,
          '-8123456789012345678',
          ['', 'fungal'],
          exact: true,
          density: detailed ? Float32List(CaveVolume.total) : null,
        );
        cube.cells.last = CaveCell.lava.index;
        cube.labels.last = 1;
        cube.density?.last = -.625;
        final data = cave.encode(cube);
        final decoded = cave.decode(data);
        expect(decoded.y, 30);
        expect(decoded.exact, isTrue);
        expect(decoded.seed, cube.seed);
        expect(decoded.cells.last, CaveCell.lava.index);
        expect(decoded.biomes[decoded.labels.last], 'fungal');
        expect(decoded.density?.last, detailed ? -.625 : null);
        expect(
          () => cave.decode({...data, 'biomes': []}),
          throwsFormatException,
        );
        expect(
          () => cave.decode({
            ...data,
            'origin': [1, 30, -28],
          }),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'variants preserve order, signed coordinates, states and empty variants',
    () {
      final model = Model()
        ..voxels.addAll([
          (x: -7, y: 1, z: 4, block: 'oak_log[axis=x]'),
          (x: 5, y: 2, z: -8, block: 'oak_leaves[waterlogged=true]'),
        ]);
      final data = tree.encode([model, Model(), model]);
      final variants = tree.decode(data);
      expect(variants.first.voxels, model.voxels);
      expect(variants[1].voxels, isEmpty);
      expect(variants.last.voxels, model.voxels);
      expect(data['palette'], hasLength(2));
      expect(
        () => tree.decode({
          ...data,
          'counts': [-1, 5],
        }),
        throwsFormatException,
      );
      expect(
        () => tree.decode({...data, 'palette': []}),
        throwsFormatException,
      );
      expect(() => layout.decode({'replay': {}}), throwsFormatException);
    },
  );

  test(
    'tools require a capable link, matching response and live revision',
    () async {
      var capable = false, sends = 0, mismatch = true;
      final started = Completer<void>(), finish = Completer<void>();
      Future<PreviewLink> connect() => PreviewLink.connect(
        'IRP1.41555.${'a' * 43}',
        source,
        (uri, {body, bearer}) async {
          final data = jsonDecode(body!) as Map;
          if (data.containsKey('project')) {
            return (
              200,
              jsonEncode({
                'token': 'b' * 43,
                'expires': DateTime.now()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
                'tools': capable,
              }),
            );
          }
          if (data.containsKey('stop')) return (200, '{}');
          expect(bearer, 'b' * 43);
          sends++;
          if (sends == 2) {
            started.complete();
            await finish.future;
          }
          return (
            200,
            jsonEncode({
              'request': {...data, if (mismatch) 'seed': 44},
              'result': noise.encode(Float32List(4)),
            }),
          );
        },
      );
      final old = await connect();
      await expectLater(old.sample(source, noise), throwsFormatException);
      await old.close();
      capable = true;
      final link = await connect();
      await expectLater(
        link.sample(tree.snapshot(source), noise),
        throwsFormatException,
      );
      expect(sends, 0);
      await expectLater(link.sample(source, noise), throwsFormatException);
      mismatch = false;
      final pending = link.sample(source, noise);
      await started.future;
      final latest = link.sample(source, noise);
      finish.complete();
      await expectLater(pending, throwsA(isA<PreviewCancelled>()));
      expect(await latest, hasLength(4));
      await link.close();
      await expectLater(link.sample(source, noise), throwsFormatException);
      expect(sends, 3);
    },
  );
}
