import 'dart:math' as math;

import 'atlas.dart';
import 'materials.dart';
import 'pack.dart';
import 'preview.dart';
import 'resources.dart';
import 'schema.dart';

const riverTiers = <Json>[
  {
    'name': 'stream',
    'minCatchment': 1500,
    'halfWidth': [.5, 2],
    'depthRatio': .4,
    'inset': 1,
    'bankBand': 0,
  },
  {
    'name': 'river',
    'minCatchment': 20000,
    'halfWidth': [2, 8],
    'depthRatio': .45,
    'inset': 2,
    'bankBand': 32,
  },
  {
    'name': 'major',
    'minCatchment': 320000,
    'halfWidth': [8, 16],
    'depthRatio': .5,
    'inset': 3,
    'bankBand': 48,
  },
];

const riverStyles = ['SMOOTH', 'LINEAR', 'CONCAVE', 'TERRACED', 'CLIFF'];

double bankCurve(Object? style, double u) => switch (style) {
  'LINEAR' => u,
  'CONCAVE' => math.sqrt(u),
  'CLIFF' => u > .5 ? 1.0 : 0.0,
  'TERRACED' => (u * 2).floor() / 2,
  _ => u * u * (3 - 2 * u),
};

Json waterFluid(String name, String block, [String? seam]) => {
  'name': name,
  'palette': {
    'palette': [
      {'block': 'minecraft:$block'},
    ],
  },
  'seam': ?seam,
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

Json objectOrEmpty(dynamic value) =>
    value is Json ? value : <String, dynamic>{};
num numberOr(dynamic value, num fallback) =>
    value is num && value.isFinite ? value : fallback;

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

List<Json> waterRows(Json hydro, String key) {
  final entries = hydro[key];
  if (entries is List) return entries.whereType<Json>().toList();
  return key == 'tiers'
      ? Schemas.copy(riverTiers).cast<Json>()
      : [waterFluid('water', 'water')];
}

Set<String> activeFluids(Json hydro) {
  final rows = waterRows(hydro, 'fluids');
  final seams = {for (final row in rows) row['seam']};
  return {
    for (final row in rows)
      if (row['name'] is String && !seams.contains(row['name'])) row['name'],
  };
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

List<String> waterIssues(Json hydro, [Json? policy]) {
  final issues = <String>[];
  final tiers = waterRows(hydro, 'tiers'), fluids = waterRows(hydro, 'fluids');
  final names = activeFluids(hydro);
  final seen = <String>{};
  for (final f in fluids) {
    final name = '${f["name"] ?? ""}';
    if (name.isEmpty || !seen.add(name)) {
      issues.add('Give each fluid a unique name.');
    }
    if (f['seam'] != null &&
        (!fluids.any((i) => i['name'] == f['seam']) || !names.contains(name))) {
      issues.add('Check the seam for $name.');
    }
  }
  if (names.isEmpty) issues.add('Supply a fluid profile for water features.');
  void fluid(String where, dynamic id) {
    if (!names.contains(id)) {
      issues.add('$where needs a fluid profile for $id.');
    }
  }

  if (tiers.isEmpty) issues.add('Add at least one channel tier.');
  final limits = <num>{};
  final sorted = [...tiers]
    ..sort(
      (a, b) => numberOr(
        a['minCatchment'],
        1500,
      ).compareTo(numberOr(b['minCatchment'], 1500)),
    );
  num step = 1;
  for (final t in sorted) {
    final name = '${t["name"] ?? "stream"}';
    if (!limits.add(numberOr(t['minCatchment'], 1500))) {
      issues.add('$name needs a different catchment threshold.');
    }
    final height = numberOr(t['stepHeight'], 2);
    if (height < step) {
      issues.add(
        '$name needs a step height at least as large as the previous tier.',
      );
    }
    step = height;
    final delta = objectOrEmpty(t['delta']);
    if (delta['channels'] == 1) {
      issues.add('Set $name delta channels to zero or 2–4.');
    }
    final width = t['halfWidth'];
    if (width != null &&
        (width is! List ||
            width.length != 2 ||
            numberOr(width.first, 0) <= 0 ||
            numberOr(width.last, 65) > 64 ||
            numberOr(width.first, 0) > numberOr(width.last, 0))) {
      issues.add('Check the half-width range for $name.');
    }
    fluid(name, t['fluid'] ?? 'water');
  }
  final ponds = objectOrEmpty(hydro['ponds']),
      underground = objectOrEmpty(hydro['underground']);
  final pools = objectOrEmpty(underground['cavePools']),
      springs = objectOrEmpty(underground['caveSprings']);
  for (final (name, obj, min, max) in [
    ('Ponds', objectOrEmpty(ponds['natural']), 256, 65536),
    ('Lakes', objectOrEmpty(hydro['lakes']), 65536, 4194304),
    ('Cave pools', pools, 6, 400),
  ]) {
    if (numberOr(obj['minArea'], min) > numberOr(obj['maxArea'], max)) {
      issues.add('$name minimum area exceeds the maximum.');
    }
  }
  fluid('Ponds', ponds['fluid'] ?? 'water');
  fluid('Cave pools', pools['fluid'] ?? 'water');
  if (pools['deepFluid'] != null) fluid('Deep pools', pools['deepFluid']);
  if (springs['enabled'] == true) {
    fluid('Cave springs', springs['fluid'] ?? 'lava');
  }
  final free = pools['freeboard'] ?? [0, 1];
  if (free is List &&
      free.length == 2 &&
      numberOr(free.last, 1) >= numberOr(pools['maxDepth'], 4)) {
    issues.add('Cave pool freeboard must stay below maximum depth.');
  }
  if (policy != null) {
    final w = objectOrEmpty(policy['wetness']);
    if (numberOr(w['min'], 0) > numberOr(w['max'], 1)) {
      issues.add('Minimum wetness exceeds maximum wetness.');
    }
    if (policy['fluid'] != null) fluid('Area policy', policy['fluid']);
  }
  return issues;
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
  num midpoint(dynamic range, num fallback) => range is List && range.length == 2
      ? (numberOr(range.first, fallback) + numberOr(range.last, fallback)) / 2
      : fallback;
  final radius = (pond
      ? midpoint(seeded['radius'], 15)
      : midpoint(tier['halfWidth'], 2)).round().clamp(1, 24);
  final deep = (pond
      ? math.min(midpoint(seeded['depth'], 5.5), numberOr(shore['maxDepth'], 8))
      : radius * numberOr(tier['depthRatio'], .4)).round().clamp(1, 16);
  final banks = numberOr(pond ? shore['shelf'] : tier['bankBand'], pond ? 6 : 0)
      .round().clamp(0, 10);
  final halfLength = pond ? radius + 3 : 6;
  final taper = pond ? numberOr(shore['taper'],14).clamp(1,64)/7 : 2;
  final roundness = pond ? numberOr(shore['roundness'],.5).clamp(0,1) : 0;
  final span = (radius + math.max(4, banks + 1)).toInt();
  final slope = numberOr(objectOrEmpty(hydro['deformation'])['bankSlope'], .2);
  final plants = policy['decorators'] ?? section['decorators'];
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
          ? -math.max(1, (deep * (1 - math.pow(distance / radius, taper))).round())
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
      String? plant;
      int? plantY;
      if (plants is List && fluid != 'lava') {
        for (final raw in plants) {
          final item = resolveMaterial(pack, raw);
          if (item == null ||
              rng.nextDouble() >= numberOr(item['chance'], .1)) {
            continue;
          }
          plantY = switch (item['partOf']) {
            'SEA_FLOOR' when ground <= -2 => ground + 1,
            'SEA_SURFACE' when submerged => 1,
            'SHORE_LINE' when bank >= 0 && bank < 2 => ground + 1,
            _ => null,
          };
          if (plantY == null) continue;
          plant = pick(item['palette'], 'minecraft:seagrass');
          break;
        }
      }
      for (int y = ground + 1; y <= 0; y++) {
        if (y != plantY) {
          put(x, y, z, pick(profile?['palette'], 'minecraft:water'));
        }
      }
      if (plant != null && plantY != null) put(x, plantY, z, plant);
    }
  }
  return model;
}
