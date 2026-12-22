import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/placement.dart';
import 'package:iris_studio/preview_map.dart';
import 'package:iris_studio/sketch.dart';
import 'package:test/test.dart';

void main() {
  final blank =
      (Creation(Foundation.blank)
            ..name = 'Crossing'
            ..key = 'crossing')
          .build()
          .write('structures/bridge.json', {});
  const grid = MapRequest(
    'BIOME',
    water: false,
    structure: 'bridge',
    size: 128,
    scale: 8,
  );
  final placement = <String, dynamic>{
    'structures': ['bridge'],
    'placementId': 'river',
    'spacing': 16,
    'separation': 6,
  };
  WorldMap map({
    Map<String, dynamic> change = const {},
    int seed = 32,
    MapRequest request = grid,
    String? owner,
  }) {
    final file = owner ?? blank.dimension;
    final source = blank.write(file, {
      ...blank.read(file),
      'structures': [
        {...placement, ...change},
      ],
    });
    return sketch(source, request, seed);
  }

  test(
    'spread uses world cells, stable across negative coordinates, zoom and pan',
    () {
      final base = map();
      expect(base.exact, isFalse);
      expect(base.starts, hasLength(16));
      for (final c in base.starts) {
        expect(c.x % 16, lessThan(10));
        expect(c.z % 16, lessThan(10));
        expect(base.nearest(base.startX(c), base.startZ(c)), c);
      }
      final window = map(
        request: const MapRequest(
          'BIOME',
          water: false,
          structure: 'bridge',
          size: 128,
          scale: 4,
          x: -256,
          z: -256,
        ),
      );
      expect(
        window.starts,
        unorderedEquals(base.within(const MapBounds(0, 0, 64, 64))),
      );
      expect(map(seed: 31).starts, isNot(equals(base.starts)));
      expect(
        map(change: {'placementId': 'ford'}).starts,
        isNot(equals(base.starts)),
      );
      expect(map(change: {'salt': 13}).starts, isNot(equals(base.starts)));
      expect(map(owner: 'regions/starter.json').starts, base.starts);
      expect(
        map(
          change: {
            'structures': ['ford'],
          },
        ).starts,
        isEmpty,
      );
      expect(map().starts, base.starts);
    },
  );
  test(
    'density, rings and per-structure selection use the same bounded map',
    () {
      expect(
        map(change: {'distribution': 'DENSITY', 'density': 0}).starts,
        isEmpty,
      );
      expect(
        map(change: {'distribution': 'DENSITY', 'density': 1}).starts,
        hasLength(4096),
      );
      final rings = map(
        change: {
          'distribution': 'CONCENTRIC_RINGS',
          'ringDistance': 12,
          'ringCount': 6,
          'ringSpread': 3,
        },
      );
      expect(rings.starts, hasLength(6));
      for (final c in rings.starts) {
        final d = c.x * c.x + c.z * c.z;
        expect(d, anyOf(closeTo(144, 18), closeTo(576, 35)));
      }
      expect(
        rings.placementImage(rings.starts.first),
        isNot(equals(rings.placementImage())),
      );
    },
  );
  test('paired map requests and responses validate filter, extent and unique start chunks', () {
    final options = PreviewMap.options(grid);
    expect(PreviewMap.request(blank, options).matches(grid), isTrue);
    for (final change in [
      {'structure': 'missing'},
      {'layer': 'RIVER'},
      {'scale': 40},
    ]) {
      expect(
        () => PreviewMap.request(blank, {...options, ...change}),
        throwsFormatException,
      );
    }
    final result = map(), encoded = PreviewMap.encode(result, 32);
    expect(PreviewMap.decode(encoded, grid, 32).starts, result.starts);
    for (final invalid in [
      null,
      [
        [32, 0],
      ],
      [
        [0, -33],
      ],
      [
        [1, 2],
        [1, 2],
      ],
      [
        [1.5, 2],
      ],
    ]) {
      expect(
        () => PreviewMap.decode({...encoded, 'starts': invalid}, grid, 32),
        throwsFormatException,
      );
    }
  });
}
