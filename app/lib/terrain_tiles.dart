part of 'terrain_grid.dart';

/// Store only what the map can inspect. A full terrain grid would also keep
/// the per-column decorator lists, bank profiles and falls alive after 3D.
class _TerrainTile {
  final Uint16List surface, regions;
  final Map<int, MapSubject> subjects;
  final Int32List heights, water;
  final Uint8List features;
  final WaterMaterials? waterMaterials;

  _TerrainTile(TerrainGrid grid)
    : surface = grid.surface,
      regions = grid.regions,
      subjects = grid.subjects,
      heights = grid.heights,
      water = grid.falls.isEmpty ? grid.water : Int32List.fromList(grid.water),
      features = Uint8List(grid.courses.length),
      waterMaterials = grid.waterMaterials {
    for (int i = 0; i < features.length; i++) {
      features[i] = grid.courses[i]?.feature ?? 0;
    }
    grid.falls.forEach((i, fall) {
      features[i] = fall.feature;
      water[i] = fall.top;
    });
  }

  _TerrainTile._window(int size, this.subjects, this.waterMaterials)
    : surface = Uint16List(size),
      regions = Uint16List(size),
      heights = Int32List(size),
      water = Int32List(size),
      features = Uint8List(size);
}

// A viewport up to one MCA wide can touch four regions. Tokens let old
// project snapshots and their image archives be collected after an edit.
final _tileTokens = Expando<Object>();
typedef _TileKey = (Object, int, NoiseAtlas?, int, int);
final _tiles = <_TileKey, _TerrainTile>{};

_TileKey _tileKey(Pack pack, int seed, NoiseAtlas? noise, int x, int z) =>
    (_tileTokens[pack] ??= Object(), seed, noise, x, z);

void _remember(_TileKey key, _TerrainTile value) {
  _tiles.remove(key);
  _tiles[key] = value;
  if (_tiles.length > 4) _tiles.remove(_tiles.keys.first);
}

/// A cropped basin has a different low point. Resolve each complete MCA
/// once, then look up the same block the hover readout and 3D volume use.
Future<_TerrainTile> _mapTile(
  Pack pack,
  int seed,
  MapRequest request,
  WorldHeight bounds,
  Json dimension,
  bool Function() active,
  NoiseAtlas? noise,
) async {
  final n = request.size, scale = request.scale;
  if (n < 4 ||
      n % 4 != 0 ||
      scale > 1 ||
      n * scale > 512 ||
      objectOrEmpty(dimension['hydrology'])['enabled'] != true) {
    return _TerrainTile(
      await sampleTerrainGrid(
        pack,
        seed,
        request,
        bounds,
        dimension,
        active,
        noise: noise,
      ),
    );
  }
  Int32List axis(int center) => Int32List.fromList([
    for (int i = 0; i < n; i++) (center + (i - n / 2) * scale).floor(),
  ]);
  final xs = axis(request.x), zs = axis(request.z);
  final palette = <String, int>{};
  late final indices = request.layer == 'RIVER' ? ByteData(n * n * 2) : null;
  _TerrainTile? window;
  for (int z0 = 0; z0 < n;) {
    final rz = zs[z0] >> 9;
    int z1 = z0 + 1;
    while (z1 < n && zs[z1] >> 9 == rz) {
      z1++;
    }
    for (int x0 = 0; x0 < n;) {
      final rx = xs[x0] >> 9;
      int x1 = x0 + 1;
      while (x1 < n && xs[x1] >> 9 == rx) {
        x1++;
      }
      final key = _tileKey(pack, seed, noise, rx, rz);
      final tile =
          _tiles.remove(key) ??
          _TerrainTile(
            await sampleTerrainGrid(
              pack,
              seed,
              MapRequest(
                'RIVER',
                x: rx * 512 + 256,
                z: rz * 512 + 256,
                size: 512,
                scale: 1,
              ),
              bounds,
              dimension,
              active,
              noise: noise,
            ),
          );
      if (!active()) throw const FormatException('Estimate cancelled');
      _remember(key, tile);
      if (n == 512 && scale == 1 && x1 == n && z1 == n && x0 == 0 && z0 == 0) {
        return tile;
      }
      window ??= _TerrainTile._window(
        n * n,
        tile.subjects,
        indices == null ? null : WaterMaterials(indices, []),
      );
      final source = tile.waterMaterials;
      final ids = [
        0,
        if (indices != null && source != null)
          for (final block in source.palette)
            palette.putIfAbsent(block, () => palette.length + 1),
      ];
      for (int z = z0; z < z1; z++) {
        final row = (zs[z] & 511) * 512;
        for (int x = x0; x < x1; x++) {
          final i = z * n + x, j = row + (xs[x] & 511);
          window.surface[i] = tile.surface[j];
          window.regions[i] = tile.regions[j];
          window.heights[i] = tile.heights[j];
          window.water[i] = tile.water[j];
          window.features[i] = tile.features[j];
          if (indices != null && source != null) {
            indices.setUint16(2 * i, ids[source.indices.getUint16(2 * j)]);
          }
        }
      }
      x0 = x1;
    }
    z0 = z1;
  }
  window!.waterMaterials?.palette.addAll(palette.keys);
  return window;
}
