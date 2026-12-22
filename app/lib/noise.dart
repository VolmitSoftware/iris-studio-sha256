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

part 'noise_seed.dart';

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

  /// A layer may feed the output directly or displace a different branch.
  /// Paths are expressed in the tree before the move.
  bool canConnect(List<int> node, List<int> parent) {
    final owner = at(parent);
    if (node.isEmpty || at(node) == null || owner is! Json) return false;
    final field = parent.isEmpty ? root : 'fracture';
    if (owner.containsKey(field) && owner[field] is! List) return false;
    final common = math.min(node.length, parent.length);
    for (int i = 0; i < common; i++) {
      if (node[i] != parent[i]) return true;
    }
    return parent.length < node.length - 1;
  }

  List<int> connect(List<int> node, List<int> parent) {
    if (!canConnect(node, parent)) {
      throw const FormatException('Choose a different branch or the output.');
    }
    final old = node.sublist(0, node.length - 1);
    final origin = _list(old);
    final target = _list(parent);
    final next = List<int>.of(parent);
    if (next.length > old.length &&
        old.indexed.every((e) => next[e.$1] == e.$2) &&
        next[old.length] > node.last) {
      next[old.length]--;
    }
    target.add(origin[node.last]);
    origin.removeAt(node.last);
    if (origin.isEmpty) at(old).remove(old.isEmpty ? root : 'fracture');
    return [...next, target.length - 1];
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

typedef _AxisSample = double Function(double x, double z, bool second);

/// Offline approximation of the jittered cell sites. Styles use the nearest
/// Manhattan cell. Generator cracks use the two nearest natural distances.
class _NoiseCells {
  final int seed;
  _NoiseCells(this.seed);
  static final _offsets = List.generate(256, (i) => (
    .45 * math.cos(i * 2 * math.pi / 256),
    .45 * math.sin(i * 2 * math.pi / 256),
  ));
  int siteX = 0, siteZ = 0;
  double sample(double x, double z, {bool cracks = false}) {
    if (!x.isFinite || !z.isFinite) return double.nan;
    final cx = x.round(), cz = z.round();
    var first = double.infinity, second = double.infinity;
    for (int i = -1; i <= 1; i++) {
      for (int j = -1; j <= 1; j++) {
        final u = cx + i, v = cz + j;
        final key = ((u * 1619) ^ (v * 31337) ^ seed) & 0xffff;
        final h = (key * key * 60493) & 0xffffffff;
        final shift = _offsets[(h ^ (h >>> 13) ^ key) & 255];
        final dx = u - x + shift.$1, dz = v - z + shift.$2;
        final d = dx.abs() + dz.abs() + (cracks ? dx * dx + dz * dz : 0);
        if (d < first) {
          siteX = u;
          siteZ = v;
          second = first;
          first = d;
        } else if (d < second) {
          second = d;
        }
      }
    }
    return (second - first) / 2;
  }
}

class NoiseSketch {
  final Pack pack;
  final NoiseAtlas atlas;
  final int seed;
  NoiseSketch(this.pack, this.atlas, this.seed);
  Json _object(dynamic value, [String type = 'snippet/generator']) {
    if (value is Json) return value;
    if (value is String && value.startsWith('snippet/')) {
      final path = snippetFile(type, value);
      if (path != null && pack.files.containsKey(path)) return pack.read(path);
      if (pack.files.containsKey('$value.json')) return pack.read('$value.json');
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

  _AxisSample _source(Json style, BigInt roll, int depth) {
    if (depth > 18) {
      throw const FormatException(
        'Sample deep or recursive sources with Iris.',
      );
    }
    if (style['seed'] case final int fixed) {
      roll = _NoiseSeed.mix(BigInt.from(seed) ^ _NoiseSeed.mix(BigInt.from(fixed)));
    }
    final tile = roll.toSigned(31).toInt();
    final expr = style['expression'];
    final Sample base, other;
    if (expr is String) {
      if (!pack.files.containsKey('expressions/$expr.json')) {
        throw FormatException('Missing expression $expr.');
      }
      base = _formula(pack.read('expressions/$expr.json'));
      other = _NoiseSeed.secondAxis(base, roll);
    } else if (style['imageMap'] != null) {
      final image = ImageField.load(pack, '${style['imageMap']}');
      if (image.categorical || image.bounds == 'ERROR') {
        throw const FormatException(
          'Choose a scalar image map with a safe out-of-bounds mode.',
        );
      }
      base = image.sample;
      other = _NoiseSeed.secondAxis(base, roll);
    } else {
      final name = '${style["style"] ?? "FLAT"}';
      base = atlas.source(name, tile);
      other = atlas.source(name, tile + 71);
    }
    final zoom = _zoom(style), power = number(style, 'exponent', 1);
    final warp = style['fracture'] == null ? null : _object(style['fracture'], 'snippet/style');
    final sample = warp == null ? null : _source(warp, roll + BigInt.from(2934), depth + 1);
    final multiplier = warp == null ? 0 : number(warp, 'multiplier', 1);
    final frequency = number(style, 'cellularFrequency') * .01;
    final cellScale = frequency / math.max(.00001, number(style, 'cellularZoom', 1));
    final cells = frequency > 0 ? _NoiseCells(tile) : null;
    double lastX = double.nan, lastZ = double.nan, dx = 0, dz = 0;
    return (x, z, second) {
      x /= zoom;
      z /= zoom;
      if (cells != null) {
        if (cells.sample(x * cellScale, z * cellScale).isNaN) return double.nan;
        x = cells.siteX.toDouble();
        z = cells.siteZ.toDouble();
      }
      if (sample != null && (x != lastX || z != lastZ)) {
        lastX = x;
        lastZ = z;
        dx = (sample(x, z, false) - .5) * multiplier;
        dz = (sample(x, z, true) - .5) * multiplier;
      }
      final value = (second ? other : base)(x + dx, z + dz);
      final result = power == 1
          ? value
          : value.sign * math.pow(value.abs(), power).toDouble();
      return cells == null ? result : .5 * result + .5;
    };
  }

  _AxisSample _layer(Json layer, BigInt salt, int depth) {
    if (depth > 18) {
      throw const FormatException('Sample deeply nested layers with Iris.');
    }
    final oy = number(layer, 'offsetY');
    if (layer['enabled'] == false) return (_, _, _) => oy;
    final layerSeed = BigInt.from(number(layer, 'seed').round());
    final style = layer['style'] == null
        ? <String, dynamic>{'style': 'IRIS'}
        : _object(layer['style'], 'snippet/style');
    final source = _source(style, salt + BigInt.from(33955677) - layerSeed, depth);
    final frequency = _zoom(layer);
    final ox = number(layer, 'offsetX'), oz = number(layer, 'offsetZ');
    final octaves = number(layer, 'octaves', 1).round().clamp(1, 16);
    final opacity = number(layer, 'opacity', 1),
        exponent = number(layer, 'exponent', 1);
    final warps = <(_AxisSample, double)>[];
    if (layer['fracture'] case final List children) {
      for (final (i, raw) in children.indexed) {
        final child = _object(raw);
        if (child['enabled'] == false) continue;
        warps.add((_layer(child, salt + layerSeed + BigInt.from(33 + 819 * i), depth + 1),
          number(child, 'opacity', 1) / 2));
      }
    }
    final negative = layer['negative'] == true,
        bezier = layer['bezier'] == true,
        parametric = layer['parametric'] == true,
        sin = layer['sinCentered'] == true;
    // Both axes have the same child offsets. Reuse the displacement for
    // the second read to keep nested fractures linear in the tree size.
    double lastX = double.nan, lastZ = double.nan, dx = 0, dz = 0;
    return (x, z, second) {
      if (warps.isNotEmpty && (x != lastX || z != lastZ)) {
        lastX = x;
        lastZ = z;
        dx = dz = 0;
        for (final (warp, offset) in warps) {
          dx += warp(x, z, false) - offset;
          dz += warp(x, z, true) - offset;
        }
      }
      x = (x + dx) / frequency + ox;
      z = (z + dz) / frequency + oz;
      double y = source(x, z, second), total = 1;
      for (int i = 1; i < octaves; i++) {
        final scale = 1 << i;
        y += source(x * scale, z * scale, second) / scale;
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
    final generatorSeed = number(doc, 'seed', 1).round();
    final low = number(doc, 'cliffHeightMin'), high = number(doc, 'cliffHeightMax');
    final zoom = _zoom(doc),
        ox = number(doc, 'offsetX'),
        oz = number(doc, 'offsetZ');
    final hc = (low * 10 + 10 + high * generatorSeed + ox + oz).truncate();
    final s = _NoiseSeed.world(seed) + BigInt.from(generatorSeed + hc);
    if (solo != null && solo.isNotEmpty) {
      final graph = NoiseGraph(doc);
      var salt = s;
      for (var i = 1; i < solo.length; i++) {
        final parent = _object(graph.at(solo.sublist(0, i)));
        salt += BigInt.from(number(parent, 'seed').round() + 33 + 819 * solo[i]);
      }
      final selected = _layer(_object(graph.at(solo)), salt, 0);
      return (x, z) => selected((x + ox) / zoom, (z + oz) / zoom, false);
    }
    final parts = <_AxisSample>[];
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
    final cliff = high <= 0 || low == high ? null :
        _layer(_object(doc['cliffHeightGenerator'] ?? <String,dynamic>{}), s + BigInt.from(259739 + hc), 0);
    if (parts.isEmpty || !mult && weight == 0) return (_, _) => 0;
    final factor = number(doc, 'cellFractureHeight');
    final scale = math.max(.00001, number(doc, 'cellFractureZoom', 1));
    final shuffle = number(doc, 'cellFractureShuffle', 12);
    final size = number(doc, 'cellPercentSize', .75);
    final cells = factor != 0 ? _NoiseCells(generatorSeed + 46222) : null;
    final warpX = cells != null && shuffle != 0 ? atlas.source('IRIS',generatorSeed + 313) : null;
    final warpZ = cells != null && shuffle != 0 ? atlas.source('IRIS',generatorSeed + 384) : null;
    double height(double rx, double rz) {
      final x = (rx + ox) / zoom;
      final z = (rz + oz) / zoom;
      double total = mult ? 1 : 0;
      for (final layer in parts) {
        final value = layer(x, z, false);
        total = mult ? total * value : total + value;
      }
      if (!mult) total /= weight;
      if (power != 1) {
        total = total.sign * math.pow(total.abs(), power).toDouble();
      }
      total *= gain;
      if (high > 0) {
        final step = low + (high - low) * (cliff?.call(x, z, false) ?? 0);
        total = step == 0 ? 0 : (total * 255 / step + .5).floorToDouble() * step / 255;
      }
      if (cells != null) {
        final u = rx / scale, v = rz / scale;
        final distance = cells.sample(
          (u * .73 + (warpX?.call(u, v) ?? 0) * shuffle) * .01,
          (v * .73 + (warpZ?.call(u, v) ?? 0) * shuffle) * .01,
          cracks: true,
        );
        if (distance > size) total *= factor;
      }
      return total;
    }
    final detail = number(doc, 'surfaceDetail', 1);
    if (detail == 1) return height;
    // Iris interpolates the four surrounding six-block lattice heights.
    final cache = <(int,int),double>{};
    double corner(int x, int z) {
      if (cache.length >= 16384) cache.clear();
      return cache.putIfAbsent((x,z), () => height(x.toDouble(),z.toDouble()));
    }
    return (x, z) {
      final i = (x / 6).floor() * 6, j = (z / 6).floor() * 6;
      final u = (x - i) / 6, v = (z - j) / 6;
      final nw = corner(i,j);
      if (u == 0 && v == 0) return nw;
      final north = nw + (corner(i+6,j) - nw) * u;
      final sw = corner(i,j+6);
      final south = sw + (corner(i+6,j+6) - sw) * u;
      final smooth = north + (south - north) * v;
      return detail == 0 ? smooth : smooth + (height(x,z) - smooth) * detail;
    };
  }

  Sample sampler(String path,{List<int>? solo,Json? override}) {
    final doc=override ?? pack.read(path);
    return path.startsWith('expressions/')
        ? _formula(doc)
        : _generator(doc, solo);
  }

  NoiseGrid sample(NoiseRequest request, {List<int>? solo, Json? override}) {
    final source=sampler(request.path,solo:solo,override:override);
    final n = request.size;
    final samples = Float32List(n * n);
    for (int j = 0; j < n; j++) {
      _row(request, source, samples, j);
    }
    return NoiseGrid(samples, n);
  }

  void _row(NoiseRequest request, Sample source, Float32List samples, int j) {
    final n = request.size;
    final z = request.z + (j - n ~/ 2) * request.span / n;
    for (int i = 0; i < n; i++) {
      samples[j * n + i] = source(request.x + (i - n ~/ 2) * request.span / n, z);
    }
  }

  /// Yield between batches so the browser can process gestures and stop
  /// work on an obsolete area before computing the rest of the field.
  Future<NoiseGrid?> refine(NoiseRequest request, bool Function() active, {
    List<int>? solo, Json? override,
  }) async {
    if (!active()) return null;
    final source = sampler(request.path, solo: solo, override: override);
    final n = request.size;
    final samples = Float32List(n * n);
    final clock = Stopwatch()..start();
    for (int j = 0; j < n; j++) {
      if (clock.elapsedMilliseconds >= 6) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) return null;
        clock.reset();
      }
      _row(request, source, samples, j);
    }
    return active() ? NoiseGrid(samples, n) : null;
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
    return lookup[slot(value)];
  }

  int slot(double value) {
    final t = (this == signed ? (value + 1) / 2 : value).clamp(0, 1);
    return (t * 255).round();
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

class NoiseStats {
  final MapBounds box;
  double min = double.infinity, max = double.negativeInfinity;
  double _sum = 0;
  int invalid = 0, clipped = 0;
  int get count => box.samples - invalid;
  double get mean => count == 0 ? double.nan : _sum / count;
  final histogram = List<int>.filled(64, 0);

  NoiseStats(NoiseGrid grid, this.box) {
    if (box.x0 < 0 || box.z0 < 0 || box.x1 > grid.size || box.z1 > grid.size ||
        box.x0 >= box.x1 || box.z0 >= box.z1) {
      throw const FormatException('Invalid noise selection.');
    }
    for (var z = box.z0; z < box.z1; z++) {
      for (var i = z * grid.size + box.x0; i < z * grid.size + box.x1; i++) {
        final v = grid.data[i];
        if (!v.isFinite) {
          invalid++;
          continue;
        }
        _sum += v;
        if (v < 0 || v > 1) clipped++;
        if (v < min) min = v;
        if (v > max) max = v;
        histogram[(v.clamp(0, 1) * 63).round()]++;
      }
    }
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

}

class NoiseGrid {
  final Float32List data;
  final int size;
  late final stats = NoiseStats(this, MapBounds(0, 0, size, size));
  int get invalid => stats.invalid;
  int get clipped => stats.clipped;
  double get min => stats.min;
  double get max => stats.max;
  List<int> get histogram => stats.histogram;
  Uint8List distribution(NoiseColours palette) => stats.distribution(palette);
  NoiseGrid(this.data, this.size) {
    if (data.length != size * size || size < 1) {
      throw const FormatException('Incomplete grid');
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

  Uint8List image({
    NoiseColours colours = NoiseColours.terrain,
    bool relief = false,
    int turn = 0,
    double elevation = 1,
  }) {
    if (relief) return _terrain(colours, turn, elevation);
    // The map uses exactly 256 stops. Encode those indices directly, except
    // when invalid samples need the additional magenta diagnostic colour.
    if (size >= 96 && invalid == 0) {
      final canvas = im.Image(width: size, height: size, withPalette: true);
      final lookup = colours.lookup;
      for (int i = 0; i < lookup.length; i++) {
        final c = lookup[i];
        canvas.palette!.setRgb(i, c >> 16, (c >> 8) & 255, c & 255);
      }
      final pixels = Uint8List.view(canvas.buffer);
      for (int i = 0; i < data.length; i++) {
        pixels[i] = colours.slot(data[i]);
      }
      return im.encodePng(canvas, level: 1);
    }
    final canvas = im.Image(width: size, height: size);
    for (int j = 0; j < size; j++) {
      for (int i = 0; i < size; i++) {
        final c = colours.color(data[j * size + i]);
        canvas.setPixelRgb(i, j, c >> 16, (c >> 8) & 255, c & 255);
      }
    }
    return im.encodePng(canvas, level: 1);
  }

  // Trace each vertical screen column from the nearest edge to the back
  // of the field. A descending horizon hides slopes behind nearer ridges.
  // Lighting comes from the rotated height gradients, independent of zoom.
  Uint8List _terrain(NoiseColours colours, int turn, double elevation) {
    final n=size.clamp(176,512), width=4*n;
    final span=n*.34*elevation.clamp(.01,1.08);
    final base=(span+n*.065).ceil();
    final height=base+2*n+(n*.04).ceil();
    final image=im.Image(width:width,height:height,numChannels:4);
    final rgba=Uint32List.view(image.buffer);
    final gain=colours==NoiseColours.signed ? .5 : 1.0;
    final cells=Float32List(size*size);
    final pixels=Uint32List(size*size);
    final last=size-1;
    for(int z=0;z<size;z++) {
      for(int x=0;x<size;x++) {
        final i=z*size+x;
        final v=switch(turn%4) {
          1=>at(z,last-x),2=>at(last-x,last-z),3=>at(last-z,x),_=>data[i],
        };
        cells[i]=v.isFinite ? (gain*v+1-gain).clamp(0,1) : 0;
        pixels[i]=colours.color(v);
      }
    }
    int tint(int color,double light) {
      int channel(int shift)=>(((color>>shift)&255)*light).round().clamp(0,255);
      return 0xff000000 | channel(16) | (channel(8)<<8) | (channel(0)<<16);
    }
    final normalScale=last*span/(4*n);
    for(int z=0;z<size;z++) {
      for(int x=0;x<size;x++) {
        final i=z*size+x;
        final dx=(cells[x==last ? i : i+1]-cells[x==0 ? i : i-1])*normalScale;
        final dz=(cells[z==last ? i : i+size]-cells[z==0 ? i : i-size])*normalScale;
        final diffuse=(.82+.54*dx-.18*dz)/math.sqrt(1+dx*dx+dz*dz);
        final direct=math.max(0.0,diffuse);
        // Low-angle skylight keeps valleys readable without washing out crests.
        pixels[i]=tint(pixels[i],.43+.69*direct+.08*cells[i]);
      }
    }
    int mix(int a,int b,double t) {
      final w=(t*256).round(),v=256-w;
      return 0xff000000 |
        ((((a&0xff00ff)*v+(b&0xff00ff)*w)>>>8)&0xff00ff) |
        ((((a&0xff00)*v+(b&0xff00)*w)>>>8)&0xff00);
    }
    final step=last/n;
    for(int col=0;col<width;col++) {
      final diff=(col+.5)/2-n;
      final front=2*n-diff.abs();
      final bottom=(base+front).round();
      int horizon=bottom;
      for(int d=0;d<=n-diff.abs()+.5;d++) {
        final x=((n+math.min(0.0,diff)-d)*step).clamp(0.0,last.toDouble());
        final z=((n-math.max(0.0,diff)-d)*step).clamp(0.0,last.toDouble());
        final a=x.floor(), b=z.floor(), u=x-a,v=z-b;
        final i=b*size+a, j=a==last ? i : i+1, next=b==last ? 0 : size;
        final value=(cells[i]*(1-u)+cells[j]*u)*(1-v)+
            (cells[i+next]*(1-u)+cells[j+next]*u)*v;
        final y=(base+front-2*d-value*span-n*.035).round().clamp(0,height-1);
        if(y>=horizon) continue;
        final color=mix(mix(pixels[i],pixels[j],u),mix(pixels[i+next],pixels[j+next],u),v);
        if(d==0) {
          final wall=col<n*2 ? 0xff534537 : 0xff40352a;
          for(int k=y+1;k<horizon;k++) {
            rgba[k*width+col]=mix(wall,0xff292420,1-(horizon-k)/math.max(span,horizon-y));
          }
          rgba[y*width+col]=color;
        } else {
          for(int k=y;k<horizon;k++) {
            rgba[k*width+col]=color;
          }
        }
        horizon=y;
      }
    }
    return im.encodePng(image,level:1);
  }
}
