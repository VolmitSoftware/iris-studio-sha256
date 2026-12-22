import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'water.dart';

/// A shared, approximate surface plan for offline maps and terrain. Iris
/// computes real catchment and flow from the terrain on desktop.
typedef WaterColumn = ({
  int feature,
  int waterfallMinDrop,
  int depth,
  int inset,
  String fluid,
  Json? bed,
  WaterBank bank,
  List? decorators,
});

double _midpoint(dynamic range, double fallback) {
  if (range is! List || range.length != 2) return fallback;
  return (numberOr(range.first, fallback) + numberOr(range.last, fallback)) / 2;
}

class WaterSketch {
  final Json hydro;
  final List<Json> tiers;
  final Json ponds, seeded, natural;
  final banks = <Json, WaterBank>{};
  WaterSketch(this.hydro)
    : tiers = waterRows(hydro, 'tiers')
        ..sort(
          (a, b) => numberOr(
            a['minCatchment'],
            1500,
          ).compareTo(numberOr(b['minCatchment'], 1500)),
        ),
      ponds = objectOrEmpty(hydro['ponds']),
      seeded = objectOrEmpty(objectOrEmpty(hydro['ponds'])['seeded']),
      natural = objectOrEmpty(objectOrEmpty(hydro['ponds'])['natural']);

  WaterColumn column(
    Json scope,
    Json section,
    int feature,
    num depth,
    num inset,
  ) {
    final fluid = scope['fluid'] ?? section['fluid'] ?? 'water';
    final materials = objectOrEmpty(section['materials']);
    final bed = materials['bed'];
    final plants = scope['decorators'] ?? section['decorators'];
    return (
      feature: feature,
      waterfallMinDrop: math.max(
        2,
        numberOr(section['waterfallMinDrop'], 6).round(),
      ),
      depth: depth.round().clamp(1, 128),
      inset: inset.round().clamp(0, 64),
      fluid: fluid is String ? fluid : 'water',
      bed: bed is Json ? bed : null,
      decorators: plants is List && plants.isNotEmpty ? plants : null,
      bank: banks.putIfAbsent(
        section,
        () => WaterBank(section, materials, section == ponds),
      ),
    );
  }

  WaterColumn? channel(Json scope, double distance, double detail, num wet) {
    final rain = numberOr(scope['rainfall'], 1) * wet;
    if (rain <= 0 || scope['streams'] == 'BLOCK' || distance >= 64) return null;
    final catchment = 900 * math.pow(900, detail) * rain;
    final index = tiers.lastIndexWhere(
      (t) => numberOr(t['minCatchment'], 1500) <= catchment,
    );
    if (index < 0) return null;
    final tier = tiers[index];
    final widths = tier['halfWidth'];
    final valid = widths is List && widths.length == 2;
    final min = (valid ? numberOr(widths[0], .5) : .5).clamp(.1, 64);
    final max = (valid ? numberOr(widths[1], 2) : 2).clamp(min, 64);
    final width =
        (min + numberOr(tier['widthFactor'], 1) * math.sqrt(catchment / 2500))
            .clamp(min, max);
    if (distance >= width) return null;
    final feature = switch (tier['name']) {
      'stream' => 1,
      'river' => 2,
      'major' || 'major_river' => 5,
      _ =>
        index == 0
            ? 1
            : index == tiers.length - 1
            ? 5
            : 2,
    };
    final depth =
        width *
        numberOr(tier['depthRatio'], .4) *
        (1 - math.pow(distance / width, 2));
    return column(scope, tier, feature, depth, numberOr(tier['inset'], 1));
  }

  WaterColumn? basin(Json scope, double value, num wet) {
    if (scope['ponds'] == 'BLOCK' || wet <= 0) return null;
    final density = numberOr(scope['pondDensity'], 1) * wet;
    if (density <= 0) return null;
    final shore = objectOrEmpty(ponds['shore']);
    final depth = numberOr(shore['maxDepth'], 8);
    final zoned =
        objectOrEmpty(hydro['climate'])['enabled'] == true &&
        scope['climateZones'] != false;
    final moisture = zoned ? wet : numberOr(scope['rainfall'], 1).clamp(0, 1);
    final inset =
        _midpoint(ponds['freeboard'], 2) +
        numberOr(ponds['dryDrawdown'], 6) * (1 - moisture);
    if (value > .92 && objectOrEmpty(hydro['lakes'])['enabled'] != false) {
      return column(scope, ponds, 4, depth * (value - .92) / .08, inset);
    }
    if (natural['enabled'] != false &&
        value >
            1 - (.08 * density * numberOr(natural['keep'], 1)).clamp(0, .25)) {
      return column(scope, ponds, 3, numberOr(natural['minDepth'], 2), inset);
    }
    final radius = _midpoint(seeded['radius'], 15);
    final cutoff =
        (.11 * density * numberOr(seeded['density'], 4) / 4 * radius / 15)
            .clamp(0, .4);
    if (seeded['enabled'] == false || value >= cutoff) return null;
    return column(
      scope,
      ponds,
      3,
      math.min(depth, _midpoint(seeded['depth'], 5.5)) * (1 - value / cutoff),
      inset,
    );
  }
}

Map<String, String> _seams(Json hydro) => <String, String>{
  for (final row in waterRows(hydro, 'fluids'))
    if (row['seam'] is String && row['seam'].isNotEmpty)
      '${row["name"] ?? "water"}': row['seam'],
};

/// Preserve the basin identity at a pond edge. The upstream channel
/// sets the split between a cascade and a waterfall. One block is a riffle.
int dropFeature(WaterColumn upstream, WaterColumn landing, int drop) {
  bool basin(int id) => id == 3 || id == 4;
  if (drop < 2 || basin(landing.feature) || basin(upstream.feature)) {
    return landing.feature;
  }
  return drop >= upstream.waterfallMinDrop ? 7 : 6;
}

/// The highest cardinal neighbor spills into a lower wet column. Read
/// original profiles before sealing, so a crust on the landing does not
/// replace the falling water. Each drop stops at the source waterline.
typedef WaterFall = ({int source, String fluid});

Map<int, WaterFall> sketchFalls(
  List<WaterColumn?> courses,
  Int32List water,
  Json hydro, {
  double scale = 1,
}) {
  final seams = _seams(hydro);
  final falls = <int, WaterFall>{};
  final width = math.sqrt(courses.length).round();
  final step = (1 / scale).round().clamp(1, width);
  final stride = step * width;
  for (int i = 0; i < courses.length; i++) {
    final landing = courses[i];
    if (landing == null) continue;
    var source = i;
    void consider(int j) {
      if (courses[j] != null && water[j] > water[source]) source = j;
    }

    final x = i % width;
    if (x + step < width) consider(i + step);
    if (x >= step) consider(i - step);
    if (i + stride < courses.length) consider(i + stride);
    if (i >= stride) consider(i - stride);
    if (source == i) continue;
    final fluid = courses[source]!.fluid;
    falls[i] = (
      source: source,
      fluid: fluid == landing.fluid ? fluid : seams[fluid] ?? fluid,
    );
  }
  return falls;
}

/// Keep the feature and its measurements intact when the material changes.
/// Iris seals all eight contacts and spreads at most one more block. Sketch
/// spread uses a stable world-coordinate sample, independent of camera order.
void sealWaterEdges(
  List<WaterColumn?> courses,
  Int32List water,
  Int32List ground,
  Json hydro,
  int seed,
  num left,
  num top, {
  double scale = 1,
}) {
  final seams = _seams(hydro);
  if (seams.isEmpty) return;
  final width = math.sqrt(courses.length).round();
  final contact = Uint8List(courses.length);
  final radius = (1 / scale).round().clamp(1, width);
  bool touches(int i, String fluid, String seam, bool spread) {
    final x = i % width, z = i ~/ width;
    for (
      int dz = -math.min(z, radius);
      dz <= math.min(width - 1 - z, radius);
      dz++
    ) {
      for (
        int dx = -math.min(x, radius);
        dx <= math.min(width - 1 - x, radius);
        dx++
      ) {
        final j = i + dz * width + dx;
        final other = courses[j]?.fluid;
        if (spread) {
          if (contact[j] == 1 && other == fluid) return true;
        } else if (other == null
            ? water[j] > ground[j]
            : other != fluid && other != seam) {
          return true;
        }
      }
    }
    return false;
  }

  for (int i = 0; i < courses.length; i++) {
    final name = courses[i]?.fluid;
    final seam = seams[name];
    if (seam != null && touches(i, name!, seam, false)) contact[i] = 1;
  }
  for (int i = 0; i < courses.length; i++) {
    final c = courses[i];
    if (c == null) continue;
    final seam = seams[c.fluid];
    if (seam == null) continue;
    if (contact[i] == 0) {
      final hash =
          seed ^
          ((left + (i % width) * scale).floor() * 73856093) ^
          ((top + (i ~/ width) * scale).floor() * 19349663);
      if ((hash & 0xffff) >= .6 * 65536 || !touches(i, c.fluid, seam, true)) {
        continue;
      }
      contact[i] = 2;
    }
  }
  for (int i = 0; i < courses.length; i++) {
    if (contact[i] == 0) continue;
    final c = courses[i]!;
    courses[i] = (
      feature: c.feature,
      waterfallMinDrop: c.waterfallMinDrop,
      depth: c.depth,
      inset: c.inset,
      fluid: seams[c.fluid]!,
      bed: c.bed,
      bank: c.bank,
      decorators: null,
    );
  }
}

/// Match the transition in Iris HydrologySettings.Climate before applying
/// the policy bounds. A zero transition uses a hard threshold.
double zoneWetness(num value, num dry, num transition, num dryRain) {
  if (dry <= 0) return 1;
  if (transition <= 0) return value < dry ? dryRain.toDouble() : 1;
  final t = ((value - dry) / transition + .5).clamp(0.0, 1.0);
  return dryRain + (1 - dryRain) * t * t * (3 - 2 * t);
}

/// Connected ponds and lakes share a waterline, even when the sampled
/// terrain slopes. Cut to the lowest head so the downhill rim holds water.
/// Channels keep their own gradients and do not join separate basins.
Future<void> levelBasins(
  List<WaterColumn?> courses,
  Int32List water,
  Int32List ground,
  bool Function() active,
) async {
  final width = math.sqrt(courses.length).round();
  final visited = Uint8List(courses.length);
  final queue = Int32List(courses.length);
  var count = 0;
  void visit(int index) {
    if (visited[index] != 0) return;
    visited[index] = 1;
    final feature = courses[index]?.feature;
    if (feature == 3 || feature == 4) queue[count++] = index;
  }

  for (int i = 0; i < courses.length; i++) {
    if (visited[i] != 0) continue;
    count = 0;
    visit(i);
    if (count == 0) continue;
    var head = water[i];
    for (int j = 0; j < count; j++) {
      if (j > 0 && j % 16384 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) throw const FormatException('Estimate cancelled');
      }
      final k = queue[j];
      head = math.min(head, water[k]);
      if (k >= width) visit(k - width);
      if (k + width < courses.length) visit(k + width);
      if (k % width > 0) visit(k - 1);
      if (k % width < width - 1) visit(k + 1);
    }
    for (int j = 0; j < count; j++) {
      final k = queue[j];
      water[k] = head;
      ground[k] = math.max(0, head - courses[k]!.depth);
    }
  }
}

class WaterBank {
  final int width, depth;
  final Object? style;
  final Json? shore, bank;
  WaterBank(Json section, Json materials, bool pond)
    : width =
          (pond
                  ? numberOr(objectOrEmpty(section['shore'])['taper'], 14)
                  : numberOr(section['bankBand'], 0))
              .round()
              .clamp(0, 64),
      depth = numberOr(materials['shoreDepth'], 2).round().clamp(1, 8),
      style = section['bankStyle'],
      shore = materials['shore'] is Json ? materials['shore'] : null,
      bank = materials['bank'] is Json ? materials['bank'] : null;
}

/// Propagate the nearest wet column in two sweeps. A 64-block bank costs
/// the same as a narrow shore, with no per-column neighborhood search.
Future<void> sketchBanks(
  List<WaterColumn?> courses,
  Int32List water,
  Int32List ground,
  Json hydro,
  bool Function() active, {
  required double scale,
  void Function(int index, Json palette, int depth)? paint,
  void Function(int index, List decorators)? shorePlants,
  void Function(int index, double distance)? shoreBiome,
}) async {
  final width = math.sqrt(courses.length).round();
  final near = Int32List(courses.length)..fillRange(0, courses.length, -1);
  // Compare squared pixel distances during propagation, then convert to
  // blocks once per bank. At close zoom 64 blocks can span the whole map.
  final limitPixels = (64 / scale).ceil().clamp(1, width * 2);
  final distance = Uint32List(courses.length)
    ..fillRange(0, courses.length, limitPixels * limitPixels + 1);
  void relax(int i, int other, int x, int z) {
    if (distance[other] >= distance[i]) return;
    final source = near[other];
    if (source < 0) return;
    final dx = source % width - x, dz = source ~/ width - z;
    final d = dx * dx + dz * dz;
    if (d < distance[i]) {
      distance[i] = d;
      near[i] = source;
    }
  }

  for (final step in [1, -1]) {
    for (int z = step > 0 ? 0 : width - 1; z >= 0 && z < width; z += step) {
      if (z % 128 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) throw const FormatException('Estimate cancelled');
      }
      for (int x = step > 0 ? 0 : width - 1; x >= 0 && x < width; x += step) {
        final i = z * width + x;
        if (courses[i] != null) {
          distance[i] = 0;
          near[i] = i;
          continue;
        }
        if (x - step >= 0 && x - step < width) relax(i, i - step, x, z);
        final row = i - width * step;
        if (row < 0 || row >= near.length) continue;
        relax(i, row, x, z);
        if (x > 0) relax(i, row - 1, x, z);
        if (x < width - 1) relax(i, row + 1, x, z);
      }
    }
  }
  final slope = numberOr(
    objectOrEmpty(hydro['deformation'])['bankSlope'],
    .2,
  ).clamp(0, 4);
  for (int i = 0; i < near.length; i++) {
    if (near[i] < 0 || distance[i] == 0 || ground[i] < water[i]) continue;
    final source = courses[near[i]]!;
    final profile = source.bank;
    final band = profile.width;
    final blocks = math.sqrt(distance[i]) * scale;
    if (blocks <= 31) shoreBiome?.call(i, blocks);
    final inside = blocks <= band;
    if ((inside || blocks <= 2) && source.decorators != null) {
      shorePlants?.call(i, source.decorators!);
    }
    if (inside) {
      final u = blocks / band;
      final level = water[near[i]];
      final rise = math.max(0, ground[i] - level);
      final curve = bankCurve(profile.style, u);
      final limit = math.min(rise, band * slope);
      final cut = (limit * curve + (rise - limit) * u * u).round();
      ground[i] = math.min(ground[i], level + cut);
    }
    if (blocks <= 2) {
      if (profile.shore case final shore?) paint?.call(i, shore, profile.depth);
    } else if (inside && profile.bank != null) {
      paint?.call(i, profile.bank!, 1);
    }
  }
}
