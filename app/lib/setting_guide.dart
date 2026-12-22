import 'dart:math' as math;

import 'atlas.dart';
import 'creation.dart';
import 'pack.dart';
import 'schema.dart';

/// RFC 6901 paths are unambiguous even for list indices and extension keys.
String settingPointer(Iterable<dynamic> steps) => steps
    .map((s) => '/${s.toString().replaceAll('~', '~0').replaceAll('/', '~1')}')
    .join();

/// Suggested slider limits are independent of the schema's accepted values.
/// Explicit entries outside the suggested window stay editable and unchanged.
class SettingScale {
  final num low, high;
  final bool integer, suggested;
  final Map<String, num> examples;
  final String unit;
  const SettingScale._(
    this.low,
    this.high,
    this.integer,
    this.suggested,
    this.examples,
    this.unit,
  );

  static SettingScale? forField(
    String type,
    List<dynamic> trail,
    dynamic key,
    Json schema,
    Json doc, {
    required bool advanced,
    Pack? pack,
  }) {
    if (!['integer', 'number'].contains(schema['type']) ||
        schema['const'] != null ||
        (schema['enum'] as List? ?? []).isNotEmpty) {
      return null;
    }
    final integer = schema['type'] == 'integer';
    final min = schema['minimum'] as num?, max = schema['maximum'] as num?;
    num? low = min, high = max;
    final examples = <String, num>{};
    String unit = '';
    final root = trail.isEmpty;
    final dimension = type == 'dimensions' && root;
    final region = type == 'regions' && root;
    final generator = type == 'generators';
    // Keep the same examples and units even with full schema ranges.
    {
      if (dimension && key == 'landChance') {
        for (final base in [
          Foundation.islands,
          Foundation.standard,
          Foundation.continental,
        ]) {
          examples[base.title] = base.chance;
        }
      } else if (dimension && key == 'fluidHeight') {
        final world = WorldHeight.read(doc, pack);
        if (world.boundsIssue != null || world.minSea > world.maxSea) {
          return null;
        }
        low = world.minSea;
        high = world.maxSea;
        unit = 'Y';
        for (final base in [Foundation.underworld, Foundation.standard]) {
          examples[base.title] = base.sea;
        }
      } else if (dimension && key == 'continentZoom') {
        low = .1;
        high = 4;
        unit = '×';
        for (final base in [
          Foundation.islands,
          Foundation.standard,
          Foundation.continental,
        ]) {
          examples[base.title] = base.scale;
        }
      } else if (dimension &&
              [
                'biomeZoom',
                'landZoom',
                'seaZoom',
                'regionZoom',
                'allObjectScaleFactor',
              ].contains(key) ||
          region &&
              [
                'landBiomeZoom',
                'shoreBiomeZoom',
                'seaBiomeZoom',
                'caveBiomeZoom',
              ].contains(key) ||
          generator && key == 'zoom' ||
          root && type == 'image-maps' && key == 'blocksPerPixel') {
        low = .1;
        high = 4;
        unit = '×';
        examples.addAll({'Half': .5, 'Normal': 1, 'Double': 2});
      } else if (generator && key == 'exponent' ||
          root && type == 'image-maps' && key == 'curveExponent') {
        low = .25;
        high = 4;
        examples.addAll({'Lift lows': .5, 'Linear': 1, 'Sharpen peaks': 2});
      } else if (generator && key == 'opacity') {
        low = 0;
        high = 1;
      } else if (generator && key == 'octaves') {
        low = 1;
        high = 8;
        examples.addAll({'1': 1, '3': 3, '5': 5, '8': 8});
      } else if (type == 'procedural' && root && key == 'variants') {
        low = 1;
        high = 16;
        examples.addAll({'1': 1, '6': 6, '12': 12, '16': 16});
      } else if (type == 'structures' && root && key == 'maxDepth') {
        low = 1;
        high = 8;
      } else if (trail.length == 1 &&
          trail.first == 'hydrologyPolicy' &&
          ['rainfall', 'pondDensity'].contains(key)) {
        low = 0;
        high = 3;
      }
      if (low == 0 && high == 1 && !integer) {
        unit = '%';
        if (examples.isEmpty) {
          examples.addAll({'25%': .25, '50%': .5, '75%': .75});
        }
      }
    }
    if (advanced) {
      low = min ?? low;
      high = max ?? high;
    }
    if (low == null || high == null) return null;
    final a = math.max(low, min ?? low), b = math.min(high, max ?? high);
    if (!a.isFinite || !b.isFinite || a >= b || !(b - a).isFinite) return null;
    examples.removeWhere((_, v) => v < a || v > b);
    return SettingScale._(a, b, integer, a != min || b != max, examples, unit);
  }

  num fromSlider(double value) =>
      (integer ? value.round() : double.parse(value.toStringAsPrecision(5)))
          .clamp(low, high);
  String display(num n) {
    final value = unit == '%' ? n * 100 : n;
    final text = value == value.truncateToDouble()
        ? '${value.toInt()}'
        : '${double.parse(value.toStringAsPrecision(5))}';
    return unit == 'Y' ? 'Y $text' : '$text$unit';
  }
}

/// A preview changes only the selected branch. The original resource and all
/// other files remain untouched until the author applies the candidate.
Json withSetting(Json doc, List<dynamic> steps, num value) {
  dynamic update(dynamic node, int depth) {
    if (depth == steps.length) return value;
    final k = steps[depth];
    final dynamic result = node is List
        ? List<dynamic>.of(node)
        : Json.of(node);
    result[k] = update(node[k], depth + 1);
    return result;
  }

  return update(doc, 0);
}

String? numericIssue(Json schema, dynamic value) {
  if (!['integer', 'number'].contains(schema['type'])) return null;
  final options = schema['enum'];
  if (options is List && options.isNotEmpty && !options.contains(value)) {
    return 'Choose one of ${options.join(", ")}.';
  }
  if (value is! num || !value.isFinite) {
    return 'Enter a valid ${schema["type"]}.';
  }
  if (schema['type'] == 'integer' && value.truncateToDouble() != value) {
    return 'Enter a whole number.';
  }
  try {
    Schemas.parse('$value', 'number', schema);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}
