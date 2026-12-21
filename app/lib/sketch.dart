import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'host.dart';
import 'pack.dart';
import 'resources.dart';
import 'water.dart';

/// Offline assignment sketch. Uses the draft's linked regions, weights,
/// biome colours, generator ranges and layer counts. It does not execute Iris.
WorldMap sketch(
  Pack pack,
  MapRequest r,
  int seed, {
  Map<String, Json> overrides = const {},
}) {
  final n = r.size;
  final ids = ByteData(n * n * 2);
  final result = im.Image(width: n, height: n);
  final labels = <int, MapSubject>{};
  final docs = <String, Json>{...overrides};
  Json read(String path) => docs.putIfAbsent(path, () {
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

  final regions = links(
    'regions',
    r.region == null ? dimension['regions'] : [r.region],
  );
  if (regions.isEmpty) regions.add(record(pack.dimension), 1);
  final land = <int, _AssignmentPool>{},
      sea = <int, _AssignmentPool>{},
      cave = <int, _AssignmentPool>{};
  final scales = <int, Map<String, double>>{};
  for (final id in regions.ids.toSet()) {
    final doc = read(labels[id]!.path);
    scales[id] = {
      for (final key in ['landBiomeZoom', 'seaBiomeZoom', 'caveBiomeZoom'])
        key: numberOr(doc[key], 1).clamp(.01, 1000).toDouble(),
    };
    land[id] = links('biomes', doc['landBiomes']);
    sea[id] = links('biomes', doc['seaBiomes']);
    cave[id] = links('biomes', doc['caveBiomes']);
  }
  double number(dynamic value, double fallback) =>
      value is num ? value.toDouble() : fallback;
  final zoom = number(dimension['continentZoom'], 1).clamp(.1, 30.0);
  final hydro = objectOrEmpty(dimension['hydrology']);
  final waterDensity = numberOr(hydro['density'], 1).clamp(0, 1);
  final rainfall = hydro['enabled'] == true && waterDensity > 0;
  final climate = objectOrEmpty(hydro['climate']);
  final dry = numberOr(climate['dryness'], .5);
  final dryRain = numberOr(climate['dryRainfall'], 0);
  final style = objectOrEmpty(climate['style']);
  final scale = numberOr(style['zoom'], 24).clamp(.1, 200);
  final scopes = <(int, int), Json>{};
  const features = <int, MapSubject>{
    1: MapSubject(1, 0x60a6d6, 'water/stream', 'Stream'),
    2: MapSubject(2, 0x3070be, 'water/river', 'River'),
    3: MapSubject(3, 0x408caa, 'water/pond', 'Pond'),
    4: MapSubject(4, 0x28608c, 'water/lake', 'Lake'),
  };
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
  final prior = List.filled(n, -1);
  for (int j = 0; j < n; j++) {
    int left = -1;
    for (int i = 0; i < n; i++) {
      final x = (r.x + (i - n / 2) * r.scale) / (340 * zoom);
      final z = (r.z + (j - n / 2) * r.scale) / (340 * zoom);
      final detail = noise(x * 6, z * 6, 5);
      final u = x + .38 * noise(x * 2, z * 2, 4) + .06 * detail;
      final v = z + .31 * noise(x * 2, z * 2, 7) + .08 * detail;
      final region = regions.pick(
        noise(u * .69 / regionScale, v * .69 / regionScale, 1),
      );
      final t = noise(u, v, 0);
      final ocean = t > threshold;
      final candidates = switch (r.layer) {
        'BIOME_LAND' => land[region]!,
        'BIOME_SEA' => sea[region]!,
        'CAVE_LAND' => cave[region]!,
        _ => ocean ? sea[region]! : land[region]!,
      };
      final pool = candidates.isEmpty ? land[region]! : candidates;
      final scaleKey = identical(pool, sea[region])
          ? 'seaBiomeZoom'
          : identical(pool, cave[region])
          ? 'caveBiomeZoom'
          : 'landBiomeZoom';
      final localScale = biomeScale * scales[region]![scaleKey]!;
      final biome = r.layer == 'REGION' && r.region == null || pool.isEmpty
          ? region
          : pool.pick(noise(u * 1.5 / localScale, v * 1.5 / localScale, 3));
      ids.setInt16(2 * (j * n + i), biome);
      final (min, max) = heights[biome]!;
      final altitude = min + (max - min) * noise(u * 2, v * 2, 9);
      var feature = -1;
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
            : (noise(x * 18 / scale, z * 18 / scale, 29) < dry ? dryRain : 1.0)
                  .clamp(min, max);
        final band = (noise(u * 1.22, v * 1.22, 13) - .5).abs();
        final rain = numberOr(scope['rainfall'], 1) * wet;
        if (scope['streams'] != 'BLOCK' &&
            band < (.021 * rain).clamp(0, .10) &&
            noise(x * 1.8, z * 1.8, 39) < waterDensity) {
          feature = detail > .55 ? 2 : 1;
        }
        final basin = noise(u * 4, v * 4, 57);
        if (feature < 0 &&
            scope['ponds'] != 'BLOCK' &&
            noise(x * 2, z * 2, 33) < waterDensity) {
          if (basin > .92 &&
              objectOrEmpty(hydro['lakes'])['enabled'] != false) {
            feature = 4;
          } else if (basin <
                  (.11 * numberOr(scope['pondDensity'], 1) * wet).clamp(
                    0,
                    .4,
                  ) &&
              objectOrEmpty(
                    objectOrEmpty(hydro['ponds'])['seeded'],
                  )['enabled'] !=
                  false) {
            feature = 3;
          }
        }
      }
      final river = feature > 0;
      int color = labels[biome]!.color;
      if (r.layer == 'HEIGHT') {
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
        color = features[feature]?.color ?? 0x1c1f26;
      } else if (r.water && r.layer == 'BIOME' && (ocean || river)) {
        color = river ? 0x4a91ba : 0x346899;
      }
      final border =
          r.borders &&
          ((left != -1 && left != region) ||
              (prior[i] != -1 && prior[i] != region));
      left = prior[i] = region;
      final light = border
          ? 0.38
          : r.shading
          ? 0.70 + detail * .36 + altitude.clamp(-40, 100) / 470
          : 1.0;
      final emphasis =
          r.highlight == null ||
              r.layer == 'RIVER' && features[feature]?.path == r.highlight ||
              labels[biome]!.path == r.highlight ||
              labels[region]!.path == r.highlight
          ? 1
          : .29;
      int channel(int shift) =>
          (((color >> shift) & 255) * light * emphasis).round().clamp(0, 255);
      result.setPixelRgb(i, j, channel(16), channel(8), channel(0));
    }
  }
  return WorldMap(
    r,
    im.encodePng(result, level: 1),
    ids,
    r.layer == 'RIVER' ? features : labels,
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
