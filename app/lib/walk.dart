part of 'region.dart';

/// First-person inspection of the same read-only voxel runs as the orbit view.
/// All positions here are local block coordinates, with Y at the feet.
class RegionWalk {
  final RegionOrbit scene;
  RegionVolume get area => scene.area;
  late final box = area.local(scene.bounds ?? area.limits);
  double x = 0, y = 0, z = 0, yaw = 0, pitch = -.14, fov = 75;
  double _velocity = 0;
  bool grounded = true;
  final keys = <String>{};
  RegionWalk(this.scene);
  String get location =>
      'X ${area.startX + x.floor()}   Y ${area.floor + y.floor()}   Z ${area.startZ + z.floor()}';
  late final _solid = [
    for (final (id, block) in area.palette.indexed)
      !isAir(block) &&
          scene._shapes[id]?.crossed != true &&
          !const {
            'vine',
            'torch',
          }.contains(block.split('[').first.split(':').last),
  ];

  // Return the top of the highest intersecting element. This lets a foot
  // land on a half slab without also lifting it onto the missing half.
  double? _contact(double a, double b, double c) {
    double? top;
    for (int i = (a - .29).floor(); i <= (a + .29).floor(); i++) {
      for (int j = (c - .29).floor(); j <= (c + .29).floor(); j++) {
        if (!box.x.contains(i) || !box.z.contains(j)) return double.infinity;
        final column = area._column(i, j);
        for (int k = (b + .00001).floor(); k <= (b + 1.79).floor(); k++) {
          if (k > box.y.$2) break;
          if (k < box.y.$1) {
            top = box.y.$1.toDouble();
            continue;
          }
          final id = area._runs[area._run(column, k)] >>> 16;
          if (!_solid[id]) continue;
          final shape = scene._shapes[id];
          if (shape == null) {
            top = math.max(top ?? 0, k + 1.0);
            continue;
          }
          for (final part in shape.boxes) {
            if (a + .29 <= i + part.x0 ||
                a - .29 >= i + part.x1 ||
                c + .29 <= j + part.z0 ||
                c - .29 >= j + part.z1 ||
                b + 1.79 <= k + part.y0 ||
                b + .00001 >= k + part.y1) {
              continue;
            }
            top = math.max(top ?? 0, k + part.y1);
          }
        }
      }
    }
    return top;
  }

  bool _blocked(double a, double b, double c) => _contact(a, b, c) != null;

  /// Prefer the clicked surface. A wall or a plant may need a nearby
  /// landing with two clear cells above a supporting block.
  bool spawn({OrbitAnchor? hit}) {
    final u = (hit?.x.floor() ?? (box.x.$1 + box.x.$2 + 1) ~/ 2).clamp(
      box.x.$1,
      box.x.$2,
    );
    final w = (hit?.z.floor() ?? (box.z.$1 + box.z.$2 + 1) ~/ 2).clamp(
      box.z.$1,
      box.z.$2,
    );
    var best = double.infinity;
    for (int r = 0; r <= 12 && r * r <= best; r++) {
      for (int a = u - r; a <= u + r; a++) {
        for (int c = w - r; c <= w + r; c++) {
          if (!box.x.contains(a) ||
              !box.z.contains(c) ||
              (a - u).abs() < r && (c - w).abs() < r) {
            continue;
          }
          final col = area._column(a, c);
          var end = box.y.$2 + 1;
          for (
            int k = area._offsets[col + 1] - 1;
            k >= area._offsets[col];
            k--
          ) {
            final entry = area._runs[k], start = entry & 65535;
            if (start >= end) continue;
            if (end <= box.y.$1) break;
            final id = entry >>> 16;
            double landing = end.toDouble();
            if (scene._shapes[id] case final shape?) {
              landing = double.negativeInfinity;
              for (final part in shape.boxes) {
                if (part.x0 < .79 &&
                    part.x1 > .21 &&
                    part.z0 < .79 &&
                    part.z1 > .21) {
                  landing = math.max(landing, end - 1 + part.y1);
                }
              }
            }
            if (_solid[id] &&
                landing.isFinite &&
                !_blocked(a + .5, landing, c + .5)) {
              final dy = hit == null ? 0.0 : landing - hit.y;
              final d = (a - u) * (a - u) + (c - w) * (c - w) + dy * dy;
              if (d < best) {
                best = d;
                x = a + .5;
                y = landing;
                z = c + .5;
              }
              if (hit == null) break;
            }
            end = start;
          }
        }
      }
    }
    yaw = -scene.yaw;
    _velocity = 0;
    grounded = true;
    return best.isFinite;
  }

  void look(double dx, double dy) {
    yaw += dx * .004;
    pitch = (pitch - dy * .004).clamp(-1.54, 1.54);
  }

  bool resume(RegionWalk old) {
    x = old.x;
    y = old.y + old.area.floor - area.floor;
    z = old.z;
    pitch = old.pitch;
    yaw = old.yaw;
    fov = old.fov;
    _velocity = old._velocity;
    keys.addAll(old.keys);
    if (_blocked(x, y, z)) {
      return spawn(hit: (x: x, y: y, z: z, u: 0, v: 0));
    }
    grounded = old.grounded && _blocked(x, y - .02, z);
    return true;
  }

  bool step(double seconds) {
    if (keys.isEmpty && grounded) return false;
    int key(String a, [String? b]) =>
        keys.contains(a) || keys.contains(b) ? 1 : 0;
    final forward = key('W', 'ARROWUP') - key('S', 'ARROWDOWN');
    final right = key('D') - key('A');
    final strafe = key('ARROWRIGHT') - key('ARROWLEFT');
    final speed =
        (key('SHIFT') == 1 ? 6.6 : 4.3) /
        (forward != 0 && right != 0 ? math.sqrt2 : 1);
    for (double left = seconds.clamp(0, .12); left > 0; left -= .012) {
      final dt = math.min(.012, left);
      yaw += strafe * dt * 1.8;
      final s = math.sin(yaw), c = math.cos(yaw);
      if (grounded && key('SPACE') == 1) {
        _velocity = 8.5;
        grounded = false;
      }
      void move(double a, double b) {
        if (_contact(a, y, b) case final top?) {
          if (!grounded ||
              top > y + 1 ||
              _blocked(a, top, b) ||
              _blocked(x, top, z)) {
            return;
          }
          y = top;
        }
        x = a;
        z = b;
      }

      move(x + speed * dt * (forward * s + right * c), z);
      move(x, z + speed * dt * (right * s - forward * c));
      _velocity = math.max(-32, _velocity - 26 * dt);
      final next = y + _velocity * dt;
      grounded = false;
      if (_contact(x, next, z) case final top?) {
        if (_velocity < 0) {
          grounded = true;
          y = top;
        }
        _velocity = 0;
      } else {
        y = next;
      }
    }
    return true;
  }

  // A small moving window avoids binary-searching the column runs at every
  // ray step. Zero is empty and material IDs are offset by one.
  final _cells = Uint32List(128 * 128 * 128);
  // Material IDs fit in 16 bits. Larger values point to a shared run of
  // neighboring faces, keeping empty steps and ordinary cubes inexpensive.
  static const _extended = 65537;
  final _extra = <_DrawRun>[];
  int _x = 0, _y = 0, _z = 0;
  bool _ready = false;
  void _cache() {
    if (_ready &&
        (x - _x - 64).abs() < 10 &&
        (y - _y - 64).abs() < 10 &&
        (z - _z - 64).abs() < 10) {
      return;
    }
    _x = x.floor() - 64;
    _y = y.floor() - 64;
    _z = z.floor() - 64;
    if (_ready) _cells.fillRange(0, _cells.length, 0);
    _ready = true;
    for (
      int a = math.max(_x, box.x.$1);
      a <= math.min(_x + 127, box.x.$2);
      a++
    ) {
      for (
        int c = math.max(_z, box.z.$1);
        c <= math.min(_z + 127, box.z.$2);
        c++
      ) {
        final i = area._column(a, c), base = ((a - _x) << 14) + ((c - _z) << 7);
        int end = math.min(_y + 128, box.y.$2 + 1);
        for (int k = area._offsets[i + 1] - 1; k >= area._offsets[i]; k--) {
          final entry = area._runs[k], id = entry >>> 16;
          final start = math.max(math.max(_y, box.y.$1), entry & 65535);
          if (start >= end) continue;
          if (area._air[id] == 0) {
            _cells.fillRange(base + start - _y, base + end - _y, id + 1);
          }
          end = start;
          if (end <= _y) break;
        }
      }
    }
    _extra.clear();
    final view = scene._overhangs.slice(box);
    if (view == null) return;
    for (final column in view.columns.values) {
      final a = column.x - _x, c = column.z - _z;
      if (a < 0 || a >= 128 || c < 0 || c >= 128) continue;
      final base = (a << 14) + (c << 7);
      for (final run in column.runs) {
        if (run.parts.isEmpty) continue;
        final lo = math.max(0, run.lo - _y), hi = math.min(128, run.hi - _y);
        if (lo >= hi) continue;
        _cells.fillRange(base + lo, base + hi, _extended + _extra.length);
        _extra.add(run);
      }
    }
  }

  /// Pinhole camera with horizontal field of view. Traverse voxel boundaries
  /// in distance order and continue through transparent texture samples.
  Pixels render(int width, int height) {
    _cache();
    final frame = Pixels(width, height);
    final scale = 2 * math.tan(fov * math.pi / 360) / width;
    final sy = math.sin(yaw),
        cy = math.cos(yaw),
        sp = math.sin(pitch),
        cp = math.cos(pitch);
    final eye = y + 1.62;
    final origin =
        ((x.floor() - _x) << 14) + ((z.floor() - _z) << 7) + eye.floor() - _y;
    final fx = x - x.floor(), fy = eye - eye.floor(), fz = z - z.floor();
    for (int j = 0; j < height; j++) {
      final v = (height / 2 - j - .5) * scale;
      final dy = sp + v * cp, front = cp - v * sp;
      final ay = 1 / math.max(1e-12, dy.abs()), stepY = dy > 0 ? 1 : -1;
      final firstY = (dy > 0 ? 1 - fy : fy) * ay;
      final sky = RegionRenderer._shade(
        0xffffd9ab,
        (250 - 55 * dy).round().clamp(155, 255),
      );
      for (int i = 0; i < width; i++) {
        final u = (i + .5 - width / 2) * scale;
        final dx = sy * front + cy * u, dz = -cy * front + sy * u;
        final ax = 1 / math.max(1e-12, dx.abs()),
            az = 1 / math.max(1e-12, dz.abs());
        final stepX = dx > 0 ? 16384 : -16384, stepZ = dz > 0 ? 128 : -128;
        var tx = (dx > 0 ? 1 - fx : fx) * ax,
            ty = firstY,
            tz = (dz > 0 ? 1 - fz : fz) * az;
        final far = 51 / math.sqrt(1 + u * u + v * v);
        int idx = origin, color = sky;
        while (true) {
          final double t;
          int side;
          if (tx < ty && tx < tz) {
            t = tx;
            tx += ax;
            idx += stepX;
            side = dx > 0 ? 3 : 2;
          } else if (ty < tz) {
            t = ty;
            ty += ay;
            idx += stepY;
            side = dy > 0 ? 1 : 0;
          } else {
            t = tz;
            tz += az;
            idx += stepZ;
            side = dz > 0 ? 5 : 4;
          }
          if (t > far) break;
          final cell = _cells[idx];
          if (cell == 0) continue;
          final run = cell >= _extended ? _extra[cell - _extended] : null;
          final id = run?.id ?? cell - 1;
          final shape = id < 0 ? null : scene._shapes[id];
          int texel = 0;
          var distance = t;
          if (run != null || shape != null) {
            final hit = scene._intersectCell(
              shape,
              id,
              run?.parts ?? const [],
              -1,
              side,
              x - ((idx >> 14) + _x),
              eye - ((idx & 127) + _y),
              z - (((idx >> 7) & 127) + _z),
              dx,
              dy,
              dz,
              t,
              math.min(tx, math.min(ty, tz)),
            );
            if (hit == null) continue;
            distance = hit.t;
            texel = hit.color;
            side = hit.side;
          } else {
            final a = side == 2 || side == 3 ? z + dz * t : x + dx * t;
            final b = side < 2 ? z + dz * t : -(eye + dy * t);
            texel = scene._tile(
              id,
              side,
            )[((b * 16).floor() & 15) * 16 + ((a * 16).floor() & 15)];
          }
          if (texel == 0) continue;
          final light = const [255, 132, 178, 215, 198, 182][side];
          final fog = (distance / far * 1.6 - .6).clamp(0.0, 1.0);
          color =
              RegionRenderer._shade(texel, (light * (1 - fog)).round()) +
              (RegionRenderer._shade(sky, (fog * 255).round()) & 0xffffff);
          break;
        }
        frame.rgba[j * width + i] = color;
      }
    }
    return frame;
  }
}
