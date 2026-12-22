import 'atlas.dart';
import 'schema.dart';

const climates = <String, (double, double)>{
  'Temperate': (1, 1),
  'Tropical': (1.65, 2.3),
  'Polar': (.4, .25),
  'Arid': (.11, .16),
  'Volcanic': (.05, 0),
};

Json climatePolicy(String name) {
  final (rain, ponds) = climates[name]!;
  return {'rainfall': rain, 'pondDensity': ponds};
}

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

Json waterFluid(String name, String block, [String? seam]) => {
  'name': name,
  'palette': {
    'palette': [
      {'block': 'minecraft:$block'},
    ],
  },
  'seam': ?seam,
};

Json objectOrEmpty(dynamic value) =>
    value is Json ? value : <String, dynamic>{};
num numberOr(dynamic value, num fallback) =>
    value is num && value.isFinite ? value : fallback;

/// Iris adds falls and cave pools during the mantle pass. Channels
/// and ponds still have a surface plan when this component is off.
bool mantleWaterEnabled(Json dimension) {
  final disabled = dimension['disabledComponents'];
  return dimension['useMantle'] != false &&
      !(disabled is List && disabled.contains('RIVER_HYDROLOGY'));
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
      if ((row['name'] ?? 'water') is String &&
          !seams.contains(row['name'] ?? 'water'))
        row['name'] ?? 'water',
  };
}

typedef WaterProblem = ({List<dynamic> trail, String message});

List<String> waterIssues(Json hydro, [Json? policy]) => [
  for (final issue in waterProblems(hydro, policy)) issue.message,
];

/// Keep the trail in file order, even though Iris compares channel tiers
/// in catchment order. Missing defaults point back to the containing setting.
List<WaterProblem> waterProblems(Json hydro, [Json? policy]) {
  final issues = <WaterProblem>[];
  void report(List<dynamic> path, String message) =>
      issues.add((trail: ['hydrology', ...path], message: message));
  final tiers = waterRows(hydro, 'tiers'), fluids = waterRows(hydro, 'fluids');
  final names = activeFluids(hydro);
  final seen = <String>{};
  for (final (i, f) in fluids.indexed) {
    final name = '${f["name"] ?? "water"}';
    if (name.isEmpty || !seen.add(name)) {
      report(['fluids', i, 'name'], 'Give each fluid a unique name.');
    }
    final seam = f['seam'];
    if (seam is String &&
        seam.trim().isNotEmpty &&
        (!fluids.any((v) => (v['name'] ?? 'water') == seam) ||
            !names.contains(name))) {
      report(['fluids', i, 'seam'], 'Check the seam for $name.');
    }
    final palette = f['palette'];
    if (palette is Json &&
        (palette['palette'] is! List || palette['palette'].isEmpty)) {
      report(['fluids', i, 'palette'], 'Choose at least one block for $name.');
    }
  }
  if (names.isEmpty) {
    report(['fluids'], 'Supply a fluid profile for water features.');
  }
  void fluid(List<dynamic> trail, String where, dynamic id) {
    if (!names.contains(id)) {
      report(trail, '$where needs a fluid profile for $id.');
    }
  }

  if (tiers.isEmpty) report(['tiers'], 'Add at least one channel tier.');
  final limits = <num>{};
  final sorted = tiers.indexed.toList()
    ..sort(
      (a, b) => numberOr(
        a.$2['minCatchment'],
        1500,
      ).compareTo(numberOr(b.$2['minCatchment'], 1500)),
    );
  num step = 1;
  for (final (i, t) in sorted) {
    final name = '${t["name"] ?? "stream"}';
    final path = <dynamic>['tiers', i];
    if (!limits.add(numberOr(t['minCatchment'], 1500))) {
      report([
        ...path,
        'minCatchment',
      ], '$name needs a different catchment threshold.');
    }
    final height = numberOr(t['stepHeight'], 2);
    if (height < step) {
      report([
        ...path,
        'stepHeight',
      ], '$name needs a step height at least as large as the previous tier.');
    }
    step = height;
    final channels = objectOrEmpty(t['delta'])['channels'];
    if (channels != null && !const {0, 2, 3, 4}.contains(channels)) {
      report([
        ...path,
        'delta',
        'channels',
      ], 'Set $name delta channels to zero or 2–4.');
    }
    final width = t['halfWidth'];
    if (width != null &&
        (width is! List ||
            width.length != 2 ||
            numberOr(width.first, 0) <= 0 ||
            numberOr(width.last, 65) > 64 ||
            numberOr(width.first, 0) > numberOr(width.last, 0))) {
      report([...path, 'halfWidth'], 'Check the half-width range for $name.');
    }
    fluid([...path, 'fluid'], name, t['fluid'] ?? 'water');
    _decoratorProblems(t, path, report);
  }
  final ponds = objectOrEmpty(hydro['ponds']),
      underground = objectOrEmpty(hydro['underground']);
  final pools = objectOrEmpty(underground['cavePools']),
      springs = objectOrEmpty(underground['caveSprings']);
  const poolPath = ['underground', 'cavePools'];
  for (final (name, obj, min, max, path) in [
    (
      'Ponds',
      objectOrEmpty(ponds['natural']),
      256,
      65536,
      ['ponds', 'natural'],
    ),
    ('Lakes', objectOrEmpty(hydro['lakes']), 65536, 4194304, ['lakes']),
    ('Cave pools', pools, 6, 400, poolPath),
  ]) {
    if (numberOr(obj['minArea'], min) > numberOr(obj['maxArea'], max)) {
      report([
        ...path,
        obj.containsKey('minArea') ? 'minArea' : 'maxArea',
      ], '$name minimum area exceeds the maximum.');
    }
  }
  _decoratorProblems(ponds, ['ponds'], report);
  fluid(['ponds', 'fluid'], 'Ponds', ponds['fluid'] ?? 'water');
  fluid([...poolPath, 'fluid'], 'Cave pools', pools['fluid'] ?? 'water');
  // These pairs are validated on import by Iris, including disabled
  // subfeatures when the dimension's hydrology is enabled.
  for (final setting in const [
    'ponds.freeboard',
    'ponds.seeded.radius',
    'ponds.seeded.depth',
    'ponds.seeded.channelSpacing',
    'underground.seaInlets.length',
    'underground.seaInlets.mouthHalfWidth',
    'underground.seaInlets.headHalfWidth',
    'underground.seaInlets.depth',
    'underground.grottos.radius',
    'underground.grottos.headroom',
    'underground.grottos.mouthWidth',
    'underground.grottos.length',
    'underground.cavePools.freeboard',
  ]) {
    final path = setting.split('.');
    dynamic pair = hydro;
    for (final field in path) {
      pair = objectOrEmpty(pair)[field];
    }
    if (pair == null) continue;
    final whole =
        !const {
          'mouthHalfWidth',
          'headHalfWidth',
          'mouthWidth',
        }.contains(path.last) &&
        setting != 'underground.grottos.radius';
    final allowZero = path.last == 'freeboard';
    if (pair is! List ||
        pair.length != 2 ||
        !pair.every(
          (v) =>
              v is num &&
              v.isFinite &&
              (!whole || v == v.truncate()) &&
              (allowZero ? v >= 0 : v > 0),
        ) ||
        pair.first > pair.last) {
      final kind = whole ? 'whole numbers' : 'numbers';
      report(
        path,
        'Choose two ${allowZero ? "nonnegative" : "positive"} $kind, minimum first.',
      );
    }
  }
  final density = hydro['density'] ?? 1;
  if (density is! num || !density.isFinite || density < 0 || density > 1) {
    report(['density'], 'Set water density between 0 and 1.');
  }
  final deep = pools['deepFluid'];
  if (deep is String && deep.trim().isNotEmpty) {
    fluid([...poolPath, 'deepFluid'], 'Deep pools', deep);
  }
  if (springs['enabled'] == true) {
    fluid(
      ['underground', 'caveSprings', 'fluid'],
      'Cave springs',
      springs['fluid'] ?? 'lava',
    );
  }
  final free = pools['freeboard'] ?? [0, 1];
  if (pools['enabled'] != false &&
      free is List &&
      free.length == 2 &&
      numberOr(free.last, 1) >= numberOr(pools['maxDepth'], 4)) {
    report([
      ...poolPath,
      pools.containsKey('freeboard') ? 'freeboard' : 'maxDepth',
    ], 'Cave pool freeboard must stay below maximum depth.');
  }
  if (policy != null) issues.addAll(waterPolicyProblems(policy, names));
  return issues;
}

/// A policy names fluid profiles provided by the dimension it runs in.
/// A shared biome can be valid in one dimension and broken in another.
List<WaterProblem> waterPolicyProblems(Json policy, Set<String> names) {
  final issues = <WaterProblem>[];
  void report(List<dynamic> path, String message) =>
      issues.add((trail: ['hydrologyPolicy', ...path], message: message));
  for (final key in ['rainfall', 'pondDensity']) {
    final n = policy[key];
    if (n != null && (n is! num || !n.isFinite || n < 0 || n > 16)) {
      report([key], 'Set $key between 0 and 16.');
    }
  }
  final wet = objectOrEmpty(policy['wetness']);
  final min = wet['min'] ?? 0, max = wet['max'] ?? 1;
  if (min is! num || !min.isFinite || min < 0 || min > 1) {
    report(['wetness', 'min'], 'Set minimum wetness between 0 and 1.');
  } else if (max is! num || !max.isFinite || max < 0 || max > 1) {
    report(['wetness', 'max'], 'Set maximum wetness between 0 and 1.');
  } else if (min > max) {
    report(['wetness', 'min'], 'Minimum wetness exceeds maximum wetness.');
  }
  final fluid = policy['fluid'];
  if (fluid != null && !names.contains(fluid)) {
    report(['fluid'], 'Area policy needs a fluid profile for $fluid.');
  }
  _decoratorProblems(policy, const [], report);
  return issues;
}

void _decoratorProblems(
  Json group,
  List<dynamic> trail,
  void Function(List<dynamic>, String) report,
) {
  final rows = group['decorators'];
  if (rows is! List) return;
  for (final (i, row) in rows.indexed) {
    if (row is! Json) continue;
    final path = [...trail, 'decorators', i];
    if (!const {
      'SEA_FLOOR',
      'SEA_SURFACE',
      'SHORE_LINE',
    }.contains(row['partOf'])) {
      report([
        ...path,
        'partOf',
      ], 'Place water plants on the bed, surface or shore.');
    }
    if (row['palette'] == null ||
        row['palette'] is List && row['palette'].isEmpty) {
      report([
        ...path,
        'palette',
      ], 'Choose at least one block for the water plant.');
    }
    if (row['forceBlock'] != null) {
      report([
        ...path,
        'forceBlock',
      ], 'Remove forceBlock to keep the ground that holds the water.');
    }
  }
}
