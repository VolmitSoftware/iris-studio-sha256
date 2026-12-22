part of 'atlas.dart';

/// The client stores block states separately from the geometry. Keep the
/// original JSON strings until a block is actually used by the editor.
class _BlockModels {
  final Map<String, String> files;
  final _parsed = <String, Json>{};
  final _resolved = <String, Json>{};
  _BlockModels(this.files);

  Json _file(String path) => _parsed.putIfAbsent(path, () {
    final text = files['assets/minecraft/$path.json'];
    return text == null ? const {} : jsonDecode(text) as Json;
  });

  Json _model(String name, Set<String> ancestors) {
    final path = name.split(':').last;
    if (!ancestors.add(path)) throw const FormatException('Cyclic parent');
    return _resolved.putIfAbsent(path, () {
      final own = _file('models/$path');
      if (own['parent'] == null) return own;
      final parent = _model(own['parent'], ancestors);
      return {
        ...parent,
        ...own,
        'textures': <String, dynamic>{
          ...?parent['textures'],
          ...?own['textures'],
        },
      };
    });
  }

  static const _defaults = {
    'axis': 'y',
    'facing': 'north',
    'half': 'bottom',
    'shape': 'straight',
    'type': 'bottom',
    'face': 'floor',
    'hinge': 'left',
    'age': '0',
    'layers': '1',
    'level': '0',
    'rotation': '0',
    'power': '0',
    'lit': 'true',
    'up': 'true',
    'part': 'foot',
    'attachment': 'floor',
  };

  static bool _matches(Json condition, Map<String, String> state) {
    for (final entry in condition.entries) {
      final value = entry.value;
      if (entry.key == 'OR' || entry.key == 'AND') {
        bool matches(dynamic rule) => _matches(rule, state);
        if (entry.key == 'OR'
            ? !(value as List).any(matches)
            : !(value as List).every(matches)) {
          return false;
        }
      } else {
        final choices = value.toString().split('|');
        final prop =
            state[entry.key] ??
            _defaults[entry.key] ??
            (choices.contains('none') ? 'none' : 'false');
        if (!choices.contains(prop)) return false;
      }
    }
    return true;
  }

  // A preview has no random placement seed. Pick the first alternate so
  // every camera and the block browser agree on the same appearance.
  static Json _first(dynamic spec) =>
      (spec is List ? spec.first : spec) as Json;

  Iterable<Json> _specs(Json rules, Map<String, String> state) sync* {
    if (rules['variants'] case final Json variants) {
      Json? selected;
      var best = -1;
      for (final entry in variants.entries) {
        var score = 0;
        for (final pair in entry.key.split(',')) {
          if (pair.isEmpty) continue;
          final parts = pair.split('=');
          final key = parts.first, value = parts.last;
          if (state.containsKey(key) && state[key] != value) {
            score = -1;
            break;
          }
          if ((_defaults[key] ?? 'false') == value) {
            score += 2;
          } else if (value == 'lower' ||
              value == 'north_south' ||
              value == 'single') {
            score++;
          }
        }
        if (score > best) {
          selected = _first(entry.value);
          best = score;
        }
      }
      if (selected != null) yield selected;
    } else if (rules['multipart'] case final List parts) {
      for (final part in parts) {
        if (part['when'] == null || _matches(part['when'], state)) {
          yield _first(part['apply']);
        }
      }
    }
  }

  Iterable<(Json, Json)> elements(
    String name,
    Map<String, String> state,
  ) sync* {
    // Prefer an explicit resource-pack rule over the other spelling.
    if ((name == 'chain' || name == 'iron_chain') &&
        !files.containsKey('assets/minecraft/blockstates/$name.json')) {
      name = name == 'chain' ? 'iron_chain' : 'chain';
    }
    final rules = _file('blockstates/$name');
    for (final spec in _specs(rules, state)) {
      final model = _model(spec['model'], {});
      final textures = model['textures'] as Json?;
      String? resolve(String key) {
        final seen = <String>{};
        while (key.startsWith('#')) {
          if (!seen.add(key)) return null;
          final next = textures?[key.substring(1)];
          if (next is! String) return null;
          key = next;
        }
        return key.split(':').last;
      }

      for (final element in model['elements'] ?? const []) {
        final faces = <String, dynamic>{};
        for (final face in (element['faces'] as Json).entries) {
          final path = resolve(face.value['texture']);
          if (path != null) {
            faces[face.key] = <String, dynamic>{...face.value, 'texture': path};
          }
        }
        yield (spec, <String, dynamic>{...element, 'faces': faces});
      }
    }
  }
}

class _Geometry {
  final List<_Surface> planes;
  final VoxelShape? shape;
  _Geometry(this.planes, this.shape);
}

extension _ModelBuilder on Atlas {
  _Geometry? _geometry(String block, Map<String, String> state) {
    if (!_hasGeometry ||
        const {'water', 'bubble_column', 'lava'}.contains(block)) {
      return null;
    }
    if (_built.length > 512) _built.clear();
    return _built.putIfAbsent('$block$state', () {
      try {
        return _build(block, state);
      } on FormatException {
        return null;
      } on TypeError {
        return null;
      }
    });
  }

  _Geometry? _build(String block, Map<String, String> state) {
    final planes = <_Surface>[], boxes = <VoxelBox>[];
    bool full = true;
    Iterable<_Element> elements() sync* {
      var authored = false;
      for (final element in _library.elements(block, state)) {
        authored = true;
        yield element;
      }
      if (!authored) yield* _entityElements(block, state);
    }
    for (final (spec, element) in elements()) {
      final a = _Point.read(element['from']), b = _Point.read(element['to']);
      final turnX = -(spec['x'] ?? 0), turnY = -(spec['y'] ?? 0);
      _Point transform(_Point p) {
        if (element['rotation'] case final Json r) {
          final pivot = _Point.read(r['origin']);
          p = p - pivot;
          if (r['axis'] case final String axis) {
            p = p.rotate(axis, r['angle'], r['rescale'] == true);
          } else {
            for (final axis in const ['x', 'y', 'z']) {
              p = p.rotate(axis, r[axis] ?? 0);
            }
          }
          p = p + pivot;
        }
        return p.rotate('x', turnX).rotate('y', turnY);
      }

      if (a.x != -8 ||
          a.y != -8 ||
          a.z != -8 ||
          b.x != 8 ||
          b.y != 8 ||
          b.z != 8 ||
          element['rotation'] != null) {
        full = false;
      }
      if (a.x < b.x && a.y < b.y && a.z < b.z) {
        final corners = [
          for (final x in [a.x, b.x])
            for (final y in [a.y, b.y])
              for (final z in [a.z, b.z]) transform(_Point(x, y, z)),
        ];
        double unit(double n) =>
            ((n + 8) * 1e6).round().clamp(0, 16000000) / 16000000;
        final xs = corners.map((p) => p.x),
            ys = corners.map((p) => p.y),
            zs = corners.map((p) => p.z);
        boxes.add(
          VoxelBox(
            unit(xs.reduce(math.min)),
            unit(ys.reduce(math.min)),
            unit(zs.reduce(math.min)),
            unit(xs.reduce(math.max)),
            unit(ys.reduce(math.max)),
            unit(zs.reduce(math.max)),
          ),
        );
      }
      for (final entry in (element['faces'] as Json).entries) {
        final face = entry.value as Json;
        if (!_images.containsKey(
          'assets/minecraft/textures/${face['texture']}.png',
        )) {
          continue;
        }
        final (o, r, d) = _corners(entry.key, a, b);
        final origin = transform(o),
            right = transform(r),
            bottom = transform(d);
        final u = right - origin, v = bottom - origin;
        if (u.dot(u) < 1e-10 || v.dot(v) < 1e-10) continue;
        final uv = List<num>.from(face['uv'] ?? _uvBounds(entry.key, a, b));
        var turns = (face['rotation'] as int? ?? 0) ~/ 90;
        if (spec['uvlock'] == true) {
          final side = _side(v.cross(u));
          final (p, q, _) = _corners(
            _sides[side],
            const _Point(-8, -8, -8),
            const _Point(8, 8, 8),
          );
          final horizontal = q - p;
          final du = u.dot(horizontal), dv = v.dot(horizontal);
          final lock = du.abs() > dv.abs()
              ? (du > 0 ? 0 : 2)
              : (dv > 0 ? 1 : 3);
          turns += lock;
          // Rotate the subrectangle about the block center as well.
          // Off-center fence rails otherwise sample the wrong wood grain.
          for (int i = 0; i < lock; i++) {
            final x = uv[0], y = uv[1], x1 = uv[2], y1 = uv[3];
            uv.setAll(0, [y, 16 - x1, y1, 16 - x]);
          }
        }
        planes.add(
          _Surface(
            origin,
            right,
            bottom,
            face['texture'] == _portalTexture
                ? _textures.putIfAbsent('studio/end_surface',
                    () => _portalSurface(texture(_portalTexture)))
                : texture(face['texture']),
            face['color'] ?? Atlas._tint(block, state, face['tintindex']),
            element['shade'] != false &&
                element['shade_direction_override'] != 'up',
            uv,
            turns & 3,
          ),
        );
      }
    }
    if (planes.isEmpty) return null;
    return _Geometry(
      planes,
      full
          ? null
          : VoxelShape._(
              boxes,
              boxes.isEmpty,
              Atlas.containsWater(block, state['waterlogged']),
              planes,
            ),
    );
  }
}

const _sides = ['up', 'down', 'east', 'west', 'south', 'north'];

int _side(_Point n) {
  if (n.y.abs() >= math.max(n.x.abs(), n.z.abs())) return n.y >= 0 ? 0 : 1;
  if (n.x.abs() >= n.z.abs()) return n.x >= 0 ? 2 : 3;
  return n.z >= 0 ? 4 : 5;
}

List<num> _uvBounds(String side, _Point a, _Point b) => switch (side) {
  'up' => [8 + a.x, 8 + a.z, 8 + b.x, 8 + b.z],
  'down' => [8 + a.x, 8 - b.z, 8 + b.x, 8 - a.z],
  'east' => [8 - b.z, 8 - b.y, 8 - a.z, 8 - a.y],
  'west' => [8 + a.z, 8 - b.y, 8 + b.z, 8 - a.y],
  'south' => [8 + a.x, 8 - b.y, 8 + b.x, 8 - a.y],
  _ => [8 - b.x, 8 - b.y, 8 - a.x, 8 - a.y],
};

(_Point, _Point, _Point) _corners(String side, _Point a, _Point b) =>
    switch (side) {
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
      _ => throw FormatException(side),
    };

typedef VoxelHit = ({double t, int side, int color});

extension _Ray on _Surface {
  VoxelHit? hit(
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double near,
    double far,
  ) {
    final n = normal;
    final d = dx * n.x + dy * n.y + dz * n.z;
    if (d >= -1e-10) return null;
    x -= origin.x;
    y -= origin.y;
    z -= origin.z;
    final t = -(x * n.x + y * n.y + z * n.z) / d;
    if (t < near - 1e-7 || t > far + 1e-7) return null;
    x += t * dx;
    y += t * dy;
    z += t * dz;
    final h = horizontal, k = vertical;
    final u = x * h.x + y * h.y + z * h.z;
    final v = x * k.x + y * k.y + z * k.z;
    if (u < -1e-7 || u > 1.0000001 || v < -1e-7 || v > 1.0000001) return null;
    final p = sample(u, v);
    if (p.a == 0) return null;
    final color =
        (p.a.toInt() << 24) |
        (p.r * (tint >> 16) ~/ 255) |
        ((p.g * ((tint >> 8) & 255) ~/ 255) << 8) |
        ((p.b * (tint & 255) ~/ 255) << 16);
    // The ray consumer uses this index for directional lighting. Flowers,
    // torches and other unshaded elements keep their top light at any angle.
    return (t: t, side: shade ? side : 0, color: color);
  }
}

int _over(int top, int bottom) {
  final alpha = top >>> 24;
  if (alpha == 255 || bottom == 0) return top;
  final behind = (bottom >>> 24) * (255 - alpha) ~/ 255;
  int mix(int i) =>
      (((top >> i) & 255) * alpha + ((bottom >> i) & 255) * behind) ~/
      (alpha + behind);
  return ((alpha + behind) << 24) | mix(0) | (mix(8) << 8) | (mix(16) << 16);
}

extension _Projection on _Geometry {
  // Cube tiles are cached by the orbit camera in world-axis order. Project
  // once per material and side, preserving coplanar overlays such as grass.
  void project(int side, Uint32List pixels) {
    final dx = side == 2
        ? -1.0
        : side == 3
        ? 1.0
        : 0.0;
    final dy = side == 0
        ? -1.0
        : side == 1
        ? 1.0
        : 0.0;
    final dz = side == 4
        ? -1.0
        : side == 5
        ? 1.0
        : 0.0;
    for (int i = 0; i < 256; i++) {
      final u = ((i & 15) + .5) / 16, v = ((i >> 4) + .5) / 16;
      final x = dx == 0 ? u : .5 - dx * .5;
      final y = dy == 0 ? 1 - v : .5 - dy * .5;
      final z = dz == 0 ? (dy == 0 ? u : v) : .5 - dz * .5;
      var t = 1.0;
      for (final plane in planes) {
        final hit = plane.hit(x, y, z, dx, dy, dz, 0, t);
        if (hit == null) continue;
        t = hit.t;
        pixels[i] = _over(hit.color, pixels[i]);
      }
    }
  }
}
