import 'dart:math' as math;

import 'atlas.dart';
import 'materials.dart';
import 'pack.dart';
import 'preview.dart';
import 'resources.dart';
import 'water_config.dart';

export 'water_config.dart';
export 'water_presets.dart';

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
                'dimensions' => const {
                  'regions',
                  'focus',
                  'focusRegion',
                }.contains(link.trail.first),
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

typedef _PlantBlock<T> = ({T base, T? upper});
typedef _PlantPicker<T> = _PlantBlock<T> Function(math.Random);

/// Compile states and palette indices before the volume freezes its palette.
/// Floor, surface and shore have independent placement chances.
class WaterPlants<T> {
  final _groups =
      <
        String,
        List<
          ({
            num chance,
            int min,
            int max,
            num threshold,
            _PlantPicker<T> pick,
            _PlantPicker<T>? tip,
          })
        >
      >{};

  WaterPlants(Pack pack, List rows, T Function(String) register) {
    _PlantPicker<T>? palette(List items, String part) {
      final choices = <(int, _PlantBlock<T>)>[];
      int total = 0;
      for (final item in items) {
        final raw = resolveMaterial(pack, item);
        if (raw == null || raw['block'] is! String) continue;
        final block = resolveBlock(pack, blockWithState(raw));
        final name = block.id.split(':').last;
        final states = {...block.states};
        if (part == 'SEA_FLOOR' && states.containsKey('waterlogged')) {
          states['waterlogged'] = 'true';
        }
        T state(String half) =>
            register(BlockAppearance(block.id, {...states, 'half': half}).key);
        final pair =
            const {'upper', 'lower'}.contains(states['half']) ||
            const {
              'tall_seagrass',
              'large_fern',
              'tall_grass',
              'sunflower',
              'lilac',
              'rose_bush',
              'peony',
              'pitcher_plant',
              'small_dripleaf',
            }.contains(name);
        total += weightOf(raw);
        choices.add((
          total,
          (
            base: pair
                ? state('lower')
                : register(BlockAppearance(block.id, states).key),
            upper: pair ? state('upper') : null,
          ),
        ));
      }
      if (choices.isEmpty) return null;
      if (choices.length == 1) return (_) => choices.first.$2;
      return (rng) {
        final roll = rng.nextInt(total);
        return choices.firstWhere((item) => item.$1 > roll).$2;
      };
    }

    for (final raw in rows) {
      final row = resolveMaterial(pack, raw);
      if (row == null) continue;
      final part = row['partOf'],
          blocks = row['palette'],
          tip = row['topPalette'];
      if (part is! String || blocks is! List || blocks.isEmpty) continue;
      final pick = palette(blocks, part);
      if (pick == null) continue;
      final min = numberOr(row['stackMin'], 1).round().clamp(1, 4096);
      (_groups[part] ??= []).add((
        chance: numberOr(row['chance'], .1),
        min: min,
        max: numberOr(row['stackMax'], 1).round().clamp(min, 4096),
        threshold: numberOr(row['topThreshold'], 1).clamp(0, 1),
        pick: pick,
        tip: tip is List ? palette(tip, part) : null,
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
    final first = row.pick(rng);
    if (first.upper case final upper?) {
      // One half alone is invalid. The limit already reserves the water cap.
      if (limit - y < 2) return y;
      put(y, first.base);
      put(y + 1, upper);
      return y + 2;
    }
    final height = row.min == row.max
        ? row.min
        : row.min + rng.nextInt(row.max - row.min + 1);
    final count = math.min(limit - y, height);
    final tip = row.tip?.call(rng).base ?? first.base;
    for (int i = 0; i < count; i++) {
      final top = count == 1 || i / (count - 1) >= row.threshold;
      put(y + i, top ? tip : first.base);
    }
    return y + count;
  }
}

bool isWaterSource(String key) {
  if (key.split('[').first.split(':').last != 'water') return false;
  return (inlineStates(key)['level'] ?? '0') == '0';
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
      ? WaterPlants<String>(pack, rows, (key) => key)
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
        final aquatic = isWaterSource(liquid) ? plants : null;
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
