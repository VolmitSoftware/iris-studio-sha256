part of 'region.dart';

typedef TerrainDetail = ({RegionCrop bounds, Pixels pixels});
typedef OrbitAnchor = ({double x, double y, double z, double u, double v});

/// Orthographic voxel camera. Each vertical strip shares one traversal of
/// the X/Z grid. Project whole material intervals onto that strip, including
/// their bottom faces, instead of marching one ray per screen pixel.
class RegionOrbit {
  final RegionRenderer region;
  RegionVolume get area => region.area;
  final _faces = <int, Uint32List>{};
  late final _shapes = List<VoxelShape?>.generate(area.palette.length, (i) {
    if (area.diagnosticColors != null || area._air[i] != 0) return null;
    final key = area.palette[i];
    return region._atlas.shape(key.split('[').first.split(':').last, inlineStates(key));
  });
  late final _overhangs = _Overhangs(area, _shapes);
  late final _fluid = region._atlas.face('water', const {}, 'up');
  RegionOrbit(this.region);
  double yaw = math.pi * .25, pitch = .58;
  String? highlight;
  String axis = 'Y';
  SliceBox? bounds;
  // Fit uses a fixed pivot until requested again, so dragging either face
  // cannot make the volume move under the pointer.
  SliceBox? pivot;
  OrbitAnchor? anchor;

  /// Sample one ray at the exact cursor location, through the same cut
  /// faces and transparent texels as the display. Empty space keeps the
  /// previous center of rotation.
  void grab(double u, double v, double density) {
    _paint(Pixels(1, 1), null, null, 0, 1, pick: (u, v, density));
  }

  TerrainDetail? movingDetail(
    double w,
    double h,
    double zoom,
    double dx,
    double dy,
  ) {
    final rect = RegionCrop.visible(
      width,
      height,
      w,
      h,
      zoom,
      dx,
      dy,
      1,
      modelScale: 1,
      pad: false,
    );
    if (rect == null) return null;
    var scale = rect.scale;
    while (scale > 1 && rect.width * rect.height * scale * scale > 220000) {
      scale ~/= 2;
    }
    if (rect.width * rect.height * scale * scale > 390000) return null;
    final crop = RegionCrop(
      rect.left,
      rect.top,
      rect.width,
      rect.height,
      scale,
    );
    final frame = Pixels(crop.width * scale, crop.height * scale);
    _paint(frame, null, crop, 0, frame.width);
    return (bounds: crop, pixels: frame);
  }

  int get width => area.modelSpan == null ? area.width * 2 : 640;
  int get height => area.modelSpan == null
      ? math.max((width * .68).round(), (region._origin * 1.5).ceil())
      : 640;
  void reset() {
    anchor = null;
    yaw = math.pi * .25;
    pitch = .58;
  }

  void turn(double dx, double dy, {double zoom = 1}) {
    final sensitivity = math.max(1.0, zoom);
    // The camera orbits opposite the drag so the near face follows the mouse.
    yaw = (yaw - dx * .008 / sensitivity) % (math.pi * 2);
    pitch = (pitch + dy * .007 / sensitivity).clamp(-1.565, 1.565);
  }

  Uint32List _tile(int id, int side) => _faces.putIfAbsent(id * 6 + side, () {
    final key = area.palette[id], name = key.split('[').first.split(':').last;
    final read = _shapes[id]?.wet == true ? region._atlas.solidFace : region._atlas.face;
    final data = read(
      name,
      inlineStates(key),
      const ['up', 'down', 'east', 'west', 'south', 'north'][side],
    );
    if (!data.any((v) => v != 0)) data.fillRange(0, 256, region._color(id));
    return data;
  });

  Pixels render({int? cut, bool moving = false}) {
    final frame = Pixels(
      moving ? width ~/ 3 : width,
      moving ? height ~/ 3 : height,
    );
    _paint(frame, cut, null, 0, frame.width);
    return frame;
  }

  Future<Pixels?> refine(
    int? cut,
    RegionCrop crop,
    bool Function() active,
  ) async {
    if (!active() ||
        crop.width * crop.height * crop.scale * crop.scale > 9000000) {
      return null;
    }
    final frame = Pixels(crop.width * crop.scale, crop.height * crop.scale);
    final clock = Stopwatch()..start();
    for (int x = 0; x < frame.width; x += 24) {
      if (clock.elapsedMilliseconds >= 7) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) return null;
        clock.reset();
      }
      _paint(frame, cut, crop, x, math.min(x + 24, frame.width));
    }
    return frame;
  }

  void _paint(
    Pixels frame,
    int? cut,
    RegionCrop? crop,
    int start,
    int end, {
    (double, double, double)? pick,
  }) {
    final w = frame.width, h = frame.height, n = area.width;
    final runs = area._runs, offsets = area._offsets, air = area._air;
    final box = area.local((bounds ?? area.limits).withCut(axis, cut));
    final bottom = box.y.$1, limit = box.y.$2 + 1;
    final sx = math.sin(yaw), sz = math.cos(yaw);
    final tilt = math.sin(pitch), up = math.cos(pitch);
    final scale = pick?.$3 ?? crop?.scale.toDouble() ?? w / width;
    var left =
        (pick == null ? crop?.left ?? 0 : pick.$1 - .5 / scale) - width / 2;
    var top =
        (pick == null ? crop?.top ?? 0 : pick.$2 - .5 / scale) - height / 2;
    final fit = pivot == null ? null : area.local(pivot!);
    final verticalSpan =
        fit?.y.length ??
        (area.modelSpan == null ? region._origin : area.height);
    final edges = area.modelSpan == null || area.diagnosticColors != null
        ? null
        : _overhangs;
    final span = ((fit == null ? n : math.max(fit.x.length, fit.z.length)) +
            2 * (edges?.margin ?? 0)) * math.sqrt2;
    final paddedHeight = verticalSpan + 2 * (edges?.verticalMargin ?? 0);
    final centerX = (fit?.x.$1 ?? 0) + (fit?.x.length ?? n) * .5;
    final centerZ = (fit?.z.$1 ?? 0) + (fit?.z.length ?? n) * .5;
    final unit = math.min(
      (width - 16) / span,
      (height - 12) / (paddedHeight * up + span * tilt.abs()),
    );
    if (anchor case final hit?) {
      final x = hit.x - centerX, z = hit.z - centerZ;
      final y = (fit?.y.$1 ?? 0) + verticalSpan * .5 - hit.y;
      left += width / 2 + (x * sz - z * sx) * unit - hit.u;
      top += height / 2 + (y * up + (x * sx + z * sz) * tilt) * unit - hit.v;
    }
    final px = scale * unit, vertical = px * up, depth = px * tilt;
    final midY =
        -top * scale + ((fit?.y.$1 ?? 0) + verticalSpan * .5) * vertical;
    final selected = highlight == null ? -1 : area.palette.indexOf(highlight!);
    final textured = px >= 3 && area.diagnosticColors == null;
    final view = textured ? _overhangs.slice(box) : null;
    final minX = view?.minX ?? box.x.$1, maxX = (view?.maxX ?? box.x.$2) + 1;
    final minZ = view?.minZ ?? box.z.$1, maxZ = (view?.maxZ ?? box.z.$2) + 1;
    final stepX = sx > 0 ? -1 : 1, stepZ = sz > 0 ? -1 : 1;
    final ax = sx.abs() < 1e-9 ? 1e12 : 1 / sx.abs(),
        az = sz.abs() < 1e-9 ? 1e12 : 1 / sz.abs();
    final next = Int32List(h + 1);
    // Skip spans that have already been covered by closer opaque faces.
    int open(int i) {
      while (next[i] != i) {
        next[i] = next[next[i]];
        i = next[i];
      }
      return i;
    }

    final data = frame.rgba;
    for (int u = start; u < end; u++) {
      final side = (left + (u + .5) / scale) / unit;
      final x0 = centerX + side * sz, z0 = centerZ - side * sx;
      final enterX = (sx > 0 ? x0 - maxX : minX - x0) * ax,
          enterZ = (sz > 0 ? z0 - maxZ : minZ - z0) * az;
      var near = math.max(enterX, enterZ);
      final far = math.min(
        enterX + (maxX - minX) * ax,
        enterZ + (maxZ - minZ) * az,
      );
      if (near >= far) continue;
      for (int i = 0; i <= h; i++) {
        next[i] = i;
      }
      int x = (x0 - (near + 1e-7) * sx).floor().clamp(minX, maxX - 1);
      int z = (z0 - (near + 1e-7) * sz).floor().clamp(minZ, maxZ - 1);
      double tx = enterX + (stepX < 0 ? maxX - x : x + 1 - minX) * ax;
      double tz = enterZ + (stepZ < 0 ? maxZ - z : z + 1 - minZ) * az;
      bool east = enterX >= enterZ;
      while (x >= minX && z >= minZ && x < maxX && z < maxZ && near < far) {
        final back = math.min(tx, tz);
        final a = midY - near * depth, b = midY - back * depth;
        final first = math.min(a, b), last = math.max(a, b);
        final extra = view?.columns[x * view.stride + z]?.runs;
        final inside = view == null || box.x.contains(x) && box.z.contains(z);
        final column = inside && extra == null ? area._column(x, z) : -1;
        final stop = column < 0 ? extra?.length ?? 0 : offsets[column + 1];
        // From below, visit the bottom material first. Columns with
        // overhangs have already been split at every cut and material edge.
        final start = column < 0 ? 0 : offsets[column];
        for (int j = start; j < stop; j++) {
          final k = tilt < 0 ? j : stop - 1 - (j - start);
          final run = extra?[k];
          final entry = run == null ? runs[k] : 0;
          final lo = run?.lo ?? math.max(bottom, entry & 65535);
          final id = run?.id ?? (entry >>> 16);
          if (run == null && (lo >= limit || air[id] != 0)) continue;
          final hi = run?.hi ?? (k + 1 == stop
              ? limit
              : math.min(limit, runs[k + 1] & 65535));
          if (hi > lo) {
            final from = (first - hi * vertical).round().clamp(0, h);
            final until = (last - lo * vertical).round().clamp(0, h);
            int row = open(from);
            if (row < until) {
              final color = id < 0 ? 0 : region._color(id);
              final upper = (a - hi * vertical).round(),
                  lower = (a - lo * vertical).round();
              final wall = east ? (stepX < 0 ? 2 : 3) : (stepZ < 0 ? 4 : 5);
              final light = const [255, 130, 170, 215, 198, 182];
              // Separate overlapping passages by fading deeper spans.
              final shade = area.diagnosticColors != null
                  ? ((near / n + .71) * 58).round().clamp(0, 82)
                  : ((x * 13 ^ z * 37) & 7);
              final shape = textured && id >= 0 ? _shapes[id] : null;
              final parts = run?.parts ?? const <_Fragment>[];
              while (row < until) {
                var face = row < upper
                    ? 0
                    : row >= lower
                    ? 1
                    : wall;
                int texel = color, owner = id;
                double? intersection;
                if (shape != null || parts.isNotEmpty) {
                  final hit = _intersectRun(shape, id, parts, selected, face, lo, hi,
                      x0 - x, (midY - row - .5) / vertical, z0 - z,
                      -sx, -depth / vertical, -sz, near, back);
                  if (hit == null) {
                    row = open(row + 1);
                    continue;
                  }
                  owner = hit.id;
                  intersection = hit.t;
                  texel = hit.color;
                  face = hit.side;
                } else if (textured) {
                  final along = face < 2
                      ? (midY - (face == 0 ? hi : lo) * vertical - row - .5) /
                            depth
                      : near;
                  final xx = x0 - along * sx, zz = z0 - along * sz;
                  final uu = face < 2 || !east ? xx : zz;
                  final vv = face < 2 ? zz : (row + .5 - a) / vertical;
                  texel = _tile(
                    id,
                    face,
                  )[((vv * 16).floor() & 15) * 16 + ((uu * 16).floor() & 15)];
                  if (texel == 0) {
                    row = open(row + 1);
                    continue;
                  }
                } else if (face == 0 &&
                    hi > bottom + 1 &&
                    region._coverage[id] < 256) {
                  texel = region._surfaceColor(k, hi - 1);
                }
                final lit = RegionRenderer._shade(texel, light[face] - shade);
                if (selected >= 0 && owner != selected) {
                  if (data[row * w + u] == 0) {
                    data[row * w + u] = (lit & 0xffffff) | 0x28000000;
                  }
                  row = open(row + 1);
                  continue;
                }
                if (pick != null) {
                  final along = intersection ?? (face < 2
                      ? (midY - (face == 0 ? hi : lo) * vertical - .5) / depth
                      : near);
                  anchor = (
                    x: x0 - along * sx,
                    z: z0 - along * sz,
                    y: (midY - along * depth - .5) / vertical,
                    u: pick.$1,
                    v: pick.$2,
                  );
                  return;
                }
                data[row * w + u] = lit;
                final subsequent = open(row + 1);
                next[row] = subsequent;
                row = subsequent;
              }
            }
          }
        }
        near = back;
        east = tx <= tz;
        if (east) {
          x += stepX;
          tx += ax;
        } else {
          z += stepZ;
          tz += az;
        }
      }
    }
  }
}
