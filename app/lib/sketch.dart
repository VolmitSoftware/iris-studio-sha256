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
WorldMap sketch(Pack pack, MapRequest r, int seed) {
  final n = r.size;
  final ids = ByteData(n * n * 2);
  final result = im.Image(width: n, height: n);
  final labels = <int, MapSubject>{};
  final docs = <String, Json>{};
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
  List<int> links(String kind, dynamic entries) {
    if (entries is! List) return [];
    final refs = <int>[];
    for (final entry in entries) {
      final key = entry is String
          ? entry
          : entry is Json
          ? entry[kind == 'regions' ? 'region' : 'biome']
          : null;
      if (key is! String || key.isEmpty) continue;
      final path = '$kind/$key.json';
      final weight = entry is Json && entry['weight'] is num
          ? (entry['weight'] as num).round().clamp(1, 100)
          : 1;
      refs.addAll(List.filled(weight, record(path)));
    }
    return refs;
  }

  final regions = links(
    'regions',
    r.region == null ? dimension['regions'] : [r.region],
  );
  if (regions.isEmpty) regions.add(record(pack.dimension));
  final land = <int, List<int>>{},
      sea = <int, List<int>>{},
      cave = <int, List<int>>{};
  for (final id in regions.toSet()) {
    final doc = read(labels[id]!.path);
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
  final threshold = number(dimension['landChance'], .68);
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

  int pick(List<int> list, double v) =>
      list[(v * list.length).floor().clamp(0, list.length - 1)];
  final prior = List.filled(n, -1);
  for (int j = 0; j < n; j++) {
    int left = -1;
    for (int i = 0; i < n; i++) {
      final x = (r.x + (i - n / 2) * r.scale) / (340 * zoom);
      final z = (r.z + (j - n / 2) * r.scale) / (340 * zoom);
      final detail = noise(x * 6, z * 6, 5);
      final u = x + .38 * noise(x * 2, z * 2, 4) + .06 * detail;
      final v = z + .31 * noise(x * 2, z * 2, 7) + .08 * detail;
      final region = pick(regions, noise(u * .69, v * .69, 1));
      final t = noise(u, v, 0);
      final ocean = t > threshold;
      final candidates = switch (r.layer) {
        'BIOME_LAND' => land[region]!,
        'BIOME_SEA' => sea[region]!,
        'CAVE_LAND' => cave[region]!,
        _ => ocean ? sea[region]! : land[region]!,
      };
      final pool = candidates.isEmpty ? land[region]! : candidates;
      final biome = r.layer == 'REGION' && r.region == null || pool.isEmpty
          ? region
          : pick(pool, noise(u * 1.5, v * 1.5, 3));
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
