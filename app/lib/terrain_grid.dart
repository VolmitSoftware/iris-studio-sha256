import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'cave_water.dart';
import 'expression.dart';
import 'host.dart';
import 'materials.dart';
import 'noise.dart';
import 'pack.dart';
import 'sketch.dart';
import 'water.dart';
import 'water_sketch.dart';

part 'terrain_tiles.dart';

typedef _FallingColumn = ({int top, int base, int feature});

/// The terrain map and the 3D preview use identical generator coordinates,
/// biome blending, channel beds and pond levels. Heights are floor-relative
/// here and converted to world Y at the boundary of each renderer.
typedef TerrainGrid = ({
  Uint16List surface,
  Uint16List regions,
  Map<int, Json> docs,
  Map<int, MapSubject> subjects,
  Int32List heights,
  Int32List water,
  List<WaterColumn?> courses,
  WaterMaterials? waterMaterials,
  Map<int, _FallingColumn> falls,
});

// Weighted palettes must make the same choice at a block on the map and
// in 3D, independent of how many decorators or layers were sampled first.
WaterMaterials _waterMaterials(
  Pack pack,
  Json hydro,
  List<WaterColumn?> courses,
  MapRequest request,
  int seed,
  Map<int, WaterFall> drops,
  Map<int, _FallingColumn> falls,
) {
  final width = request.size, scale = request.scale;
  final left = request.x - width * scale / 2;
  final top = request.z - width * scale / 2;
  final palette = <String, int>{};
  int encode(String key) => palette.putIfAbsent(key, () => palette.length + 1);
  final profiles = <String, List<(int, int)>>{};
  for (final profile in waterRows(hydro, 'fluids')) {
    final rows = resolveMaterial(pack, profile['palette'])?['palette'];
    if (rows is! List) continue;
    final choices = <(int, int)>[];
    var total = 0;
    for (final item in rows) {
      final block = resolveMaterial(pack, item);
      if (block == null || block['block'] is! String) continue;
      final key = resolveBlock(pack, blockWithState(block)).key;
      total += weightOf(block);
      choices.add((total, encode(key)));
    }
    if (choices.isNotEmpty) profiles['${profile["name"] ?? "water"}'] = choices;
  }
  int material(int i, String fluid) {
    final choices = profiles[fluid];
    if (choices == null) return encode('minecraft:water');
    if (choices.length == 1) return choices.first.$2;
    final hash =
        seed ^
        ((left + (i % width) * scale).floor() * 73856093) ^
        ((top + (i ~/ width) * scale).floor() * 19349663);
    final roll = (hash & 0x7fffffff) % choices.last.$1;
    return choices.firstWhere((e) => roll < e.$1).$2;
  }

  final ids = ByteData(courses.length * 2);
  for (int i = 0; i < courses.length; i++) {
    final c = courses[i];
    if (c == null) continue;
    final base = material(i, c.fluid);
    final drop = drops[i];
    if (drop == null) {
      ids.setUint16(i * 2, base);
    } else {
      final column = falls[i]!;
      falls[i] = (top: column.top, base: base, feature: column.feature);
      ids.setUint16(i * 2, material(drop.source, drop.fluid));
    }
  }
  return WaterMaterials(ids, palette.keys.toList());
}

Future<TerrainGrid> sampleTerrainGrid(
  Pack pack,
  int seed,
  MapRequest request,
  WorldHeight bounds,
  Json dimension,
  bool Function() active, {
  NoiseAtlas? noise,
  bool includeMaterials = false,
  void Function(int index, Json palette, int depth)? paintBank,
  void Function(int index, List decorators)? shorePlants,
}) async {
  final width = request.size;
  if (width < 4 || width % 4 != 0) {
    throw ArgumentError.value(width, 'size', 'Use a multiple of four');
  }
  final n = width ~/ 4;
  final x0 = request.x - request.scale * width / 2;
  final z0 = request.z - request.scale * width / 2;
  final elevation = Float32List(n * n);
  final anchors = Uint16List(n * n);
  final regionAnchors = Uint16List(n * n);
  final courses = List<WaterColumn?>.filled(width * width, null);
  final sea = bounds.sea - bounds.floor, top = bounds.span - 1;
  final hydrology = objectOrEmpty(dimension['hydrology']);
  final inland =
      request.scale <= 16 &&
      hydrology['enabled'] == true &&
      numberOr(hydrology['density'], 1) > 0;
  // Only sample generators every four blocks. Resolve water and shore
  // assignments at block resolution once the blended land heights are known.
  final cache = <String, Json>{pack.dimension: dimension};
  await Future<void>.delayed(Duration.zero);
  if (!active()) throw const FormatException('Estimate cancelled');
  final map = sketch(
    pack,
    MapRequest('BIOME', size: n, scale: request.scale * 4, water: false),
    seed,
    sampleCache: cache,
    sampleOrigin: (x: x0, z: z0),
    sampleRegion: (i, region) => regionAnchors[i] = region,
    sample: (i, biome, altitude, _) {
      anchors[i] = biome;
      elevation[i] = sea + altitude;
    },
  );
  final docs = <int, Json>{};
  final samplers = <String, Sample>{};
  final shapes = <int, List<(Sample, num, num)>>{};
  final noiseSketch = noise == null ? null : NoiseSketch(pack, noise, seed);
  for (final id in anchors.toSet()) {
    final path = map.subjects[id]!.path;
    final doc = docs[id] = cache[path] ?? {};
    final fields = shapes[id] = [];
    if (noiseSketch == null) continue;
    for (final raw in layersFor(doc, 'generators')) {
      final g = resolveMaterial(pack, raw);
      if (g == null) continue;
      final file = 'generators/${g["generator"]}.json';
      if (!pack.files.containsKey(file)) continue;
      try {
        final sample = samplers.putIfAbsent(
          file,
          () => noiseSketch.sampler(file),
        );
        final low = numberOr(g['min'], 0);
        fields.add((sample, low, numberOr(g['max'], 48) - low));
      } on FormatException {
        // Engine-only styles retain the biome's range estimate.
      }
    }
  }
  for (int i = 0; i < anchors.length; i++) {
    if (i % 2048 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    final fields = shapes[anchors[i]]!;
    if (fields.isEmpty) continue;
    final x = x0 + (i % n) * 4 * request.scale,
        z = z0 + (i ~/ n) * 4 * request.scale;
    double height = 0;
    for (final (sample, min, range) in fields) {
      height += min + range * sample(x, z);
    }
    if (!height.isFinite) continue;
    elevation[i] = sea + height;
  }
  // Neighbouring biomes often use very different generator ranges. Feather
  // the estimates across these boundaries before interpolating block heights.
  // Keep the smoothing radius in world blocks, independent of the camera.
  final radius = (4 / request.scale).round().clamp(0, 16);
  final weight = (radius + 1) * (radius + 1);
  void blend(Float32List src, Float32List dst, int stride) {
    for (int i = 0; i < src.length; i++) {
      final k = (i ~/ stride) % n;
      double sum = 0;
      for (int offset = -radius; offset <= radius; offset++) {
        sum +=
            src[i + offset.clamp(-k, n - 1 - k) * stride] *
            (radius + 1 - offset.abs());
      }
      dst[i] = sum / weight;
    }
  }

  if (radius > 0) {
    final row = Float32List(n * n);
    blend(elevation, row, 1);
    blend(row, elevation, n);
  }
  int baseHeight(int u, int v) {
    final i = (v >> 2) * n + (u >> 2);
    final right = u >= width - 4 ? 0 : 1, down = v >= width - 4 ? 0 : n;
    final a = (u & 3) * .25, b = (v & 3) * .25;
    return ((elevation[i] * (1 - a) + elevation[i + right] * a) * (1 - b) +
            (elevation[i + down] * (1 - a) + elevation[i + down + right] * a) *
                b)
        .round()
        .clamp(0, top);
  }

  final heights = Int32List(width * width);
  final surface = Uint16List(heights.length),
      regions = Uint16List(heights.length);
  // A single surface biome needs no second assignment pass on dry maps.
  final resolveSurface =
      inland ||
      map.subjects.values
              .where((subject) => subject.path.startsWith('biomes/'))
              .take(2)
              .length >
          1;
  for (int i = 0; i < heights.length; i++) {
    if (i % 32768 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    final x = i % width, z = i ~/ width;
    heights[i] = baseHeight(x, z);
    if (!resolveSurface) {
      final loc = (z >> 2) * n + (x >> 2);
      surface[i] = anchors[loc];
      regions[i] = regionAnchors[loc];
    }
  }
  if (resolveSurface) {
    // Iris widens beaches using the local rise over a three-block run.
    final run = (3 / request.scale).round().clamp(1, width - 1);
    double slope(int i) {
      final x = i % width, z = i ~/ width;
      final left = math.min(x, run), right = math.min(width - 1 - x, run);
      final up = math.min(z, run), down = math.min(width - 1 - z, run);
      final dx = (heights[i + right] - heights[i - left]) / (left + right);
      final dz =
          (heights[i + width * down] - heights[i - width * up]) / (up + down);
      return math.sqrt(dx * dx + dz * dz) / request.scale;
    }

    for (int v = 0; v < width; v += n) {
      for (int u = 0; u < width; u += n) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) throw const FormatException('Estimate cancelled');
        int pixel(int i) => (v + i ~/ n) * width + u + i % n;
        sketch(
          pack,
          MapRequest('BIOME', size: n, scale: request.scale, water: inland),
          seed,
          sampleCache: cache,
          sampleOrigin: (x: x0 + u * request.scale, z: z0 + v * request.scale),
          groundOffset: (i) => heights[pixel(i)] - sea,
          groundSlope: (i) => slope(pixel(i)),
          sampleRegion: (i, region) => regions[pixel(i)] = region,
          sample: (i, biome, altitude, course) {
            final k = pixel(i);
            surface[k] = biome;
            courses[k] = course;
          },
        );
      }
    }
  }
  bool hasBasins = false;
  final water = Int32List(width * width)
    ..fillRange(0, width * width, sea.clamp(0, top));
  for (int i = 0; i < heights.length; i++) {
    final base = heights[i];
    final course = courses[i];
    if (course == null) continue;
    if (course.feature == 3 || course.feature == 4) hasBasins = true;
    final level = water[i] = math.max(sea, base - course.inset).clamp(1, top);
    heights[i] = math.min(base, level - course.depth).clamp(0, top);
  }
  if (hasBasins) await levelBasins(courses, water, heights, active);
  WaterMaterials? waterMaterials;
  final falls = <int, _FallingColumn>{};
  if (inland && courses.any((c) => c != null)) {
    final materials = request.layer == 'RIVER' || includeMaterials;
    final overlay =
        request.layer == 'BIOME' && request.water && request.display == 'PICKS';
    if (request.scale <= 2 && (materials || overlay)) {
      final drops = !mantleWaterEnabled(dimension)
          ? const <int, WaterFall>{}
          : sketchFalls(courses, water, hydrology, scale: request.scale);
      drops.forEach((i, drop) {
        final level = water[drop.source];
        falls[i] = (
          top: level,
          base: 0,
          feature: dropFeature(
            courses[drop.source]!,
            courses[i]!,
            level - water[i],
          ),
        );
      });
      if (materials) {
        sealWaterEdges(
          courses,
          water,
          heights,
          hydrology,
          seed,
          x0,
          z0,
          scale: request.scale,
        );
        waterMaterials = _waterMaterials(
          pack,
          hydrology,
          courses,
          request,
          seed,
          drops,
          falls,
        );
      }
    }
    final policies = {
      for (final entry in cache.entries)
        if (entry.value['hydrologyPolicy'] case final Json policy)
          entry.key: policy,
    };
    final hasShore = policies.values.any(
      (policy) => numberOr(policy['shoreBiomeWidth'], 0) > 0,
    );
    // Width and biome list inherit independently at the dry bank, not at
    // the nearest river cell. An explicit empty list clears the band.
    final bands = <(int, int), (num, List<int>)>{};
    final ids = {for (final s in map.subjects.values) s.path: s.id};
    (num, List<int>) band(int region, int biome) {
      final scope = <String, dynamic>{
        ...?policies[pack.dimension],
        ...?policies[map.subjects[region]!.path],
        ...?policies[map.subjects[biome]!.path],
      };
      final keys = scope['shoreBiomes'];
      return (
        numberOr(scope['shoreBiomeWidth'], 0),
        [
          if (keys is List)
            for (final key in keys.whereType<String>())
              ?ids['biomes/$key.json'],
        ],
      );
    }

    void assign(int i, double distance) {
      final key = (regions[i], surface[i]);
      final (limit, choices) = bands.putIfAbsent(
        key,
        () => band(key.$1, key.$2),
      );
      if (distance > limit || choices.isEmpty) return;
      // Match the engine's 64-block patches, anchored to world coordinates.
      final x = ((x0 + (i % width) * request.scale) / 64).floor();
      final z = ((z0 + (i ~/ width) * request.scale) / 64).floor();
      final patch = seed ^ (x * 73856093) ^ (z * 19349663);
      surface[i] = choices[patch % choices.length];
    }

    await sketchBanks(
      courses,
      water,
      heights,
      hydrology,
      active,
      scale: request.scale,
      paint: paintBank,
      shorePlants: shorePlants,
      shoreBiome: hasShore ? assign : null,
    );
  }
  if (resolveSurface) {
    for (final id in surface.toSet()) {
      docs[id] ??= cache[map.subjects[id]!.path] ?? {};
    }
  }
  final TerrainGrid grid = (
    surface: surface,
    regions: regions,
    docs: docs,
    subjects: map.subjects,
    heights: heights,
    water: water,
    courses: courses,
    falls: falls,
    waterMaterials: waterMaterials,
  );
  if (includeMaterials &&
      inland &&
      width == 512 &&
      request.scale == 1 &&
      request.x % 512 == 256 &&
      request.z % 512 == 256) {
    _remember(
      _tileKey(pack, seed, noise, request.x >> 9, request.z >> 9),
      _TerrainTile(grid),
    );
  }
  return grid;
}

/// Match MapTileRenderer's default water, lowland, upland, rock and snow bands.
int _heightColor(int y, WorldHeight bounds) {
  int blend(int left, int right, double fraction) {
    final t = fraction.clamp(0.0, 1.0);
    int channel(int shift) {
      final a = (left >> shift) & 255, b = (right >> shift) & 255;
      return (a + (b - a) * t).round();
    }

    return channel(16) << 16 | channel(8) << 8 | channel(0);
  }

  if (y <= bounds.sea) {
    final range = (bounds.sea - bounds.floor).clamp(1, 48);
    return blend(0x14305c, 0x32709a, 1 + (y - bounds.sea) / range);
  }
  final t = (y - bounds.sea) / (bounds.ceiling - bounds.sea).clamp(1, 160);
  if (t < .45) return blend(0x4e804c, 0x978b5c, t / .45);
  if (t < .78) return blend(0x978b5c, 0x7e7770, (t - .45) / .33);
  return blend(0x7e7770, 0xe2e6e8, (t - .78) / .22);
}

bool usesTerrainGrid(Pack pack, MapRequest request) => switch (request.layer) {
  'HEIGHT' || 'BIOME' => request.structure == null,
  'RIVER' =>
    objectOrEmpty(pack.read(pack.dimension)['hydrology'])['enabled'] == true,
  _ => false,
};

/// The field has one sample per pixel and shares its floor and origin with
/// the block renderer. Avoid constructing the caves or decorating the world.
Future<WorldMap> estimateTerrainMap(
  Pack pack,
  int seed,
  MapRequest request,
  bool Function() active, {
  NoiseAtlas? noise,
  CaveWater? pools,
}) async {
  final dimension = pack.read(pack.dimension);
  final bounds = WorldHeight.read(dimension, pack);
  if (bounds.boundsIssue case final issue?) throw FormatException(issue);
  final grid = await _mapTile(
    pack,
    seed,
    request,
    bounds,
    dimension,
    active,
    noise,
  );
  final n = request.size;
  final pixels = im.Image(width: n, height: n);
  final labels = ByteData(n * n * 2);
  final rivers = request.layer == 'RIVER';
  final overlay =
      request.layer == 'BIOME' && request.water && request.display == 'PICKS';
  final underground =
      (rivers || overlay) && pools != null && request.scale <= 16;
  const features = {
    ...waterFeatures,
    10: MapSubject(10, 0x6656c4, 'water/cave_pool', 'Cave pool'),
  };
  final subjects = rivers ? features : grid.subjects;
  var materials = rivers ? grid.waterMaterials : null;
  // A completed 3D volume contributes its own pool history. Keep those
  // additions out of cached surface tiles and other preview windows.
  if (underground && materials != null && pools.columns.isNotEmpty) {
    materials = WaterMaterials(
      ByteData.sublistView(
        Uint8List.fromList(materials.indices.buffer.asUint8List()),
      ),
      [...materials.palette],
    );
  }
  final poolIds = <String, int>{};
  final startX = request.x - n * request.scale / 2;
  final startZ = request.z - n * request.scale / 2;
  final overview = underground && request.scale > 1
      ? pools.overview(startX, startZ, n, request.scale)
      : null;
  final levels = request.layer == 'HEIGHT' ? Int16List(n * n) : null;
  late final colors = [
    for (int i = 0; i < bounds.span; i++)
      _heightColor(bounds.floor + i, bounds),
  ];
  final h = grid.heights;
  // Shade the exposed surface. Relief under a level pond belongs in Height.
  final radius = (2 / request.scale).round().clamp(1, n - 1);
  final gain = .6 / (radius * request.scale);
  int lightY(int index) =>
      levels != null ? h[index] : math.max(h[index], grid.water[index]);
  final palette = resolveMaterial(pack, dimension['fluidPalette'])?['palette'];
  final lava =
      palette is List &&
      palette.isNotEmpty &&
      resolveMaterial(
            pack,
            palette.first,
          )?['block']?.toString().split(':').last ==
          'lava';
  for (int z = 0; z < n; z++) {
    if (z % 32 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    for (int x = 0; x < n; x++) {
      final i = z * n + x;
      final biome = grid.surface[i], region = grid.regions[i];
      int? feature = grid.features[i] == 0 ? null : grid.features[i];
      if (underground && feature == null) {
        final block = overview != null
            ? overview[i]
            : pools.at(
                (request.x + (x - n / 2) * request.scale).floor(),
                (request.z + (z - n / 2) * request.scale).floor(),
              );
        if (block != null) {
          feature = 10;
          if (rivers && request.scale <= 2) {
            final samples = materials ??= WaterMaterials(
              ByteData(n * n * 2),
              [],
            );
            final id = poolIds.putIfAbsent(block, () {
              final found = samples.palette.indexOf(block);
              if (found >= 0) return found + 1;
              samples.palette.add(block);
              return samples.palette.length;
            });
            samples.indices.setUint16(i * 2, id);
          }
        }
      }
      final label = rivers ? feature ?? -1 : biome;
      labels.setInt16(i * 2, label);
      levels?[i] = bounds.floor + h[i];
      final color = switch (request.layer) {
        'HEIGHT' => colors[h[i]],
        'RIVER' when feature != null => subjects[feature]!.color,
        'RIVER' when grid.water[i] > h[i] => lava ? 0x4a3025 : 0x1e344b,
        'RIVER' => 0x1c1f26,
        _ when overlay && feature != null => _overlayWater(
          subjects[biome]!.color,
          features[feature]!.color,
        ),
        _ when overlay && grid.water[i] > h[i] => lava ? 0xb95326 : 0x346899,
        _ => subjects[biome]!.color,
      };
      var light = 1.0;
      if (request.shading) {
        final dx =
            (lightY(i + math.min(radius, n - 1 - x)) -
                lightY(i - math.min(radius, x))) *
            gain;
        final dz =
            (lightY(i + n * math.min(radius, n - 1 - z)) -
                lightY(i - n * math.min(radius, z))) *
            gain;
        light = ((dx + dz + 1.5) / (1.5 * math.sqrt(1 + dx * dx + dz * dz)))
            .clamp(.55, 1.25);
      }
      if (request.borders &&
          (x > 0 && grid.regions[i - 1] != region ||
              z > 0 && grid.regions[i - n] != region)) {
        light *= .38;
      }
      if (request.highlight != null &&
          subjects[label]?.path != request.highlight &&
          (rivers || subjects[region]?.path != request.highlight)) {
        light *= .29;
      }
      int shade(int shift) =>
          (((color >> shift) & 255) * light).round().clamp(0, 255);
      pixels.setPixelRgb(x, z, shade(16), shade(8), shade(0));
    }
  }
  return WorldMap(
    request,
    im.encodePng(pixels, level: 1),
    labels,
    subjects,
    heights: levels,
    waterMaterials: materials,
    exact: false,
  );
}

// Iris keeps 28% of the biome color beneath the hydrology overlay.
int _overlayWater(int base, int feature) {
  int channel(int shift) =>
      ((base >> shift & 255) * .28 + (feature >> shift & 255) * .72).round();
  return channel(16) << 16 | channel(8) << 8 | channel(0);
}
