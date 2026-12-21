import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'pack.dart';

String rgbKey(int rgb) =>
    '#${(rgb & 0xffffff).toRadixString(16).toUpperCase().padLeft(6, "0")}';

class PngSource {
  final int depth, channels;
  final im.Image pixels;
  final Uint8List bytes;
  int get width => pixels.width;
  int get height => pixels.height;
  String get layout => switch (channels) {
    1 => 'Grayscale',
    3 => 'RGB',
    _ => 'RGBA',
  };
  List<String> get types => switch (channels) {
    1 => ['GRAYSCALE_HEIGHT', 'BINARY_MASK', 'GRAYSCALE_MASK'],
    3 => ['RGB_HEIGHT', 'COLOR_MAP'],
    _ => ['RGB_HEIGHT', 'COLOR_MAP', 'ALPHA_MASK'],
  };
  PngSource._(this.bytes, this.pixels, this.depth, this.channels);
  factory PngSource(Uint8List bytes) {
    if (bytes.length < 33) {
      throw const FormatException('Incomplete PNG header.');
    }
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(0) != 0x89504e47 ||
        header.getUint32(4) != 0x0d0a1a0a ||
        header.getUint32(8) != 13 ||
        header.getUint32(12) != 0x49484452) {
      throw const FormatException('Choose a PNG image.');
    }
    final w = header.getUint32(16), h = header.getUint32(20), depth = bytes[24];
    if (w < 1 || h < 1 || w > 16384 || h > 16384 || w * h > 16777216) {
      throw const FormatException(
        'Iris accepts up to 16,384 pixels per side and 16,777,216 total pixels.',
      );
    }
    final channels = switch (bytes[25]) {
      0 => 1,
      2 => 3,
      6 => 4,
      _ => 0,
    };
    if (channels == 0 || (depth != 8 && !(depth == 16 && channels == 1))) {
      throw const FormatException(
        'Image maps require 8 or 16-bit grayscale or 8-bit RGB or RGBA. Convert indexed images before import.',
      );
    }
    final pixels = im.decodePng(bytes, frame: 0);
    if (pixels == null || pixels.width != w || pixels.height != h) {
      throw const FormatException('Cannot decode this PNG.');
    }
    return PngSource._(bytes, pixels, depth, channels);
  }

  int rgb(int x, int y) {
    final p = pixels.getPixel(x, y);
    if (channels == 1) return (p.rNormalized * 255).round() * 0x010101;
    return (p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt();
  }

  double opacity(int x, int y) =>
      channels == 4 ? pixels.getPixel(x, y).aNormalized.toDouble() : 1;

  /// Keep the most frequent colours for large photographs without keeping
  /// an entry per pixel. Any source pixel can also be picked directly.
  late final Map<int, int> colours = _measure();
  int omitted = 0;
  Map<int, int> _measure() {
    final histogram = <int, int>{};
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final key = rgb(x, y);
        if (histogram.length >= 8192 && !histogram.containsKey(key)) {
          omitted++;
          continue;
        }
        histogram[key] = (histogram[key] ?? 0) + 1;
      }
    }
    final ordered = histogram.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(ordered);
  }
}

double _value(dynamic raw, double fallback) =>
    raw is num && raw.isFinite ? raw.toDouble() : fallback;
double _axis(dynamic pair, String key) =>
    pair is Map ? _value(pair[key], 0) : 0;
typedef PlanePoint = ({double x, double z});

class ImagePlacement {
  final double scale, x, z, sx, sz;
  final bool flipX, flipZ;
  final String rotation;
  ImagePlacement(Json map)
    : scale = math.max(1e-6, _value(map['blocksPerPixel'], 1)),
      x = _axis(map['origin'], 'x'),
      z = _axis(map['origin'], 'z'),
      sx = _axis(map['sourceOrigin'], 'x'),
      sz = _axis(map['sourceOrigin'], 'z'),
      flipX = map['mirrorX'] == true,
      flipZ = map['mirrorZ'] == true,
      rotation = '${map["rotation"] ?? "DEG_0"}';
  PlanePoint world(double px, double py) {
    final a = (px - sx) * (flipX ? -1 : 1), b = (py - sz) * (flipZ ? -1 : 1);
    final (u, v) = switch (rotation) {
      'DEG_90' => (-b, a),
      'DEG_180' => (-a, -b),
      'DEG_270' => (b, -a),
      _ => (a, b),
    };
    return (x: x + scale * u, z: z + scale * v);
  }

  // Match the multiply/add order of CompiledIrisImageMap. Reassociating
  // the translation can move a coordinate just below a NEAREST pixel edge.
  late final _matrix = _inverse();
  (double, double, double, double, double, double) _inverse() {
    final xx = (flipX ? -1.0 : 1.0) / scale, zz = (flipZ ? -1.0 : 1.0) / scale;
    final (a, b, c, d) = switch (rotation) {
      'DEG_90' => (0.0, xx, -zz, 0.0),
      'DEG_180' => (-xx, 0.0, 0.0, -zz),
      'DEG_270' => (0.0, -xx, zz, 0.0),
      _ => (xx, 0.0, 0.0, zz),
    };
    return (a, b, sx - a * x - b * z, c, d, sz - c * x - d * z);
  }

  PlanePoint image(double wx, double wz) {
    final (a, b, dx, c, d, dz) = _matrix;
    return (x: a * wx + b * wz + dx, z: c * wx + d * wz + dz);
  }
}

double _threshold(double n, double limit, double span) =>
    span <= 0 ? (n >= limit ? 1 : 0) : ((n - limit) / span).clamp(0, 1);

/// The stored source is never resampled or re-encoded. Calculations use its
/// raw channels and apply transformations in IrisImageMapCompiler order.
class ImageField {
  final PngSource source;
  final Json doc;
  final String type;
  final ImagePlacement placement;
  final diagnostics = <String>[];
  late final double min = _value(doc['minimumHeight'], -64);
  late final double max = _value(doc['maximumHeight'], 320);
  late final double shift = _value(doc['verticalOffset'], 0);
  late final double fallback = _value(doc['fallbackValue'], 0);
  late final double tolerance = _value(doc['colorTolerance'], 0);
  late final String bounds = '${doc['outOfBounds'] ?? 'FALLBACK'}';
  late final String sampling = '${doc['sampling'] ?? 'NEAREST'}';
  late final String alpha = '${doc['alpha'] ?? 'IGNORE'}';
  late final Map<int, String> legend = {
    if (doc['colors'] is Json)
      for (final e in (doc['colors'] as Json).entries)
        if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(e.key))
          int.parse(e.key.substring(1), radix: 16): '${e.value}',
  };
  final _matches = <int, String?>{};
  static const ambiguous = 'Ambiguous';
  int unknown = 0, conflicts = 0, transparent = 0;
  bool get categorical => type == 'COLOR_MAP';
  bool get heights => type.endsWith('_HEIGHT');
  late final Float32List _values;
  ImageField(this.source, this.doc)
    : type = '${doc['type'] ?? 'GRAYSCALE_HEIGHT'}',
      placement = ImagePlacement(doc) {
    if (!source.types.contains(type)) {
      throw FormatException(
        '$type is incompatible with ${source.layout} ${source.depth}-bit. Choose ${source.types.join(" or ")}.',
      );
    }
    if ((categorical || type == 'BINARY_MASK') && sampling != 'NEAREST') {
      diagnostics.add('$type needs NEAREST sampling.');
    }
    if (type == 'ALPHA_MASK' && alpha != 'IGNORE') {
      diagnostics.add('ALPHA_MASK needs alpha IGNORE.');
    }
    if (heights && max < min) {
      diagnostics.add('Maximum height is below minimum height.');
    }
    if (categorical) {
      if (legend.isEmpty) {
        diagnostics.add('Assign a target to at least one color.');
      }
      if ((bounds == 'FALLBACK' ||
              doc['unknownColor'] == 'FALLBACK' ||
              alpha == 'MASK' ||
              alpha == 'TRANSPARENT_IS_FALLBACK') &&
          '${doc['fallbackTarget'] ?? ''}'.trim().isEmpty) {
        diagnostics.add('Select a fallback target.');
      }
      _checkLegend();
    } else {
      _values = _decode();
    }
    if (transparent > 0 && alpha == 'ERROR') {
      diagnostics.add('$transparent pixels have transparency.');
    }
  }
  factory ImageField.load(Pack pack, String key) {
    final path = 'image-maps/$key.json';
    if (!pack.files.containsKey(path)) throw FormatException('Missing $path');
    final doc = pack.read(path);
    final raw = pack.files['images/${doc["source"]}.png'];
    if (raw == null) throw FormatException('Missing PNG for $key.');
    return ImageField(PngSource(raw), doc);
  }
  String? match(int rgb) {
    if (legend.containsKey(rgb)) return legend[rgb];
    if (tolerance <= 0) return null;
    if (_matches.containsKey(rgb)) return _matches[rgb];
    String? result;
    int square(int n) => n * n;
    for (final e in legend.entries) {
      final d =
          square((e.key >> 16) - (rgb >> 16)) +
          square(((e.key >> 8) & 255) - ((rgb >> 8) & 255)) +
          square((e.key & 255) - (rgb & 255));
      if (d > tolerance * tolerance) continue;
      if (result != null) {
        result = ambiguous;
        break;
      }
      result = e.value;
    }
    if (_matches.length < 16384) _matches[rgb] = result;
    return result;
  }

  void _checkLegend() {
    int partial = 0;
    for (int y = 0; y < source.height; y++) {
      for (int x = 0; x < source.width; x++) {
        final opacity = source.opacity(x, y);
        if (opacity < 1) {
          transparent++;
          if (alpha == 'MASK' && opacity > 0) partial++;
          if (opacity == 0 &&
              (alpha == 'MASK' || alpha == 'TRANSPARENT_IS_FALLBACK')) {
            continue;
          }
        }
        final hit = match(source.rgb(x, y));
        if (hit == null) {
          unknown++;
        } else if (hit == ambiguous) {
          conflicts++;
        }
      }
    }
    if (unknown > 0 && (doc['unknownColor'] ?? 'ERROR') == 'ERROR') {
      diagnostics.add('$unknown pixels have no target.');
    }
    if (conflicts > 0) {
      diagnostics.add('$conflicts pixels match multiple legend colors.');
    }
    if (partial > 0) {
      diagnostics.add(
        '$partial pixels have partial alpha. MASK requires binary alpha.',
      );
    }
  }

  Float32List _decode() {
    final w = source.width, h = source.height;
    final values = Float32List(w * h);
    final invert = doc['inverted'] == true,
        exp = _value(doc['curveExponent'], 1);
    final threshold = _value(doc['threshold'], .5),
        falloff = _value(doc['falloff'], 0);
    for (int j = 0; j < h; j++) {
      for (int i = 0; i < w; i++) {
        final a = source.opacity(i, j);
        if (a < 1) transparent++;
        if (a == 0 && alpha == 'TRANSPARENT_IS_FALLBACK') {
          values[j * w + i] = fallback;
          continue;
        }
        double v = switch (type) {
          'RGB_HEIGHT' => source.rgb(i, j) / 16777215.0,
          'ALPHA_MASK' => a,
          _ => source.pixels.getPixel(i, j).rNormalized.toDouble(),
        };
        if (invert) v = 1 - v;
        if (exp != 1) v = math.pow(v, exp).toDouble();
        if (type == 'BINARY_MASK') v = _threshold(v, threshold, falloff);
        if (alpha == 'MASK') v *= a;
        values[j * w + i] = v.clamp(0, 1);
      }
    }
    final radius = _value(doc['smoothingRadius'], 0).round().clamp(0, 32);
    if (radius > 0) {
      final buffer = Float32List(math.max(w, h));
      void smooth(int start, int n, int step) {
        for (int k = 0; k < n; k++) {
          buffer[k] = values[start + k * step];
        }
        double sum = 0;
        for (int k = -radius; k <= radius; k++) {
          sum += buffer[k.clamp(0, n - 1)];
        }
        for (int k = 0; k < n; k++) {
          values[start + k * step] = sum / (2 * radius + 1);
          sum +=
              buffer[math.min(n - 1, k + radius + 1)] -
              buffer[math.max(0, k - radius)];
        }
      }

      for (int j = 0; j < h; j++) {
        smooth(j * w, w, 1);
      }
      for (int i = 0; i < w; i++) {
        smooth(i, h, w);
      }
    }
    return values;
  }

  int _index(int p, int n) {
    if (p >= 0 && p < n) return p;
    switch (bounds) {
      case 'CLAMP':
        return p.clamp(0, n - 1);
      case 'REPEAT':
        return p % n;
      case 'MIRROR':
        final k = p % (2 * n);
        return k < n ? k : 2 * n - 1 - k;
      case 'ERROR':
        throw const FormatException('Sample falls outside the source.');
      default:
        return -1;
    }
  }

  double _cell(int x, int z) {
    final i = _index(x, source.width), j = _index(z, source.height);
    return i < 0 || j < 0 ? fallback : _values[j * source.width + i];
  }

  double height(double wx, double wz) {
    final value = min + (max - min) * sample(wx, wz) + shift;
    return doc['clamp'] == false || min > max ? value : value.clamp(min, max);
  }

  String? target(double wx, double wz) {
    final p = placement.image(wx, wz);
    final i = _index(p.x.floor(), source.width),
        j = _index(p.z.floor(), source.height);
    final fallback = doc['fallbackTarget']?.toString();
    if (i < 0 ||
        j < 0 ||
        (source.opacity(i, j) == 0 &&
            (alpha == 'MASK' || alpha == 'TRANSPARENT_IS_FALLBACK'))) {
      return fallback;
    }
    return match(source.rgb(i, j)) ??
        (doc['unknownColor'] == 'FALLBACK' ? fallback : null);
  }

  double sample(double wx, double wz) {
    if (categorical) {
      throw const FormatException('A color map has no scalar channel.');
    }
    final p = placement.image(wx, wz);
    final i = p.x.floor(), j = p.z.floor();
    final dx = p.x - i, dz = p.z - j;
    if (sampling == 'NEAREST' || dx == 0 && dz == 0) return _cell(i, j);
    double cubic(double a, double b, double c, double d, double t) =>
        .5 *
        (2 * b +
            (c - a) * t +
            (2 * a - 5 * b + 4 * c - d) * t * t +
            (-a + 3 * b - 3 * c + d) * t * t * t);
    double row(int z) => cubic(
      _cell(i - 1, z),
      _cell(i, z),
      _cell(i + 1, z),
      _cell(i + 2, z),
      dx,
    );
    if (sampling == 'BICUBIC') {
      return cubic(row(j - 1), row(j), row(j + 1), row(j + 2), dz).clamp(0, 1);
    }
    double line(int z) =>
        dx == 0 ? _cell(i, z) : _cell(i, z) * (1 - dx) + _cell(i + 1, z) * dx;
    return dz == 0 ? line(j) : line(j) * (1 - dz) + line(j + 1) * dz;
  }
}

List<String> imageApplications(String type) => [
  if (type.endsWith('_HEIGHT')) 'TERRAIN_HEIGHT',
  if (type.endsWith('_MASK')) 'MASK',
  if (type == 'COLOR_MAP') ...['SURFACE_BLOCK', 'REGION', 'BIOME'],
  'CUSTOM',
];

class MapBindings {
  final Json dimension;
  MapBindings(this.dimension);
  List get list =>
      dimension['imageMaps'] is List ? dimension['imageMaps'] : const [];
  Iterable<Json> get items => list.whereType<Json>();
  Json? binding(String key) => items.where((e) => e['key'] == key).firstOrNull;
  void add(String name, String map, String application) {
    if (name.trim().isEmpty || binding(name) != null) {
      throw const FormatException('Choose a unique binding key.');
    }
    if (!['MASK', 'CUSTOM'].contains(application) &&
        items.any((e) => e['application'] == application)) {
      throw FormatException(
        'This dimension already has a $application binding.',
      );
    }
    final list = dimension.putIfAbsent('imageMaps', () => <dynamic>[]);
    if (list is! List) {
      throw const FormatException('Invalid dimension imageMaps list.');
    }
    list.add(<String, dynamic>{
      'key': name,
      'map': map,
      'application': application,
    });
  }

  Iterable<Json> uses(String key) sync* {
    for (final binding in items) {
      if (binding['masks'] is List) {
        for (final mask in (binding['masks'] as List).whereType<Json>()) {
          if (mask['map'] == key) yield mask;
        }
      }
    }
  }

  void rename(String name, String next) {
    if (name == next) return;
    if (next.trim().isEmpty || binding(next) != null) {
      throw const FormatException('Choose a unique binding key.');
    }
    final current = binding(name);
    if (current == null) throw FormatException('Missing binding $name.');
    final incoming = uses(name).toList();
    current['key'] = next;
    for (final mask in incoming) {
      mask['map'] = next;
    }
  }

  void remove(String key) {
    if (uses(key).isNotEmpty) {
      throw const FormatException(
        'Remove the references to this mask before deleting it.',
      );
    }
    list.remove(binding(key));
    if (list.isEmpty) dimension.remove('imageMaps');
  }

  void applyMask(String name, String key) {
    final owner = binding(name);
    if (owner == null ||
        owner['application'] == 'MASK' ||
        binding(key)?['application'] != 'MASK') {
      throw const FormatException(
        'Choose an existing mask for a non-mask binding.',
      );
    }
    final masks = owner.putIfAbsent('masks', () => <dynamic>[]);
    if (masks is! List) {
      throw const FormatException('Expected masks to be a list.');
    }
    masks.add(<String, dynamic>{'map': key, 'operation': 'MULTIPLY'});
  }

  List<String> errors(Pack pack) {
    final result = <String>[];
    final names = <String>{}, roles = <String>{};
    for (final item in items) {
      final name = '${item['key'] ?? ''}',
          app = '${item['application'] ?? 'CUSTOM'}';
      if (name.isEmpty || !names.add(name)) {
        result.add('Each image-map binding needs a unique key. Check “$name”.');
      }
      if (!['MASK', 'CUSTOM'].contains(app) && !roles.add(app)) {
        result.add('Only one $app binding is allowed.');
      }
      final path = 'image-maps/${item['map']}.json';
      if (pack.files.containsKey(path)) {
        try {
          final data = pack.read(path);
          if (!imageApplications('${data['type'] ?? 'GRAYSCALE_HEIGHT'}')
              .contains(app)) {
            result.add('$path is incompatible with $app.');
          }
          if (data['outOfBounds'] == 'ERROR' &&
              dimension['worldBoundary'] == null) {
            result.add('$name needs a world boundary for ERROR sampling.');
          }
        } on FormatException {
          result.add('Cannot read $path.');
        }
      }
      if (item['masks'] is List) {
        for (final mask in item['masks']) {
          if (mask is! Json ||
              mask['map'] is! String ||
              binding(mask['map'])?['application'] != 'MASK') {
            result.add('$name needs a named MASK binding.');
          }
          if (app == 'MASK') {
            result.add('A MASK binding cannot use another mask.');
          }
        }
      }
    }
    return result;
  }
}

class MaskLayers {
  final List<(ImageField, Json)> layers = [];
  MaskLayers(Pack pack, MapBindings bindings, Json? binding) {
    final references = binding?['masks'];
    if (references is! List) return;
    final cache = <String, ImageField>{};
    for (final ref in references.whereType<Json>()) {
      final linked = bindings.binding('${ref['map']}');
      if (linked == null || linked['application'] != 'MASK') {
        throw FormatException('Unknown mask ${ref["map"]}.');
      }
      final key = '${linked['map']}';
      layers.add((
        cache.putIfAbsent(key, () => ImageField.load(pack, key)),
        ref,
      ));
    }
  }
  double weight(double x, double z) {
    double value = 1;
    for (final (map, ref) in layers) {
      double v = map.sample(x, z);
      if (ref['inverted'] == true) v = 1 - v;
      final limit = _value(ref['threshold'], 0),
          span = _value(ref['falloff'], 0);
      if (limit != 0 || span != 0) v = _threshold(v, limit, span);
      value = switch (ref['operation']) {
        'MINIMUM' => math.min(value, v),
        'MAXIMUM' => math.max(value, v),
        'ADD' => value + v,
        'SUBTRACT' => value - v,
        _ => value * v,
      };
      value = value.clamp(0, 1);
    }
    return value;
  }
}
