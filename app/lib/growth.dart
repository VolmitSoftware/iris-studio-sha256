part of 'recipes.dart';

typedef _BlockPoint = (int, int, int);

class _Vector {
  final double x, y, z;
  const _Vector(this.x, this.y, this.z);
  _Vector operator +(_Vector v) => _Vector(x + v.x, y + v.y, z + v.z);
  _Vector times(double n) => _Vector(x * n, y * n, z * n);
  static _Vector heading(double pitch, double azimuth) {
    final a = azimuth * math.pi / 180, p = pitch * math.pi / 180;
    return _Vector(
      math.cos(a) * math.cos(p),
      math.sin(p),
      math.sin(a) * math.cos(p),
    );
  }

  _BlockPoint get key => (x.round(), y.round(), z.round());
}

class _Axis {
  final List<_Vector> points;
  final double pitch, yaw, length;
  const _Axis(this.points, this.pitch, this.yaw, this.length);
  _Vector at(double t) => points[(t.clamp(0, 1) * (points.length - 1)).round()];
}

/// Interactive construction sketch. The exact gallery comes from Iris.
/// Geometry and material roles are kept separately for subtree highlighting.
class Growth {
  final Pack pack;
  final Recipe recipe;
  final math.Random _random;
  final _blocks = <_BlockPoint, ({String block, String role, String part})>{};
  final _materials = <String, Json>{};
  final _tips = <_BlockPoint>[];
  int _remaining = 16384, _samples = 0;
  bool clipped = false;
  Growth(this.pack, this.recipe, int seed, int variant)
    : _random = math.Random(seed + variant * 65537) {
    for (final m in recipe.materials.whereType<Json>()) {
      if (m['role'] is String) _materials[m['role']] = m;
    }
    if (recipe.issues.isNotEmpty) return;
    const origin = _Axis([_Vector(0, 0, 0)], 90, 0, 0);
    for (final root in recipe.nodes.where((n) => n.parent == null)) {
      _grow(root.data, root.key, origin, _materials.keys.first, 0);
    }
    _decorate();
  }
  double _v(dynamic n, [num fallback = 0, double t = 0]) =>
      recipeValue(n, t, random: _random, fallback: fallback);
  String _material(Json item) {
    final palette = resolveMaterial(pack, item['palette']);
    if (palette != null && palette['palette'] is List) {
      final choices = (palette['palette'] as List).whereType<Json>().toList();
      final sum = choices.fold<int>(0, (n, e) => n + weightOf(e));
      if (sum > 0) {
        var n = _random.nextInt(sum);
        for (final choice in choices) {
          n -= weightOf(choice);
          if (n < 0) return blockWithState(choice);
        }
      }
    }
    return blockWithState(item);
  }

  void _place(
    _Vector point,
    Json part,
    String role,
    String key,
    double along,
    double edge,
  ) {
    final loc = point.key;
    if (part['mode'] == 'CARVE') {
      _blocks.remove(loc);
      return;
    }
    if (part['mode'] == 'FILL' && _blocks.containsKey(loc)) return;
    final probability =
        _v(part['density'], 1) *
        (1 - math.pow(edge.clamp(0, 1), _v(part['falloff'], 0))).clamp(0, 1);
    final density = part['falloff'] is num && part['falloff'] > 0
        ? probability
        : _v(part['density'], 1);
    if (density < 1 && _random.nextDouble() > density) return;
    final material = _materials[role] ?? _materials.values.first;
    String block = _material(material);
    if (material['rules'] is List) {
      for (final rule in (material['rules'] as List).whereType<Json>()) {
        final span = rule['along'], height = rule['height'];
        if (span is Map &&
            (along < _v(span['from']) || along > _v(span['to'], 1))) {
          continue;
        }
        if (height is Map &&
            (point.y < _v(height['min'], -1e6) ||
                point.y > _v(height['max'], 1e6))) {
          continue;
        }
        if (_random.nextDouble() > _v(rule['chance'], 1, along)) continue;
        if (rule['block'] != null || rule['palette'] != null) {
          block = _material(rule);
        }
        break;
      }
    }
    if (!isAir(block)) _blocks[loc] = (block: block, role: role, part: key);
  }

  bool get _full {
    if (_samples > 1250000 || _remaining <= 0 || _blocks.length > 130000) {
      clipped = true;
    }
    return clipped;
  }

  void _grow(
    Json part,
    String key,
    _Axis parent,
    String inherited,
    int depth, {
    _Vector? origin,
    double? heading,
    double? bearing,
    double? at,
    Json? repeat,
    int remaining = 0,
  }) {
    if (_full || depth > 32) return;
    _remaining--;
    final role = part['role'] is String ? part['role'] as String : inherited;
    final t = at ?? _v(part['at'], 1);
    var start = origin ?? parent.at(t);
    final shift = part['offset'];
    if (shift is Map) {
      start = start + _Vector(_v(shift['x']), _v(shift['y']), _v(shift['z']));
    }
    final kind = partKinds.firstWhere(part.containsKey, orElse: () => '');
    if (part[kind] is! Json) return;
    final shape = part[kind] as Json;
    double read(String name, [num fallback = 0]) =>
        _v(shape[name], fallback, t);
    double radius = read('radius', kind == 'stem' ? 0.5 : 2).clamp(.05, 48.0);
    final randomYaw = _random.nextDouble() * 360;
    final yaw = read('azimuth', bearing ?? parent.yaw);
    final pitch = read('pitch', heading ?? parent.pitch);
    final facing = read('facing', bearing ?? randomYaw);
    var axis = parent;
    final rough = read('roughness').clamp(0, 1);
    final jitter = read('jitter').clamp(0, 1);
    void section(
      _Vector center,
      double r,
      double position, {
      bool blob = false,
      double shell = 0,
    }) {
      if (_full) return;
      final rx = (r * read('stretchX', 1)).abs().clamp(.05, 64.0);
      final rz = (r * read('stretchZ', 1)).abs().clamp(.05, 64.0);
      for (var x = -rx.floor(); x <= rx.floor(); x++) {
        for (var z = -rz.floor(); z <= rz.floor(); z++) {
          _samples++;
          final a = (x / rx).abs(), b = (z / rz).abs();
          final edge = switch (shape['section']) {
            'SQUARE' => math.max(a, b),
            'DIAMOND' => a + b,
            'HEX' => math.max(a * .866 + b * .5, b),
            _ => math.sqrt(a * a + b * b),
          };
          if (edge > 1 - rough * _random.nextDouble() * .23) continue;
          if (shell > 0 &&
              edge < 1 - shell / r &&
              position > .03 &&
              position < .97) {
            continue;
          }
          if (jitter > 0 && _random.nextDouble() < jitter) continue;
          _place(
            center + _Vector(x.toDouble(), 0, z.toDouble()),
            part,
            role,
            key,
            position,
            edge,
          );
        }
      }
    }

    switch (kind) {
      case 'stem':
        final fraction = read('lengthScale');
        final length =
            (fraction > 0 && parent.length > 0
                    ? parent.length * fraction
                    : read('length', 8))
                .clamp(.01, 256.0);
        final n = (length * 1.6).ceil();
        final lean = read('lean'),
            bend = read('bend'),
            droop = read('droop'),
            wave = read('wave'),
            sway = read('sway');
        final points = <_Vector>[];
        var center = start;
        for (int i = 0; i <= n && !_full; i++) {
          final progress = i / n;
          final tilt =
              lean * _v(shape['leanCurve'], progress, progress) +
              bend * _v(shape['bendCurve'], progress, progress);
          final headingYaw = (pitch.abs() > 89) ? facing : yaw;
          final slope = pitch - tilt;
          if (i > 0) {
            center =
                center + _Vector.heading(slope, headingYaw).times(length / n);
          }
          final lateral =
              wave * math.sin(2 * math.pi * read('wavePeriods', 1) * progress) +
              sway * math.sin(math.pi * progress);
          final point =
              center +
              _Vector(0, -droop * length * progress * progress, 0) +
              _Vector.heading(0, headingYaw + 90).times(lateral) +
              _Vector.heading(
                0,
                facing + 360 * progress * read('helixTurns', 1),
              ).times(_v(shape['helixRadius'], 0, progress));
          points.add(point);
          final r = (radius * _v(shape['taper'], 1, progress)).clamp(.05, 48.0);
          section(point, r, progress);
        }
        if (points.isNotEmpty) {
          axis = _Axis(points, pitch - bend - lean, yaw, length);
          _tips.add(points.last.key);
        }
      case 'blob':
        final up = read('height', radius).clamp(0.0, 64.0),
            down = read('depth', up).clamp(0.0, 64.0);
        final shell = read('shell');
        final centers = <_Vector>[];
        for (var y = -down.floor(); y <= up.floor() && !_full; y++) {
          final p = (y + down) / math.max(.01, up + down);
          final k = y == 0 ? 0 : y / (y < 0 ? down : up);
          final r =
              radius *
              _v(shape['profile'], math.sqrt(math.max(0, 1 - k * k)), p);
          final point = start + _Vector(0, y.toDouble(), 0);
          centers.add(point);
          section(point, r, p, blob: true, shell: shell);
        }
        if (centers.isNotEmpty) axis = _Axis(centers, pitch, yaw, up + down);
      case 'branches':
        _branch(
          shape,
          key,
          parent,
          role,
          depth,
          read('depth', 1).round().clamp(1, 6),
        );
      case 'cluster':
        final count = read('count', 5).round().clamp(0, 256);
        for (int i = 0; i < count && !_full; i++) {
          final u = (i + .5) / count;
          final a = switch (shape['layout']) {
            'RING' => 360.0 * i / count,
            'LINE' => i < count / 2 ? 180.0 : 0.0,
            'GOLDEN' => 137.507764 * i,
            _ => _random.nextDouble() * 360,
          };
          final r =
              radius *
              switch (shape['layout']) {
                'RING' => 1.0,
                'LINE' => (2 * u - 1).abs(),
                'GOLDEN' => math.sqrt(u),
                _ => math.sqrt(_random.nextDouble()),
              };
          _grow(
            shape['part'],
            '$key.cluster.part',
            parent,
            role,
            depth + 1,
            origin: start + _Vector.heading(0, a).times(r),
            at: u,
            heading: 90 - _v(shape['tilt'], 0, u),
            bearing: a,
          );
        }
    }
    if (part['children'] is List) {
      for (final (i, child) in (part['children'] as List).indexed) {
        if (child is Json) {
          _grow(child, '$key.children.$i', axis, role, depth + 1);
        }
      }
    }
    if (repeat != null && remaining > 0) {
      _branch(repeat, key, axis, role, depth, remaining);
    }
  }

  void _branch(
    Json shape,
    String key,
    _Axis parent,
    String role,
    int depth,
    int remaining,
  ) {
    final along = shape['along'];
    final from = along is Map ? _v(along['from']) : 0.0,
        to = along is Map ? _v(along['to'], 1) : 1.0;
    final count =
        (shape['chance'] == null ? _v(shape['count'], 4) : parent.length)
            .round()
            .clamp(0, 256);
    for (int i = 0; i < count && !_full; i++) {
      final t = from + (to - from) * ((i + .5) / count);
      if (shape['chance'] != null &&
          _random.nextDouble() > _v(shape['chance'], 1, t)) {
        continue;
      }
      final a =
          _v(shape['azimuthOffset']) +
          switch (shape['azimuth']) {
            'GOLDEN' => 137.507764 * i,
            'EVEN' => 360.0 * i / count,
            'ALTERNATE' => 180.0 * i,
            'WHORL' => 360.0 * i / math.max(1, _v(shape['whorl'], 4)),
            'FAN' => (_v(shape['fan'], 40)) * (i - (count - 1) / 2),
            _ => _random.nextDouble() * 360,
          };
      final pitch =
          _v(shape['pitch'], 0, t) +
          (shape['relative'] == true ? parent.pitch : 0);
      _grow(
        shape['part'],
        '$key.branches.part',
        parent,
        role,
        depth + 1,
        at: t,
        origin: parent.at(t),
        heading: pitch,
        bearing: a,
        repeat: shape,
        remaining: remaining - 1,
      );
    }
  }

  void _decorate() {
    if (recipe.doc['decorations'] is! List || _full) return;
    final original = Map.of(_blocks);
    for (final (index, decoration)
        in (recipe.doc['decorations'] as List).indexed) {
      if (decoration is! Json) continue;
      final on = decoration['on'];
      final spot = decoration['at'] ?? 'SIDE';
      final locations = spot == 'TIPS' ? _tips : original.keys;
      for (final pos in locations) {
        if (_full) break;
        final block = original[pos];
        if (block == null ||
            on is List && on.isNotEmpty && !on.contains(block.role) ||
            _random.nextDouble() > _v(decoration['chance'], .3)) {
          continue;
        }
        final (x, y, z) = pos;
        final side = spot == 'SIDE';
        final dy = switch (spot) {
          'BOTTOM' || 'BELOW' => -1,
          'SIDE' => 0,
          _ => 1,
        };
        final length = _v(decoration['length'], 1).round().clamp(1, 32);
        for (int i = 1; i <= length; i++) {
          final p = (x + (side ? 1 : 0), y + dy * i - (side ? i - 1 : 0), z);
          if (_blocks.containsKey(p)) break;
          _blocks[p] = (
            block: _material(decoration),
            role: block.role,
            part: 'decorations.$index',
          );
        }
      }
    }
  }

  Model model([String? subtree]) {
    final model = Model();
    for (final e in _blocks.entries) {
      if (subtree != null &&
          e.value.part != subtree &&
          !e.value.part.startsWith('$subtree.')) {
        continue;
      }
      final (x, y, z) = e.key;
      model.voxels.add((x: x, y: y, z: z, block: e.value.block));
    }
    return model;
  }
}
