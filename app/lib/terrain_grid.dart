import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'expression.dart';
import 'host.dart';
import 'materials.dart';
import 'noise.dart';
import 'pack.dart';
import 'sketch.dart';
import 'water.dart';
import 'water_sketch.dart';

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
});

Future<TerrainGrid> sampleTerrainGrid(
  Pack pack,
  int seed,
  MapRequest request,
  WorldHeight bounds,
  Json dimension,
  bool Function() active, {
  NoiseAtlas? noise,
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
  final surface = Uint16List(n * n);
  final regions = Uint16List(n * n);
  final courses = List<WaterColumn?>.filled(width * width, null);
  final sea = bounds.sea - bounds.floor, top = bounds.span - 1;
  // Keep expensive generator fields at four-block spacing. Sample surface
  // water at every block so one-block streams survive terrain smoothing.
  final hydrology = objectOrEmpty(dimension['hydrology']);
  final stride =
      request.scale <= 16 &&
          hydrology['enabled'] == true &&
          numberOr(hydrology['density'], 1) > 0
      ? 1
      : 4;
  late WorldMap map;
  // All subtiles belong to this immutable revision. Reuse the same palette
  // and decorator objects for a channel that crosses a tile boundary.
  final cache = <String, Json>{pack.dimension: dimension};
  for (int v = 0; v < width; v += n * stride) {
    for (int u = 0; u < width; u += n * stride) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
      map = sketch(
        pack,
        MapRequest('BIOME', size: n, scale: request.scale * stride),
        seed,
        sampleCache: cache,
        sampleOrigin: (x: x0 + u * request.scale, z: z0 + v * request.scale),
        sampleRegion: (index, region) {
          final x = u + index % n * stride, z = v + index ~/ n * stride;
          if ((x | z) & 3 == 0) regions[(z >> 2) * n + (x >> 2)] = region;
        },
        sample: (index, biome, altitude, course) {
          final x = u + index % n * stride, z = v + index ~/ n * stride;
          if (course != null) courses[z * width + x] = course;
          if ((x | z) & 3 != 0) return;
          final i = (z >> 2) * n + (x >> 2);
          surface[i] = biome;
          elevation[i] = sea + altitude;
        },
      );
    }
  }
  final docs = <int, Json>{};
  final samplers = <String, Sample>{};
  final shapes = <int, List<(Sample, num, num)>>{};
  final noiseSketch = noise == null ? null : NoiseSketch(pack, noise, seed);
  for (final id in surface.toSet()) {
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
  for (int i = 0; i < surface.length; i++) {
    if (i % 2048 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    final fields = shapes[surface[i]]!;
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

  bool hasBasins = false;
  final water = Int32List(width * width)
    ..fillRange(0, width * width, sea.clamp(0, top));
  final heights = Int32List(width * width);
  for (int i = 0; i < heights.length; i++) {
    if (i % 32768 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    final base = baseHeight(i % width, i ~/ width);
    final course = courses[i];
    if (course == null) {
      heights[i] = base;
      continue;
    }
    if (course.feature == 3 || course.feature == 4) hasBasins = true;
    final level = water[i] = math.max(sea, base - course.inset).clamp(1, top);
    heights[i] = math.min(base, level - course.depth).clamp(0, top);
  }
  if (hasBasins) await levelBasins(courses, water, heights, active);
  if (stride == 1 && courses.any((c) => c != null)) {
    await sketchBanks(
      courses,
      water,
      heights,
      hydrology,
      active,
      scale: request.scale,
      paint: paintBank,
      shorePlants: shorePlants,
    );
  }
  return (
    surface: surface,
    regions: regions,
    docs: docs,
    subjects: map.subjects,
    heights: heights,
    water: water,
    courses: courses,
  );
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

/// The field has one sample per pixel and shares its floor and origin with
/// the block renderer. Avoid constructing the caves or decorating the world.
Future<WorldMap> estimateHeightMap(
  Pack pack,
  int seed,
  MapRequest request,
  bool Function() active, {
  NoiseAtlas? noise,
}) async {
  final dimension = pack.read(pack.dimension);
  final bounds = WorldHeight.read(dimension, pack);
  if (bounds.boundsIssue case final issue?) throw FormatException(issue);
  final grid = await sampleTerrainGrid(
    pack,
    seed,
    request,
    bounds,
    dimension,
    active,
    noise: noise,
  );
  final n = request.size;
  final pixels = im.Image(width: n, height: n);
  final labels = ByteData(n * n * 2);
  final levels = Int16List(n * n);
  final colors = [
    for (int i = 0; i < bounds.span; i++)
      _heightColor(bounds.floor + i, bounds),
  ];
  final h = grid.heights;
  final gain = .6 / request.scale;
  for (int z = 0; z < n; z++) {
    if (z % 32 == 0) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
    }
    for (int x = 0; x < n; x++) {
      final i = z * n + x;
      final loc = (z >> 2) * (n ~/ 4) + (x >> 2);
      final biome = grid.surface[loc], region = grid.regions[loc];
      labels.setInt16(i * 2, biome);
      levels[i] = bounds.floor + h[i];
      final color = colors[h[i]];
      var light = 1.0;
      if (request.shading) {
        final dx = (h[x == n - 1 ? i : i + 1] - h[x == 0 ? i : i - 1]) * gain;
        final dz = (h[z == n - 1 ? i : i + n] - h[z == 0 ? i : i - n]) * gain;
        light = ((dx + dz + 1.5) / (1.5 * math.sqrt(1 + dx * dx + dz * dz)))
            .clamp(.55, 1.25);
      }
      if (request.borders &&
          (x > 0 && x % 4 == 0 && grid.regions[loc - 1] != region ||
              z > 0 && z % 4 == 0 && grid.regions[loc - n ~/ 4] != region)) {
        light *= .38;
      }
      if (request.highlight != null &&
          grid.subjects[biome]?.path != request.highlight &&
          grid.subjects[region]?.path != request.highlight) {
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
    grid.subjects,
    heights: levels,
    exact: false,
  );
}
