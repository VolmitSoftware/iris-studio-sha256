import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'host.dart';
import 'pack.dart';
import 'placement.dart';
import 'resources.dart';
import 'terrain_source.dart';
import 'water.dart';
import 'water_sketch.dart';

const waterFeatures = <int, MapSubject>{
  1: MapSubject(1, 0x60a6d6, 'water/stream', 'Stream'),
  2: MapSubject(2, 0x3070be, 'water/river', 'River'),
  3: MapSubject(3, 0x408caa, 'water/pond', 'Pond'),
  4: MapSubject(4, 0x28608c, 'water/lake', 'Lake'),
  5: MapSubject(5, 0x1c48a0, 'water/major_river', 'Major river'),
  6: MapSubject(6, 0x87cce8, 'water/cascade', 'Cascade'),
  7: MapSubject(7, 0xbeecff, 'water/waterfall', 'Waterfall'),
};

/// Offline assignment sketch. Uses the draft's linked regions, weights,
/// biome colours, generator ranges and layer counts. It does not execute Iris.
WorldMap sketch(
  Pack pack,
  MapRequest r,
  int seed, {
  Map<String, Json> overrides = const {},
  void Function(int index, int biome, double altitude, WaterColumn? water)?
  sample,
  void Function(int index, int region)? sampleRegion,
  int Function(int index)? groundOffset,
  double Function(int index)? groundSlope,
  ({double x, double z})? sampleOrigin,
  Map<String, Json>? sampleCache,
}) {
  final n = r.size;
  // A fractional zoom can put a sub-tile's corner between blocks.
  final x0 = sampleOrigin?.x ?? r.x - n * r.scale / 2;
  final z0 = sampleOrigin?.z ?? r.z - n * r.scale / 2;
  final ids = ByteData(n * n * 2);
  late final result = im.Image(width: n, height: n);
  final labels = <int, MapSubject>{};
  final docs = sampleCache ?? <String, Json>{};
  Json read(String path) =>
      overrides[path] ??
      docs.putIfAbsent(path, () {
        if (!pack.files.containsKey(path)) return {};
        try {
          return pack.read(path);
        } on FormatException {
          return {};
        }
      });
  final dimension = read(pack.dimension);
  final records = <String, int>{};
  int record(String path) => records.putIfAbsent(path, () {
    final obj = read(path);
    final id = records.length;
    int h = 0;
    for (final c in path.codeUnits) {
      h = (h * 31 + c) & 0xffffff;
    }
    final fallback = [
      0x7c9b4a,
      0x53985b,
      0xc5ac61,
      0x375c9b,
      0xb29050,
      0x9886b6,
      0x51a6a7,
      0xd58766,
      0xb4ce8a,
    ];
    final color =
        int.tryParse('${obj['color']}'.replaceAll('#', ''), radix: 16) ??
        fallback[h % fallback.length];
    labels[id] = MapSubject(
      id,
      color,
      path,
      obj['name']?.toString() ?? loadKey(path),
    );
    return id;
  });
  _AssignmentPool links(String kind, dynamic entries) {
    final refs = _AssignmentPool();
    if (entries is! List) return refs;
    final weighted = entries.any((v) => v is Json);
    for (final entry in entries) {
      final key = entry is String
          ? entry
          : entry is Json
          ? entry[kind == 'regions' ? 'region' : 'biome']
          : null;
      if (key is! String || key.isEmpty) continue;
      final path = '$kind/$key.json';
      final rarity = numberOr(
        read(path)['rarity'],
        1,
      ).clamp(1, kind == 'regions' ? 128 : 512);
      final weight = entry is Json
          ? numberOr(entry['weight'], 1).clamp(1, 1000)
          : 1;
      refs.add(record(path), weighted ? weight.toDouble() : 1 / rarity);
    }
    return refs;
  }

  final focus = r.region == null ? dimension['focus'] : null;
  final named = dimension['focusRegion'];
  final hasFocus =
      focus is String &&
      focus.isNotEmpty &&
      pack.files.containsKey('biomes/$focus.json');
  final regionKey = hasFocus
      ? focusedRegion(dimension, focus, read)
      : r.region ??
            (named is String &&
                    named.isNotEmpty &&
                    pack.files.containsKey('regions/$named.json')
                ? named
                : null);
  // A detached biome inherits only the dimension policy.
  final regions = links(
    'regions',
    regionKey != null
        ? [regionKey]
        : hasFocus
        ? []
        : dimension['regions'],
  );
  if (regions.isEmpty) regions.add(record(pack.dimension), 1);
  final land = <int, _AssignmentPool>{},
      sea = <int, _AssignmentPool>{},
      shore = <int, _AssignmentPool>{},
      cave = <int, _AssignmentPool>{};
  final scales = <int, Map<String, double>>{};
  for (final id in regions.ids.toSet()) {
    final doc = read(labels[id]!.path);
    scales[id] = {
      for (final key in [
        'landBiomeZoom',
        'seaBiomeZoom',
        'shoreBiomeZoom',
        'caveBiomeZoom',
      ])
        key: numberOr(doc[key], 1).clamp(.01, 1000).toDouble(),
    };
    land[id] = links('biomes', doc['landBiomes']);
    sea[id] = links('biomes', doc['seaBiomes']);
    shore[id] = links('biomes', doc['shoreBiomes']);
    cave[id] = links('biomes', doc['caveBiomes']);
  }
  double number(dynamic value, double fallback) =>
      value is num ? value.toDouble() : fallback;
  final zoom = number(dimension['continentZoom'], 1).clamp(.1, 30.0);
  final hydro = objectOrEmpty(dimension['hydrology']);
  final waterDensity = numberOr(hydro['density'], 1).clamp(0, 1);
  final rainfall = hydro['enabled'] == true && waterDensity > 0;
  late final plan = WaterSketch(hydro);
  final climate = objectOrEmpty(hydro['climate']);
  final dry = numberOr(climate['dryness'], .5);
  final dryRain = numberOr(climate['dryRainfall'], 0);
  final transition = numberOr(climate['transition'], .1);
  final style = objectOrEmpty(climate['style']);
  final scale = numberOr(style['zoom'], 24).clamp(.1, 200);
  final scopes = <(int, int), Json>{};
  final focused = hasFocus ? record('biomes/$focus.json') : null;
  // Inland banks can reference a biome outside the land, sea and shore
  // pools. Register it after normal assignments so their IDs remain stable.
  if (sample != null && groundOffset == null && rainfall) {
    for (final doc in [dimension, ...labels.values.map((v) => read(v.path))]) {
      final keys = objectOrEmpty(doc['hydrologyPolicy'])['shoreBiomes'];
      if (keys is! List) continue;
      for (final key in keys.whereType<String>()) {
        final path = 'biomes/$key.json';
        if (pack.files.containsKey(path)) record(path);
      }
    }
  }
  final threshold = number(dimension['landChance'], .625);
  int length(dynamic v) => v is List ? v.length : 0;
  final heights = <int, (double, double)>{};
  final load = <int, int>{};
  for (final entry in labels.entries) {
    final doc = read(entry.value.path);
    final gen = doc['generators'];
    final g = gen is List && gen.firstOrNull is Json
        ? gen.first as Json
        : <String, dynamic>{};
    heights[entry.key] = (number(g['min'], 0), number(g['max'], 48));
    load[entry.key] = length(
      doc[{
        'OBJECT_LOAD': 'objects',
        'DECORATOR_LOAD': 'decorators',
        'LAYER_LOAD': 'layers',
      }[r.layer]],
    );
  }
  double noise(double x, double z, int salt) {
    double point(int i, int j) {
      final wave =
          math.sin(i * 12.9898 + j * 78.233 + (seed + salt) * .731) *
          43758.5453;
      return wave - wave.floor();
    }

    double smooth(double u) => u * u * (3 - 2 * u);
    final i = x.floor(), j = z.floor(), a = smooth(x - i), b = smooth(z - j);
    return (point(i, j) * (1 - a) + point(i + 1, j) * a) * (1 - b) +
        (point(i, j + 1) * (1 - a) + point(i + 1, j + 1) * a) * b;
  }

  final regionScale = number(dimension['regionZoom'], 1).clamp(.01, 1000);
  final biomeScale = number(dimension['biomeZoom'], 1).clamp(.01, 1000);
  (double, double, int, int, double, bool) assignment(
    double x,
    double z,
    String layer,
  ) {
    final detail = noise(x * 6, z * 6, 5);
    final u = x + .38 * noise(x * 2, z * 2, 4) + .06 * detail;
    final v = z + .31 * noise(x * 2, z * 2, 7) + .08 * detail;
    final region = regions.pick(
      noise(u * .69 / regionScale, v * .69 / regionScale, 1),
    );
    final t = noise(u, v, 0);
    final seaPool = focused == null && t > threshold;
    final candidates = switch (layer) {
      'BIOME_LAND' => land[region]!,
      'BIOME_SEA' => sea[region]!,
      'CAVE_LAND' => cave[region]!,
      _ => seaPool ? sea[region]! : land[region]!,
    };
    final pool = candidates.isEmpty ? land[region]! : candidates;
    final scaleKey = identical(pool, sea[region])
        ? 'seaBiomeZoom'
        : identical(pool, cave[region])
        ? 'caveBiomeZoom'
        : 'landBiomeZoom';
    final localScale = biomeScale * scales[region]![scaleKey]!;
    final biome = layer == 'REGION' && r.region == null
        ? region
        : focused ??
              (pool.isEmpty
                  ? region
                  : pool.pick(
                      noise(u * 1.5 / localScale, v * 1.5 / localScale, 3),
                    ));
    return (u, v, region, biome, detail, seaPool);
  }

  // Apply the shore band to the generated surface, before cutting inland
  // channels. Keep submerged wetlands and explicit biome focus intact.
  late final bands = {
    for (final region in regions.ids)
      region: (
        min: numberOr(read(labels[region]!.path)['shoreHeightMin'], 1.2),
        max: numberOr(read(labels[region]!.path)['shoreHeightMax'], 3.2),
        zoom: numberOr(
          read(labels[region]!.path)['shoreHeightZoom'],
          3.14,
        ).clamp(.0001, 1000),
        width: numberOr(
          read(labels[region]!.path)['shoreMinimumWidth'],
          0,
        ).clamp(0, 64),
      ),
  };
  int resolveCoast(
    int index,
    int region,
    int biome,
    bool oceanPool,
    double u,
    double v,
    int height,
  ) {
    final floor = heights[biome]!.$1;
    if (focused != null || !oceanPool && floor < 0 && height >= floor) {
      return biome;
    }
    int pick(_AssignmentPool pool, String key) {
      if (pool.isEmpty) return biome;
      if (pool.ids.length == 1) return pool.ids.first;
      final zoom = biomeScale * scales[region]![key]!;
      return pool.pick(noise(u * 1.5 / zoom, v * 1.5 / zoom, 3));
    }

    if (height < -1) {
      return oceanPool ? biome : pick(sea[region]!, 'seaBiomeZoom');
    }
    final band = bands[region]!;
    if (height <= band.max + 3 * band.width && !shore[region]!.isEmpty) {
      final top =
          band.min +
          (band.max - band.min) *
              noise(u * 6 / band.zoom, v * 6 / band.zoom, 87);
      if (height <= top ||
          band.width > 0 &&
              height <=
                  top +
                      band.width *
                          (groundSlope?.call(index) ?? 0).clamp(0, 3)) {
        return pick(shore[region]!, 'shoreBiomeZoom');
      }
    }
    if (height < 0) {
      return oceanPool ? biome : pick(sea[region]!, 'seaBiomeZoom');
    }
    return oceanPool ? pick(land[region]!, 'landBiomeZoom') : biome;
  }

  final prior = List.filled(n, -1);
  final heightsForLight = sample == null && (r.shading || r.layer == 'HEIGHT')
      ? Float32List(n * n)
      : null;
  final seaLevel = WorldHeight.read(dimension, pack).sea;
  for (int j = 0; j < n; j++) {
    int left = -1;
    for (int i = 0; i < n; i++) {
      final x = (x0 + i * r.scale) / (340 * zoom);
      final z = (z0 + j * r.scale) / (340 * zoom);
      final (u, v, region, initial, detail, seaPool) = assignment(
        x,
        z,
        r.layer,
      );
      final index = j * n + i;
      final offset = groundOffset?.call(index);
      final biome = offset == null
          ? initial
          : resolveCoast(index, region, initial, seaPool, u, v, offset);
      ids.setInt16(2 * index, biome);
      final (min, max) = heights[initial]!;
      final altitude =
          offset?.toDouble() ?? min + (max - min) * noise(u * 2, v * 2, 9);
      // A sea assignment picks a biome. Its generator can still put the
      // ground above the fluid line, especially in single-biome packs.
      final ocean = altitude.round() < 0;
      WaterColumn? course;
      if (rainfall &&
          (r.layer == 'RIVER' || r.layer == 'BIOME' && r.water) &&
          r.scale <= 16 &&
          !ocean) {
        final scope = scopes.putIfAbsent(
          (region, biome),
          () => <String, dynamic>{
            ...objectOrEmpty(dimension['hydrologyPolicy']),
            ...objectOrEmpty(read(labels[region]!.path)['hydrologyPolicy']),
            ...objectOrEmpty(read(labels[biome]!.path)['hydrologyPolicy']),
          },
        );
        final limits = objectOrEmpty(scope['wetness']);
        final min = numberOr(limits['min'], 0).clamp(0, 1),
            max = numberOr(limits['max'], 1).clamp(min, 1);
        final wet = climate['enabled'] != true || scope['climateZones'] == false
            ? 1.0
            : zoneWetness(
                noise(x * 18 / scale, z * 18 / scale, 29),
                dry,
                transition,
                dryRain,
              ).clamp(min, max);
        // A lake keeps one surface even when a channel crosses its footprint.
        // Otherwise the higher channel splits the basin into two pools.
        if (noise(x * 2, z * 2, 33) < waterDensity) {
          course = plan.basin(scope, noise(u * 4, v * 4, 57), wet);
        }
        if (course == null && noise(x * 1.8, z * 1.8, 39) < waterDensity) {
          final band = (noise(u * 1.22, v * 1.22, 13) - .5).abs();
          course = plan.channel(scope, band * 340 * zoom, detail, wet);
        }
      }
      if (sample != null) {
        sampleRegion?.call(j * n + i, region);
        sample(j * n + i, biome, altitude, course);
        continue;
      }
      final feature = course?.feature ?? -1;
      final river = course != null;
      int color = labels[biome]!.color;
      if (r.layer == 'CONTINENT') {
        // The land chance comparison visualizes the choice of biome pool,
        // even when the same biome is assigned to both pools.
        color = seaPool ? 0x346899 : 0x7c9b4a;
      } else if (r.layer == 'HEIGHT') {
        color = ocean
            ? 0x376c96
            : altitude > 72
            ? 0xdbddd7
            : altitude > 35
            ? 0xa2906b
            : 0x598354;
      } else if (r.layer.endsWith('_LOAD')) {
        final k = load[biome] ?? 0;
        color = k == 0
            ? 0x344151
            : k < 4
            ? 0x388a74
            : k < 10
            ? 0xc2954b
            : 0xc64b50;
      } else if (r.layer == 'RIVER') {
        ids.setInt16(2 * (j * n + i), feature);
        color = waterFeatures[feature]?.color ?? 0x1c1f26;
      } else if (r.water && r.layer == 'BIOME' && (ocean || river)) {
        color = river ? 0x4a91ba : 0x346899;
      }
      final border =
          r.borders &&
          ((left != -1 && left != region) ||
              (prior[i] != -1 && prior[i] != region));
      left = prior[i] = region;
      heightsForLight?[j * n + i] = seaLevel + altitude;
      final light = border ? 0.38 : 1.0;
      final emphasis =
          r.highlight == null ||
              r.layer == 'RIVER' &&
                  waterFeatures[feature]?.path == r.highlight ||
              labels[biome]!.path == r.highlight ||
              labels[region]!.path == r.highlight
          ? 1
          : .29;
      int channel(int shift) =>
          (((color >> shift) & 255) * light * emphasis).round().clamp(0, 255);
      result.setPixelRgb(i, j, channel(16), channel(8), channel(0));
    }
  }
  // Use Iris MapTile's northwest light. A level surface retains its
  // original color, independent of its absolute elevation.
  if (heightsForLight != null && r.shading) {
    final gain = .6 / r.scale;
    for (final pixel in result) {
      final i = pixel.y * n + pixel.x;
      final dx =
          (heightsForLight[pixel.x == n - 1 ? i : i + 1] -
              heightsForLight[pixel.x == 0 ? i : i - 1]) *
          gain;
      final dz =
          (heightsForLight[pixel.y == n - 1 ? i : i + n] -
              heightsForLight[pixel.y == 0 ? i : i - n]) *
          gain;
      final light = ((dx + dz + 1.5) / (1.5 * math.sqrt(1 + dx * dx + dz * dz)))
          .clamp(.55, 1.25);
      int shade(num v) => (v * light).round().clamp(0, 255);
      pixel.setRgb(shade(pixel.r), shade(pixel.g), shade(pixel.b));
    }
  }
  return WorldMap(
    r,
    sample == null ? im.encodePng(result, level: 1) : Uint8List(0),
    ids,
    r.layer == 'RIVER' ? waterFeatures : labels,
    heights: heightsForLight != null && r.layer == 'HEIGHT'
        ? Int16List.fromList([
            for (final y in heightsForLight) y.round().clamp(-32768, 32767),
          ])
        : null,
    starts: r.structure == null
        ? const []
        : estimateStarts(
            r,
            seed,
            pack.dimension,
            [pack.dimension, ...records.keys.where((f) => f != pack.dimension)],
            read,
            (bx, bz) {
              final x = bx / (340 * zoom), z = bz / (340 * zoom);
              final (_, _, region, biome, _, _) = assignment(x, z, 'BIOME');
              final caveId = cave[region]!.isEmpty
                  ? null
                  : assignment(x, z, 'CAVE_LAND').$4;
              return (
                region: labels[region]!.path,
                biome: labels[biome]!.path,
                cave: labels[caveId]?.path,
              );
            },
          ),
    exact: false,
  );
}

class _AssignmentPool {
  final ids = <int>[];
  final stops = <double>[];
  bool get isEmpty => ids.isEmpty;
  void add(int id, double weight) {
    ids.add(id);
    stops.add((stops.lastOrNull ?? 0) + weight);
  }

  int pick(double value) {
    final point = value * stops.last;
    int lo = 0, hi = ids.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (point < stops[mid]) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return ids[lo];
  }
}
