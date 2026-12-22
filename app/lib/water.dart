import 'dart:math' as math;

import 'atlas.dart';
import 'materials.dart';
import 'pack.dart';
import 'preview.dart';
import 'resources.dart';
import 'schema.dart';
import 'water_config.dart';

export 'water_config.dart';

const riverStyles = ['SMOOTH', 'LINEAR', 'CONCAVE', 'TERRACED', 'CLIFF'];

double bankCurve(Object? style, double u) => switch (style) {
  'LINEAR' => u,
  'CONCAVE' => math.sqrt(u),
  'CLIFF' => u > .5 ? 1.0 : 0.0,
  'TERRACED' => (u * 2).floor() / 2,
  _ => u * u * (3 - 2 * u),
};

const waterPlants = <String, Json>{
  'Seagrass': {
    'partOf': 'SEA_FLOOR',
    'chance': .25,
    'palette': [
      {'block': 'minecraft:seagrass'},
    ],
  },
  'Kelp': {
    'partOf': 'SEA_FLOOR',
    'chance': .08,
    'stackMin': 2,
    'stackMax': 8,
    'palette': [
      {'block': 'minecraft:kelp_plant'},
    ],
    'topPalette': [
      {
        'block': 'minecraft:kelp',
        'data': {'age': '25'},
      },
    ],
  },
  'Lily pads': {
    'partOf': 'SEA_SURFACE',
    'chance': .12,
    'palette': [
      {'block': 'minecraft:lily_pad'},
    ],
  },
  'Reeds': {
    'partOf': 'SHORE_LINE',
    'chance': .1,
    'stackMin': 1,
    'stackMax': 3,
    'palette': [
      {'block': 'minecraft:sugar_cane'},
    ],
  },
  'Ferns': {
    'partOf': 'SHORE_LINE',
    'chance': .15,
    'palette': [
      {'block': 'minecraft:fern'},
      {'block': 'minecraft:short_grass'},
    ],
  },
};

/// Each preset is a patch. It leaves the pack's other local overrides,
/// additional tiers and fluid profiles intact.
const waterTemplates = <String, Json>{
  'Mountain stream': {
    'tiers': [
      {
        'name': 'stream',
        'minCatchment': 900,
        'halfWidth': [.7, 2.25],
        'cascades': true,
        'waterfallMinDrop': 4,
        'bankStyle': 'CONCAVE',
        'bankBand': 9,
        'materials': {
          'bed': {
            'palette': [
              {'block': 'minecraft:gravel'},
              {'block': 'minecraft:andesite'},
            ],
          },
          'shore': {
            'palette': [
              {'block': 'minecraft:cobblestone'},
            ],
          },
        },
      },
    ],
  },
  'River delta': {
    'tiers': [
      {
        'name': 'major',
        'estuary': {'length': 100, 'flare': 2.8},
        'delta': {'channels': 3, 'spreadDegrees': 40, 'length': 90},
        'bankStyle': 'SMOOTH',
      },
    ],
  },
  'Lake country': {
    'lakes': {'enabled': true, 'minArea': 16384, 'maxArea': 4194304},
    'ponds': {
      'natural': {'enabled': true, 'maxArea': 16384},
      'shore': {'roundness': .8, 'shelf': 9, 'taper': 20, 'maxDepth': 14},
    },
  },
  'Oases': {
    'climate': {
      'enabled': true,
      'dryness': .63,
      'transition': .12,
      'dryRainfall': .15,
    },
    'ponds': {
      'seeded': {
        'enabled': true,
        'alongChannels': false,
        'density': 7,
        'radius': [7, 18],
        'depth': [3, 6],
      },
      'dryDrawdown': 1,
      'materials': {
        'shore': {
          'palette': [
            {'block': 'minecraft:sand'},
          ],
        },
      },
    },
  },
  'Underground river': {
    'underground': {
      'cavePools': {
        'enabled': true,
        'density': .6,
        'streamChance': .65,
        'inletChance': .2,
        'maxDepth': 6,
        'freeboard': [0, 1],
      },
    },
  },
  'Tidal caves': {
    'underground': {
      'seaInlets': {'enabled': true, 'spacing': 96, 'bankStyle': 'CLIFF'},
      'grottos': {
        'enabled': true,
        'spacing': 112,
        'radius': [5, 9],
        'roughness': .45,
      },
    },
  },
};
const waterPolicies = <String, Json>{
  'Wetlands': {
    'rainfall': 1.6,
    'pondDensity': 2.5,
    'climateZones': true,
    'wetness': {'min': .7, 'max': 1},
    'streams': 'ALLOW',
    'ponds': 'ALLOW',
  },
  'Dry uplands': {
    'rainfall': .9,
    'pondDensity': .5,
    'climateZones': true,
    'wetness': {'min': 0, 'max': .35},
  },
  'Oasis': {
    'rainfall': 1.25,
    'pondDensity': 3,
    'climateZones': false,
    'streams': 'BLOCK',
    'ponds': 'ALLOW',
  },
  'No local sources': {'streams': 'BLOCK', 'ponds': 'BLOCK'},
  'Headwaters': {
    'rainfall': 1.8,
    'pondDensity': .5,
    'streams': 'ALLOW',
    'ponds': 'ALLOW',
  },
};
const policyDefaults = <String, dynamic>{
  'rainfall': 1,
  'pondDensity': 1,
  'climateZones': true,
  'wetness': {'min': 0, 'max': 1},
  'streams': 'ALLOW',
  'ponds': 'ALLOW',
  'shoreBiomeWidth': 0,
};

/// Follow the actual biome parent chain chosen by the author. The alternatives
/// are kept separate because a child can belong to different regions.
class WaterPolicy {
  final Json values = {};
  final Map<String, String> sources = {};
  final Map<String, List<String>> parents = {};
  final List<String> path = [];
  String viaValue(String key) => path[path.indexOf(key) + 1];
  WaterPolicy(ResourceIndex index, String file, Map<String, String> selected) {
    final pack = index.pack;
    var current = file;
    while (!path.contains(current) && pack.files.containsKey(current)) {
      path.add(current);
      final doc = pack.read(current);
      final policy = objectOrEmpty(doc['hydrologyPolicy']);
      for (final e in policy.entries) {
        if (e.value == null || values.containsKey(e.key)) continue;
        values[e.key] = e.value;
        sources[e.key] = current;
      }
      if (current.startsWith('dimensions/')) break;
      final choices = <String>{
        for (final link in index.usedBy[current] ?? const <Link>[])
          if (!path.contains(link.from) &&
              link.trail.isNotEmpty &&
              switch (link.from.split('/').first) {
                'dimensions' => link.trail.first == 'regions',
                'regions' => const [
                  'landBiomes',
                  'seaBiomes',
                  'shoreBiomes',
                  'caveBiomes',
                ].contains(link.trail.first),
                'biomes' => link.trail.first == 'children',
                _ => false,
              })
            link.from,
      }.toList()..sort();
      parents[current] = choices;
      current = choices.contains(selected[current])
          ? selected[current]!
          : choices.firstOrNull ?? pack.dimension;
    }
    for (final e in policyDefaults.entries) {
      values.putIfAbsent(e.key, () => e.value);
    }
  }

  ({double rain, double ponds, double wetness, int drawdown}) at(
    double zone,
    Json hydro,
  ) {
    final climate = objectOrEmpty(hydro['climate']);
    final bounds = objectOrEmpty(values['wetness']);
    final low = numberOr(bounds['min'], 0).clamp(0, 1),
        high = numberOr(bounds['max'], 1).clamp(low, 1);
    final zoned = values['climateZones'] != false && climate['enabled'] == true;
    final rain = numberOr(values['rainfall'], 1).toDouble();
    final ponds = numberOr(values['pondDensity'], 1).toDouble();
    final wet = zoned ? zone.clamp(low, high).toDouble() : 1.0;
    final loss = numberOr(objectOrEmpty(hydro['ponds'])['dryDrawdown'], 6);
    return (
      rain: rain * wet,
      ponds: ponds * wet,
      wetness: wet,
      drawdown: (loss * (1 - (zoned ? wet : rain.clamp(0, 1)))).round(),
    );
  }
}

void applyWaterTemplate(Json hydro, String name) {
  final preset = waterTemplates[name]!;
  void merge(Json target, Json patch) {
    for (final e in patch.entries) {
      if (e.key == 'tiers') {
        final tiers = waterRows(target, 'tiers');
        for (final row in (e.value as List).whereType<Json>()) {
          var match = tiers.where((t) => t['name'] == row['name']).firstOrNull;
          if (match == null) {
            match = Schemas.copy(
              riverTiers.firstWhere((t) => t['name'] == row['name']),
            );
            tiers.add(match!);
          }
          merge(match, row);
        }
        target['tiers'] = tiers;
      } else if (e.value is Json) {
        if (target[e.key] != null && target[e.key] is! Json) {
          throw FormatException(
            'Open the linked ${e.key} in Settings before editing it.',
          );
        }
        merge(target.putIfAbsent(e.key, () => <String, dynamic>{}), e.value);
      } else {
        target[e.key] = Schemas.copy(e.value);
      }
    }
  }

  merge(hydro, preset);
  hydro['enabled'] = true;
}

/// Compile the decorators once per profile. Floor, surface and shore have
/// independent placement chances. Keep one full fluid block above plants.
class WaterPlants<T> {
  final _groups =
      <
        String,
        List<
          ({num chance, int min, int max, T Function() pick, T Function()? tip})
        >
      >{};

  WaterPlants(Pack pack, List rows, T Function() Function(List) palette) {
    for (final raw in rows) {
      final row = resolveMaterial(pack, raw);
      if (row == null) continue;
      final part = row['partOf'],
          blocks = row['palette'],
          tip = row['topPalette'];
      if (part is! String || blocks is! List || blocks.isEmpty) continue;
      final min = numberOr(row['stackMin'], 1).round().clamp(1, 4096);
      (_groups[part] ??= []).add((
        chance: numberOr(row['chance'], .1),
        min: min,
        max: numberOr(row['stackMax'], 1).round().clamp(min, 4096),
        pick: palette(blocks),
        tip: tip is List && tip.isNotEmpty ? palette(tip) : null,
      ));
    }
  }

  int place(
    String part,
    math.Random rng,
    int y,
    int limit,
    void Function(int, T) put,
  ) {
    final rows = _groups[part];
    if (rows == null || y >= limit) return y;
    int chosen = -1, matches = 0;
    for (int i = 0; i < rows.length; i++) {
      if (rng.nextDouble() >= rows[i].chance) continue;
      if (++matches == 1 || rng.nextInt(matches) == 0) chosen = i;
    }
    if (chosen < 0) return y;
    final row = rows[chosen];
    final height = row.min == row.max
        ? row.min
        : row.min + rng.nextInt(row.max - row.min + 1);
    final end = math.min(limit, y + height);
    while (y < end) {
      final block = y == end - 1 ? row.tip ?? row.pick : row.pick;
      put(y++, block());
    }
    return end;
  }
}

/// Textured construction section of a channel or pond, independent of the
/// terrain's catchment. The Java map is the authority for positions and sizes.
Model waterSection(
  Pack pack,
  Json hydro,
  Json policy,
  Json tier,
  int seed, {
  bool pond = false,
}) {
  final model = Model(), rng = math.Random(seed);
  final d = pack.read(pack.dimension);
  final section = pond ? objectOrEmpty(hydro['ponds']) : tier;
  final mats = objectOrEmpty(section['materials']);
  final fluid = policy['fluid'] ?? section['fluid'] ?? 'water';
  final profile = waterRows(
    hydro,
    'fluids',
  ).where((f) => f['name'] == fluid).firstOrNull;
  String pick(dynamic palette, String fallback) {
    final list = palette is List
        ? palette
        : resolveMaterial(pack, palette)?['palette'];
    if (list is! List || list.isEmpty) return fallback;
    final total = list.fold<int>(0, (a, b) => a + weightOf(b));
    var n = rng.nextInt(total);
    for (final item in list) {
      n -= weightOf(item);
      if (n >= 0) continue;
      final parsed = resolveMaterial(pack, item);
      if (parsed == null) break;
      return resolveBlock(pack, blockWithState(parsed)).key;
    }
    return fallback;
  }

  final seeded = objectOrEmpty(section['seeded']);
  final shore = objectOrEmpty(section['shore']);
  num midpoint(dynamic range, num fallback) =>
      range is List && range.length == 2
      ? (numberOr(range.first, fallback) + numberOr(range.last, fallback)) / 2
      : fallback;
  final radius =
      (pond ? midpoint(seeded['radius'], 15) : midpoint(tier['halfWidth'], 2))
          .round()
          .clamp(1, 24);
  final deep =
      (pond
              ? math.min(
                  midpoint(seeded['depth'], 5.5),
                  numberOr(shore['maxDepth'], 8),
                )
              : radius * numberOr(tier['depthRatio'], .4))
          .round()
          .clamp(1, 16);
  final banks = numberOr(
    pond ? shore['shelf'] : tier['bankBand'],
    pond ? 6 : 0,
  ).round().clamp(0, 10);
  final halfLength = pond ? radius + 3 : 6;
  final taper = pond ? numberOr(shore['taper'], 14).clamp(1, 64) / 7 : 2;
  final roundness = pond ? numberOr(shore['roundness'], .5).clamp(0, 1) : 0;
  final span = (radius + math.max(4, banks + 1)).toInt();
  final slope = numberOr(objectOrEmpty(hydro['deformation'])['bankSlope'], .2);
  final rows = policy['decorators'] ?? section['decorators'];
  final plants = rows is List && d['decorate'] != false
      ? WaterPlants<String>(
          pack,
          rows,
          (list) =>
              () => pick(list, 'minecraft:air'),
        )
      : null;
  final soilDepth = numberOr(mats['shoreDepth'], 2).round().clamp(1, 8);
  void put(int x, int y, int z, String id) =>
      model.voxels.add((x: x, y: y, z: z, block: id));
  for (int z = -halfLength; z <= halfLength; z++) {
    for (int x = -span; x <= span; x++) {
      final distance = pond
          ? math.sqrt(x * x + z * z * (1.3 - .3 * roundness))
          : (x - math.sin(z * .35) * .8).abs();
      final submerged = distance < radius;
      final bank = distance - radius;
      final u = (bank / math.max(1, banks)).clamp(0.0, 1.0);
      final curve = bankCurve(section['bankStyle'], u);
      final ground = submerged
          ? -math.max(
              1,
              (deep * (1 - math.pow(distance / radius, taper))).round(),
            )
          : ((curve * banks * slope).clamp(0, 7)).round() +
                (pond ? 0 : numberOr(tier['inset'], 1).round().clamp(0, 5));
      for (int y = -deep - 3; y <= ground; y++) {
        final layer = ground - y;
        final material = layer == 0 && submerged
            ? pick(mats['bed'], 'minecraft:gravel')
            : !submerged && bank < 2 && layer < soilDepth
            ? pick(mats['shore'], 'minecraft:sand')
            : layer == 0
            ? pick(mats['bank'], 'minecraft:grass_block')
            : layer == 1
            ? 'minecraft:dirt'
            : pick(d['rockPalette'], 'minecraft:stone');
        put(x, y, z, material);
      }
      void emit(int y, String block) => put(x, y, z, block);
      if (submerged) {
        final liquid = pick(profile?['palette'], 'minecraft:water');
        final aquatic = liquid.split('[').first.split(':').last == 'water'
            ? plants
            : null;
        final start =
            aquatic?.place('SEA_FLOOR', rng, ground + 1, 0, emit) ?? ground + 1;
        for (int y = start; y <= 0; y++) {
          emit(y, liquid);
        }
        aquatic?.place('SEA_SURFACE', rng, 1, 17, emit);
      } else if (bank < math.max(2, banks)) {
        plants?.place('SHORE_LINE', rng, ground + 1, ground + 17, emit);
      }
    }
  }
  return model;
}
