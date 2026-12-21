import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'expression.dart';
import 'host.dart';
import 'image_map.dart';
import 'pack.dart';
import 'schema.dart';

/// These tiles come from real Iris samples at a fixed seed. The draft uses
/// offsets into them for a responsive sketch between native renders.
class NoiseAtlas {
  final Archive archive;
  NoiseAtlas(Uint8List? bytes)
    : archive = bytes == null ? Archive() : ZipDecoder().decodeBytes(bytes);
  List<String> get names => [for (final f in archive) f.name];
  final _icons = <String, Uint8List>{};
  Uint8List icon(String name) => _icons.putIfAbsent(name, () {
    final tile = archive.findFile(name)!.content;
    final size = math.sqrt(tile.length).round();
    return NoiseGrid(
      Float32List.fromList([for (final v in tile) v / 255]),
      size,
    ).image();
  });
  Sample source(String style, int salt) {
    final file = archive.findFile(style);
    if (file == null) throw FormatException('No offline sample for $style.');
    final tile = file.content;
    final n = math.sqrt(tile.length).round();
    final ox = n / 2 + (salt * 17).remainder(n ~/ 3),
        oz = n / 2 + (salt * 23).remainder(n ~/ 3);
    double reflect(double v) {
      final t = v % (2 * n - 2);
      return t < n - 1 ? t : (2 * n - 2) - t;
    }

    return (x, z) {
      final a = reflect(ox + x * n / 512), b = reflect(oz + z * n / 512);
      if (!a.isFinite || !b.isFinite) return double.nan;
      final i = math.min(a.floor(), n - 2), j = math.min(b.floor(), n - 2);
      final dx = a - i, dz = b - j;
      final k = j * n + i;
      return ((tile[k] * (1 - dx) + tile[k + 1] * dx) * (1 - dz) +
              (tile[k + n] * (1 - dx) + tile[k + n + 1] * dx) * dz) /
          255;
    };
  }
}

const noiseTemplates = {
  'Continents': [
    {
      'style': {'style': 'IRIS', 'zoom': 5.5},
      'seed': 411,
    },
    {
      'style': {'style': 'PERLIN'},
      'opacity': .23,
      'seed': 897,
    },
  ],
  'Ridges': [
    {
      'style': {'style': 'SIMPLEX', 'zoom': 2},
      'seed': 351,
      'sinCentered': true,
      'exponent': 3,
    },
  ],
  'Valleys': [
    {
      'style': {'style': 'FRACTAL_FBM_SIMPLEX'},
      'seed': 513,
      'negative': true,
      'exponent': 1.7,
    },
  ],
  'Dunes': [
    {
      'style': {'style': 'SIMPLEX', 'zoom': .7},
      'seed': 147,
      'bezier': true,
      'sinCentered': true,
    },
  ],
  'Eroded cliffs': [
    {
      'style': {'style': 'CELLULAR_HEIGHT', 'zoom': 2},
      'seed': 39,
      'fracture': [
        {
          'seed': 86,
          'style': {'style': 'PERLIN'},
          'zoom': .6,
        },
      ],
    },
    {
      'style': {'style': 'SIMPLEX'},
      'seed': 202,
      'opacity': .17,
    },
  ],
};

class NoiseGraph {
  final Json doc;
  NoiseGraph(this.doc);
  static const root = 'composite';
  static List<dynamic> trail(List<int> indices) => [
    for (final (i, index) in indices.indexed) ...[
      i == 0 ? root : 'fracture',
      index,
    ],
  ];
  dynamic at(List<int> indices) {
    dynamic value = doc;
    for (final key in trail(indices)) {
      if (value is Map && key is String) {
        value = value[key];
      } else if (value is List &&
          key is int &&
          key >= 0 &&
          key < value.length) {
        value = value[key];
      } else {
        return null;
      }
    }
    return value;
  }

  Iterable<List<int>> nodes([List<int> parent = const []]) sync* {
    final holder = at(parent);
    if (holder is! Json) return;
    final entries = holder[parent.isEmpty ? root : 'fracture'];
    if (entries is! List) return;
    for (int i = 0; i < entries.length; i++) {
      final node = [...parent, i];
      yield node;
      yield* nodes(node);
    }
  }

  List _list(List<int> parent) {
    final owner = at(parent);
    if (owner is! Json) throw const FormatException('Select a layer to edit.');
    final value = owner.putIfAbsent(
      parent.isEmpty ? root : 'fracture',
      () => <dynamic>[],
    );
    if (value is! List) {
      throw const FormatException('Expected a noise layer list.');
    }
    return value;
  }

  List<int> add(List<int> parent, Json layer) {
    final entries = _list(parent);
    entries.add(Schemas.copy(layer));
    return [...parent, entries.length - 1];
  }

  List<int> move(
    List<int> indices,
    int delta, {
    bool duplicate = false,
    bool remove = false,
  }) {
    final parent = indices.sublist(0, indices.length - 1);
    final list = _list(parent);
    final at = indices.last;
    final item = list[at];
    if (!duplicate) list.removeAt(at);
    if (remove) {
      if (list.isEmpty) {
        this.at(parent).remove(parent.isEmpty ? root : 'fracture');
        return parent;
      }
      return [...parent, math.min(list.length - 1, at)];
    }
    final next = (at + delta).clamp(0, list.length);
    list.insert(next, duplicate ? Schemas.copy(item) : item);
    return [...parent, next];
  }

  void replace(String template) {
    final list = noiseTemplates[template];
    if (list == null) throw FormatException('Unknown template $template');
    doc[root] = Schemas.copy(list);
  }

  static String label(dynamic layer) {
    if (layer is! Map) return '$layer';
    final source = layer['style'];
    return source is Map
        ? '${source["expression"] ?? source["imageMap"] ?? source["style"] ?? "FLAT"}'
        : '${source ?? "IRIS"}';
  }
}

class NoiseSketch {
  final Pack pack;
  final NoiseAtlas atlas;
  final int seed;
  NoiseSketch(this.pack, this.atlas, this.seed);
  Json _object(dynamic value) {
    if (value is Json) return value;
    if (value is String &&
        value.startsWith('snippet/') &&
        pack.files.containsKey('$value.json')) {
      return pack.read('$value.json');
    }
    throw FormatException('Unresolved noise source $value.');
  }

  double number(Json obj, String name, [double fallback = 0]) {
    final value = obj[name];
    return value is num && value.isFinite ? value.toDouble() : fallback;
  }

  double _zoom(Json item) => math.max(.00001, number(item, 'zoom', 1));
  Sample _formula(Json doc) {
    final vars = <String, Sample>{};
    for (final item in doc['variables'] is List ? doc['variables'] : const []) {
      final v = _object(item);
      if (v['name'] is! String) continue;
      if (v.containsKey('styleValue') ||
          v.containsKey('engineValue') ||
          v.containsKey('engineStreamValue')) {
        throw const FormatException(
          'Sample this expression with Iris to include its streams.',
        );
      }
      final value = number(v, 'staticValue', -1);
      vars[v['name']] = (_, _) => value;
    }
    return Formula('${doc["expression"] ?? ""}', vars).parse();
  }

  Sample _source(Json style, int seed, int depth) {
    if (depth > 18) {
      throw const FormatException(
        'Sample deep or recursive sources with Iris.',
      );
    }
    final expr = style['expression'];
    final Sample base;
    if (expr is String) {
      if (!pack.files.containsKey('expressions/$expr.json')) {
        throw FormatException('Missing expression $expr.');
      }
      base = _formula(pack.read('expressions/$expr.json'));
    } else if (style['imageMap'] != null) {
      final image = ImageField.load(pack, '${style['imageMap']}');
      if (image.categorical || image.bounds == 'ERROR') {
        throw const FormatException(
          'Choose a scalar image map with a safe out-of-bounds mode.',
        );
      }
      base = image.sample;
    } else {
      base = atlas.source('${style["style"] ?? "FLAT"}', seed);
    }
    final zoom = _zoom(style), power = number(style, 'exponent', 1);
    final warp = style['fracture'] == null ? null : _object(style['fracture']);
    final sample = warp == null ? null : _source(warp, seed + 53, depth + 1);
    final multiplier = warp == null ? 0 : number(warp, 'multiplier', 1);
    return (x, z) {
      final offset = sample == null ? 0 : (sample(x, z) - .5) * multiplier;
      final value = base((x + offset) / zoom, (z + offset) / zoom);
      return power == 1
          ? value
          : value.sign * math.pow(value.abs(), power).toDouble();
    };
  }

  Sample _layer(Json layer, int salt, int depth) {
    if (depth > 18) {
      throw const FormatException('Sample deeply nested layers with Iris.');
    }
    final oy = number(layer, 'offsetY');
    if (layer['enabled'] == false) return (_, _) => oy;
    final s = salt + number(layer, 'seed').round();
    final style = layer['style'] == null
        ? <String, dynamic>{'style': 'IRIS'}
        : _object(layer['style']);
    final source = _source(style, s, depth);
    final frequency = _zoom(layer);
    final ox = number(layer, 'offsetX'), oz = number(layer, 'offsetZ');
    final octaves = number(layer, 'octaves', 1).round().clamp(1, 16);
    final opacity = number(layer, 'opacity', 1),
        exponent = number(layer, 'exponent', 1);
    final warps = <Sample>[
      if (layer['fracture'] is List)
        for (final w in layer['fracture']) _layer(_object(w), s, depth + 1),
    ];
    final negative = layer['negative'] == true,
        bezier = layer['bezier'] == true,
        parametric = layer['parametric'] == true,
        sin = layer['sinCentered'] == true;
    return (x, z) {
      x = x / frequency + ox;
      z = z / frequency + oz;
      for (final w in warps) {
        final shift = (w(x, z) - .5) * 52;
        x += shift;
        z += shift;
      }
      double y = source(x, z), total = 1;
      for (int i = 1; i < octaves; i++) {
        final scale = 1 << i;
        y += source(x * scale, z * scale) / scale;
        total += 1 / scale;
      }
      y *= opacity / total;
      if (negative) y = opacity - y;
      if (exponent != 1) y = y.sign * math.pow(y.abs(), exponent).toDouble();
      y += oy;
      if (parametric) y = y * y / (y * y + (1 - y) * (1 - y));
      if (bezier) y = y * y * (3 - 2 * y);
      if (sin) y = math.sin(y * math.pi);
      return y;
    };
  }

  Sample _generator(Json doc, List<int>? solo) {
    final s = seed - 1337 + number(doc, 'seed', 1).round();
    if (solo != null && solo.isNotEmpty) {
      return _layer(_object(NoiseGraph(doc).at(solo)), s, 0);
    }
    final parts = <Sample>[];
    double weight = 0;
    if (doc['composite'] is List) {
      for (final item in doc['composite']) {
        final layer = _object(item);
        parts.add(_layer(layer, s, 0));
        weight += number(layer, 'opacity', 1);
      }
    }
    final mult = doc['multiplicitive'] == true;
    final power = number(doc, 'exponent', 1), gain = number(doc, 'opacity', 1);
    final zoom = _zoom(doc),
        ox = number(doc, 'offsetX'),
        oz = number(doc, 'offsetZ');
    final steps = number(doc, 'cliffHeightMax');
    if (parts.isEmpty || !mult && weight == 0) return (_, _) => 0;
    return (x, z) {
      x = (x + ox) / zoom;
      z = (z + oz) / zoom;
      double total = mult ? 1 : 0;
      for (final layer in parts) {
        final value = layer(x, z);
        total = mult ? total * value : total + value;
      }
      if (!mult) total /= weight;
      if (power != 1) {
        total = total.sign * math.pow(total.abs(), power).toDouble();
      }
      if (steps > 0) total = (total * steps).floorToDouble() / steps;
      return total * gain;
    };
  }

  NoiseGrid sample(NoiseRequest request, {List<int>? solo, Json? override}) {
    final doc = override ?? pack.read(request.path);
    final source = request.path.startsWith('expressions/')
        ? _formula(doc)
        : _generator(doc, solo);
    final n = request.size;
    final samples = Float32List(n * n);
    for (int j = 0; j < n; j++) {
      for (int i = 0; i < n; i++) {
        samples[j * n + i] = source(
          request.x + (i - n ~/ 2) * request.span / n,
          request.z + (j - n ~/ 2) * request.span / n,
        );
      }
    }
    return NoiseGrid(samples, n);
  }
}

/// Reuses the stops and invalid-sample colour from Iris NoisePalette.
enum NoiseColours {
  terrain('Terrain', [0x071a2f, 0x155e75, 0x2a9d8f, 0xe9c46a, 0xf4f1de]),
  signed('Signed', [0x173b66, 0x4f86c6, 0xe7edf3, 0xe89555, 0x9d3b35]),
  grayscale('Grayscale', [0x050505, 0xffffff]);

  final String title;
  final List<int> stops;
  const NoiseColours(this.title, this.stops);
  int color(double value) {
    if (!value.isFinite) return 0xff2daa;
    final t = (this == signed ? (value + 1) / 2 : value).clamp(0, 1);
    return lookup[(t * 255).round()];
  }

  static final _tables = <NoiseColours, List<int>>{};
  List<int> get lookup => _tables.putIfAbsent(
    this,
    () => List.generate(256, (index) {
      final t = index * (stops.length - 1) / 255;
      final lo = t.floor(), hi = t.ceil();
      int channel(int offset) {
        final a = (stops[lo] >> offset) & 255, b = (stops[hi] >> offset) & 255;
        return (a + (b - a) * (t - lo)).round();
      }

      return (channel(16) << 16) | (channel(8) << 8) | channel(0);
    }),
  );
}

class NoiseGrid {
  final Float32List data;
  final int size;
  double min = double.infinity, max = double.negativeInfinity;
  int invalid = 0, clipped = 0;
  final histogram = List<int>.filled(64, 0);
  NoiseGrid(this.data, this.size) {
    if (data.length != size * size || size < 1) {
      throw const FormatException('Incomplete grid');
    }
    for (final v in data) {
      if (!v.isFinite) {
        invalid++;
        continue;
      }
      if (v < 0 || v > 1) clipped++;
      if (v < min) min = v;
      if (v > max) max = v;
      histogram[(v.clamp(0, 1) * 63).round()]++;
    }
  }
  double at(int x, int y) =>
      data[y.clamp(0, size - 1) * size + x.clamp(0, size - 1)];
  NoiseGrid fitted() {
    if (min >= max) return this;
    return NoiseGrid(
      Float32List.fromList([for (final v in data) (v - min) / (max - min)]),
      size,
    );
  }

  Uint8List distribution(NoiseColours palette) {
    final peak = math.max(1, histogram.reduce(math.max));
    final canvas = im.Image(width: 512, height: 46, numChannels: 4);
    for (int x = 0; x < 512; x++) {
      final c = palette.color(x / 511);
      final height = (histogram[x ~/ 8] / peak * 33).round();
      for (int y = 0; y < 46; y++) {
        if (y >= 38 || y >= 35 - height && y < 35 && x % 8 < 7) {
          canvas.setPixelRgba(x, y, c >> 16, (c >> 8) & 255, c & 255, 255);
        }
      }
    }
    return im.encodePng(canvas, level: 1);
  }

  Uint8List image({
    NoiseColours colours = NoiseColours.terrain,
    bool relief = false,
    int turn = 0,
    double elevation = 1,
  }) {
    if (relief) return _terrain(colours, turn, elevation);
    final canvas = im.Image(width: size, height: size);
    for (int j = 0; j < size; j++) {
      for (int i = 0; i < size; i++) {
        final c = colours.color(data[j * size + i]);
        canvas.setPixelRgb(i, j, c >> 16, (c >> 8) & 255, c & 255);
      }
    }
    return im.encodePng(canvas, level: 1);
  }

  // Isometric back-to-front columns over the sampled field. Each turn
  // changes the height lookup, occlusion and face shading together.
  Uint8List _terrain(NoiseColours colours, int turn, double elevation) {
    const n = 176;
    final canvas = im.Image(width: 4 * n, height: 2 * n + 212, numChannels: 4);
    double read(int x, int z) {
      final (a, b) = switch (turn % 4) {
        1 => (z, n - 1 - x),
        2 => (n - 1 - x, n - 1 - z),
        3 => (n - 1 - z, x),
        _ => (x, z),
      };
      return at((a * size) ~/ n, (b * size) ~/ n);
    }

    for (int z = 0; z < n; z++) {
      for (int x = 0; x < n; x++) {
        final v = read(x, z);
        final diff =
            read(x - 1, z) - read(x + 1, z) + read(x, z - 1) - read(x, z + 1);
        final c = colours.color(v);
        final light = diff.isFinite ? (1 + diff * 3).clamp(.55, 1.4) : 1;
        final px = 2 * (n + x - z), base = 198 + x + z;
        final top = base - (v.clamp(0, 1) * 178 * elevation).round() - 6;
        final edge = x == n - 1 || z == n - 1;
        final bottom = edge
            ? base
            : math.max(
                top + 3,
                base -
                    (math.min(read(x + 1, z), read(x, z + 1)).clamp(0, 1) *
                            178 *
                            elevation)
                        .round() -
                    2,
              );
        for (int y = math.max(0, top); y <= bottom; y++) {
          final factor = y < top + 3 ? light : (x == n - 1 ? .5 : .68);
          int channel(int shift) =>
              math.min(255, (((c >> shift) & 255) * factor).round());
          final r = channel(16), g = channel(8), b = channel(0);
          for (int i = -2; i < 2; i++) {
            canvas.setPixelRgba(px + i, y, r, g, b, 255);
          }
        }
      }
    }
    return im.encodePng(canvas, level: 1);
  }
}
