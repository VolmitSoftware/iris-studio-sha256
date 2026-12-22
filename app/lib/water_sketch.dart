import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'water.dart';

/// A shared, approximate surface plan for offline maps and terrain. Iris
/// computes real catchment and flow from the terrain on desktop.
typedef WaterColumn = ({
  int feature,
  int depth,
  int inset,
  Json? fluid,
  Json? bed,
  WaterBank bank,
});

double _midpoint(dynamic range, double fallback) {
  if (range is! List || range.length != 2) return fallback;
  return (numberOr(range.first, fallback) + numberOr(range.last, fallback)) / 2;
}

class WaterSketch {
  final Json hydro;
  final List<Json> tiers;
  final Map<String, Json?> profiles;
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
      profiles = {
        for (final row in waterRows(hydro, 'fluids'))
          if (row['name'] is String)
            row['name'] as String: objectOrEmpty(row['palette']),
      },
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
    return (
      feature: feature,
      depth: depth.round().clamp(1, 128),
      inset: inset.round().clamp(0, 64),
      fluid: profiles[fluid],
      bed: bed is Json ? bed : null,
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
  bool Function() active,
  void Function(int index, Json palette, int depth) paint,
) async {
  final width = math.sqrt(courses.length).round();
  final near = Int32List(courses.length)..fillRange(0, courses.length, -1);
  final distance = Uint16List(courses.length)
    ..fillRange(0, courses.length, 64 * 64 + 1);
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
    final profile = courses[near[i]]!.bank;
    final band = profile.width;
    final inside = distance[i] <= band * band;
    if (inside) {
      final u = math.sqrt(distance[i]) / band;
      final level = water[near[i]];
      final rise = math.max(0, ground[i] - level);
      final curve = bankCurve(profile.style, u);
      final limit = math.min(rise, band * slope);
      final cut = (limit * curve + (rise - limit) * u * u).round();
      ground[i] = math.min(ground[i], level + cut);
    }
    if (distance[i] <= 4) {
      if (profile.shore case final shore?) paint(i, shore, profile.depth);
    } else if (inside && profile.bank != null) {
      paint(i, profile.bank!, 1);
    }
  }
}
