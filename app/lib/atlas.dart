import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as im;

typedef Json = Map<String, dynamic>;

/// Reads the original Volmit archive. No CDN access or generated game files.
class Atlas {
  static const digest =
      'f54753a63d2b9568994ec9e0985de23e535441f6f8567b424161f05d2755f719';
  final Archive _archive;
  final _json = <String, Json>{};
  final _textures = <String, im.Image>{};
  final _icons = <String, Uint8List>{};
  late final blocks = [
    for (final f in _archive)
      if (f.name.startsWith('studio/blockstates/') && f.name.endsWith('.json'))
        f.name.split('/').last.split('.').first,
  ]..sort();

  Atlas._(this._archive);
  factory Atlas(Uint8List bytes) {
    if (bytes.length != 1777484 || sha256.convert(bytes).toString() != digest) {
      throw const FormatException('VolmitAtlas verification failed');
    }
    return Atlas._(ZipDecoder().decodeBytes(bytes));
  }

  Json _read(String path) => _json.putIfAbsent(
    path,
    () =>
        jsonDecode(utf8.decode(_archive.findFile('studio/$path.json')!.content))
            as Json,
  );

  im.Image texture(String id) => _textures.putIfAbsent(id, () {
    final name = id.split(':').last;
    return im.decodePng(
      _archive.findFile('assets/minecraft/textures/$name.png')!.content,
    )!;
  });

  Json _state(String block) => _read('blockstates/$block');

  Map<String, Set<String>> properties(String block) {
    final options = <String, Set<String>>{};
    for (final (condition, _) in _rules(block)) {
      condition.forEach(
        (key, value) => options.putIfAbsent(key, () => {}).add(value),
      );
    }
    return options;
  }

  Iterable<(Map<String, String>, Json)> _rules(String block) sync* {
    final state = _state(block);
    if (state['variants'] case final Json variants) {
      for (final rule in variants.entries) {
        yield (
          {
            for (final pair in rule.key.split(','))
              if (pair.isNotEmpty) pair.split('=').first: pair.split('=').last,
          },
          rule.value as Json,
        );
      }
    } else {
      for (final part in state['multipart']) {
        yield (
          Map<String, String>.from(part['when'] ?? {}),
          part['apply'] as Json,
        );
      }
    }
  }

  Iterable<Json> models(String block, Map<String, String> state) sync* {
    for (final (condition, spec) in _rules(block)) {
      if (condition.entries.every((e) => state[e.key] == e.value)) {
        yield spec;
        if (_state(block).containsKey('variants')) return;
      }
    }
  }

  Uint8List icon(String block, [Map<String, String> state = const {}]) {
    final key = '$block$state';
    if (_icons.length >= 256) _icons.clear();
    return _icons.putIfAbsent(key, () => im.encodePng(render(block, state)));
  }

  // Match the map's default biome colours and MinecraftBlockTints. Fluid
  // models use their own tint even when the model omits the face tint index.
  static int _tint(String block, Map<String, String> state, int? index) {
    if (block == 'water' || block == 'bubble_column') return 0x3f76e4;
    if (block == 'pink_petals' || block == 'wildflowers') {
      return index == 1 ? 0x91bd59 : 0xffffff;
    }
    if (index != 0) return 0xffffff;
    if (block == 'melon_stem' || block == 'pumpkin_stem') {
      final age = (int.tryParse(state['age'] ?? '') ?? 0).clamp(0, 7);
      return (age * 32 << 16) | ((255 - age * 8) << 8) | (age * 4);
    }
    return switch (block) {
      'grass_block' ||
      'short_grass' ||
      'fern' ||
      'potted_fern' ||
      'bush' ||
      'tall_grass' ||
      'large_fern' ||
      'sugar_cane' => 0x91bd59,
      'oak_leaves' ||
      'jungle_leaves' ||
      'acacia_leaves' ||
      'dark_oak_leaves' ||
      'vine' ||
      'mangrove_leaves' => 0x77ab2f,
      'spruce_leaves' => 0x619961,
      'birch_leaves' => 0x80a755,
      'lily_pad' => 0x208030,
      'water_cauldron' => 0x3f76e4,
      'attached_melon_stem' || 'attached_pumpkin_stem' => 0xe0c71c,
      'leaf_litter' => 0x5c3c32,
      _ => 0xffffff,
    };
  }

  /// Orthographic block view. Each face's basis rotates with the model so
  /// partial elements, crossed foliage and directional grain keep their UVs.
  im.Image render(String block, [Map<String, String> state = const {}]) {
    // Water fills the gaps, tints recessed faces and leaves flush solid
    // faces exposed. Never modify the cached fluid sprite.
    final water = state['waterlogged'] == 'true' && block != 'water'
        ? (_water ??= render('water'))
        : null;
    final target = water == null
        ? im.Image(width: 68, height: 68, numChannels: 4)
        : im.Image.from(water);
    final surfaces = <_Surface>[];
    for (final spec in models(block, state)) {
      final model = _read('models/${spec["model"].split(":").last}');
      for (final element in model['elements']) {
        final a = _Point.read(element['from']), b = _Point.read(element['to']);
        _Point transform(_Point p) {
          if (element['rotation'] case final Json rotation) {
            p = p.rotate(rotation['axis'], rotation['angle']);
          }
          return p
              .rotate('x', -(spec['x'] ?? 0))
              .rotate('y', -(spec['y'] ?? 0));
        }

        for (final face in (element['faces'] as Json).entries) {
          final (origin, right, bottom) = switch (face.key) {
            'up' => (
              _Point(a.x, b.y, a.z),
              _Point(b.x, b.y, a.z),
              _Point(a.x, b.y, b.z),
            ),
            'down' => (
              _Point(a.x, a.y, b.z),
              _Point(b.x, a.y, b.z),
              _Point(a.x, a.y, a.z),
            ),
            'east' => (b, _Point(b.x, b.y, a.z), _Point(b.x, a.y, b.z)),
            'west' => (_Point(a.x, b.y, a.z), _Point(a.x, b.y, b.z), a),
            'south' => (_Point(a.x, b.y, b.z), b, _Point(a.x, a.y, b.z)),
            'north' => (
              _Point(b.x, b.y, a.z),
              _Point(a.x, b.y, a.z),
              _Point(b.x, a.y, a.z),
            ),
            _ => throw FormatException(face.key),
          };
          final plane = _Surface(
            transform(origin),
            transform(right),
            transform(bottom),
            texture(face.value['texture']),
            _tint(block, state, face.value['tintindex']),
            element['shade'] != false,
          );
          if (plane.det > 0.00001) surfaces.add(plane);
        }
      }
    }
    surfaces.sort((a, b) => a.depth.compareTo(b.depth));
    for (final surface in surfaces) {
      surface.draw(target, water);
    }
    return target;
  }

  im.Image? _water;
}

class _Point {
  final double x, y, z;
  const _Point(this.x, this.y, this.z);
  factory _Point.read(List v) =>
      _Point(v[0].toDouble() - 8, v[1].toDouble() - 8, v[2].toDouble() - 8);
  double get u => 34 + (x - z) * 2;
  double get v => 34 + (x + z) - y * 2;
  double get depth => x + y + z;
  _Point rotate(String axis, num angle) {
    if (angle == 0) return this;
    final c = math.cos(angle * math.pi / 180),
        s = math.sin(angle * math.pi / 180);
    return axis == 'x'
        ? _Point(x, y * c - z * s, y * s + z * c)
        : _Point(x * c + z * s, y, z * c - x * s);
  }
}

class _Surface {
  final _Point a, b, c;
  final im.Image texture;
  final int tint;
  final bool shade;
  _Surface(this.a, this.b, this.c, this.texture, this.tint, this.shade);
  double get depth => (b.depth + c.depth) / 2;
  double get det => (b.u - a.u) * (c.v - a.v) - (c.u - a.u) * (b.v - a.v);

  void draw(im.Image target, im.Image? water) {
    final light =
        !shade || (c.u - a.u).abs() > 0.001 && (b.u - a.u).abs() > 0.001
        ? 1.0
        : b.v < a.v
        ? .70
        : .86;
    final d = det;
    final red = (tint >> 16) / 255,
        green = ((tint >> 8) & 255) / 255,
        blue = (tint & 255) / 255;
    for (final pixel in target) {
      final x = pixel.x + 0.5 - a.u, y = pixel.y + 0.5 - a.v;
      final u = (x * (c.v - a.v) - y * (c.u - a.u)) / d;
      final v = (y * (b.u - a.u) - x * (b.v - a.v)) / d;
      if (u < 0 || u >= 1 || v < 0 || v >= 1) continue;
      final p = texture.getPixel(
        (u * texture.width).floor(),
        (v * texture.width).floor(),
      );
      final alpha = p.aNormalized;
      if (alpha == 0) continue;
      final back = pixel.aNormalized * (1 - alpha), out = alpha + back;
      im.Pixel? fluid;
      if (water != null) {
        double at(double x, double y, double z) => x + u * (y - x) + v * (z - x);
        if (at(a.x, b.x, c.x) < 7.999 &&
            at(a.y, b.y, c.y) < 7.999 &&
            at(a.z, b.z, c.z) < 7.999) {
          fluid = water.getPixel(pixel.x, pixel.y);
        }
      }
      final wet = fluid?.aNormalized ?? 0;
      num blend(num front, num base, double color, num tint) {
        final value = front * light * color * (1 - wet) + tint * wet;
        return (value * alpha + base * back) / out;
      }
      pixel.setRgba(
        blend(p.r, pixel.r, red, fluid?.r ?? 0),
        blend(p.g, pixel.g, green, fluid?.g ?? 0),
        blend(p.b, pixel.b, blue, fluid?.b ?? 0),
        255 * out,
      );
    }
  }
}
