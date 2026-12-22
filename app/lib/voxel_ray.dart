part of 'region.dart';

typedef _CellHit = ({double t, int side, int color, int id});

extension _PartialGeometry on RegionOrbit {
  /// The near and far values already clip the ray to this cell. The same
  /// intersection drives texturing, picking and first-person visibility.
  VoxelHit? _intersect(
    VoxelShape? shape,
    int id,
    int entrySide,
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double near,
    double far,
  ) {
    if (near >= far) return null;
    var closest = far;
    int side = entrySide, color = 0;
    int index(int face, double t) {
      final u = face == 2 || face == 3 ? z + dz * t : x + dx * t;
      final v = face < 2 ? z + dz * t : -(y + dy * t);
      return (((v * 16).floor() & 15) << 4) + ((u * 16).floor() & 15);
    }

    if (shape == null) {
      final texel = _tile(id, entrySide)[index(entrySide, near)];
      return texel == 0 ? null : (t: near, side: entrySide, color: texel);
    }
    if (shape.hasPlanes) {
      final hit = shape.intersect(x, y, z, dx, dy, dz, near, far);
      if (hit != null) {
        closest = hit.t;
        color = hit.color;
        side = hit.side;
      }
    } else {
      if (shape.crossed) {
        for (int dir = -1; dir <= 1; dir += 2) {
          final denom = dx - dir * dz;
          if (denom.abs() < 1e-9) continue;
          final t = (-x + dir * z + (dir < 0 ? 1 : 0)) / denom;
          if (t < near - 1e-8 || t >= closest) continue;
          final sample = _tile(id, 5)[index(5, t)];
          if (sample == 0) continue;
          closest = t;
          color = sample;
          side = 4;
        }
      }
      for (final b in shape.boxes) {
        double from = near, to = closest;
        int face = entrySide;
        if (dx.abs() < 1e-10) {
          if (x < b.x0 || x >= b.x1) continue;
        } else {
          final hit = ((dx > 0 ? b.x0 : b.x1) - x) / dx;
          if (hit > from) {
            from = hit;
            face = dx > 0 ? 3 : 2;
          }
          to = math.min(to, ((dx > 0 ? b.x1 : b.x0) - x) / dx);
          if (to <= from) continue;
        }
        if (dy.abs() < 1e-10) {
          if (y < b.y0 || y >= b.y1) continue;
        } else {
          final hit = ((dy > 0 ? b.y0 : b.y1) - y) / dy;
          if (hit > from) {
            from = hit;
            face = dy > 0 ? 1 : 0;
          }
          to = math.min(to, ((dy > 0 ? b.y1 : b.y0) - y) / dy);
          if (to <= from) continue;
        }
        if (dz.abs() < 1e-10) {
          if (z < b.z0 || z >= b.z1) continue;
        } else {
          final hit = ((dz > 0 ? b.z0 : b.z1) - z) / dz;
          if (hit > from) {
            from = hit;
            face = dz > 0 ? 5 : 4;
          }
          to = math.min(to, ((dz > 0 ? b.z1 : b.z0) - z) / dz);
        }
        if (from + 1e-8 >= to) continue;
        final sample = _tile(id, face)[index(face, from)];
        if (sample == 0) continue;
        closest = from;
        side = face;
        color = sample;
      }
    }
    if (shape.wet && closest > near + 1e-7) {
      final fluid = _fluid[index(entrySide, near)];
      if (color == 0) {
        if (fluid == 0) return null;
        return (t: near, side: entrySide, color: fluid);
      }
      // A recessed face is visible through water. A flush face stays dry.
      // Walk rays vary in length across the FOV. Convert the interval
      // before the hit to block units, matching the icon renderer.
      final depth = (closest - near) * math.sqrt(dx * dx + dy * dy + dz * dz);
      final alpha = ((fluid >>> 24) * math.min(1.0, depth)).round();
      int mix(int shift) =>
          (((color >> shift) & 255) * (255 - alpha) +
              ((fluid >> shift) & 255) * alpha) ~/
          255;
      color = 0xff000000 | mix(0) | (mix(8) << 8) | (mix(16) << 16);
    }
    return color == 0 ? null : (t: closest, side: side, color: color);
  }

  // Only the resident material can fill the cell with water. A neighbor
  // contributes its textured faces in its own (unclipped) model coordinates.
  _CellHit? _intersectCell(
    VoxelShape? shape,
    int id,
    List<_Fragment> parts,
    int selected,
    int face,
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double near,
    double far,
  ) {
    if (near >= far) return null;
    var hit = id < 0
        ? null
        : _intersect(shape, id, face, x, y, z, dx, dy, dz, near, far);
    var owner = id;
    for (final part in parts) {
      final prefer = selected >= 0 && selected == part.id && owner != selected;
      if (selected >= 0 &&
          owner == selected &&
          hit != null &&
          part.id != selected) {
        continue;
      }
      final other = _shapes[part.id]!.intersect(
        x - part.dx,
        y - part.dy,
        z - part.dz,
        dx,
        dy,
        dz,
        near,
        prefer ? far : hit?.t ?? far,
      );
      if (other != null && (hit == null || prefer || other.t < hit.t - 1e-7)) {
        hit = other;
        owner = part.id;
      }
    }
    return hit == null
        ? null
        : (t: hit.t, side: hit.side, color: hit.color, id: owner);
  }

  /// Orbit scans a whole vertical run at once. Only inspect the individual
  /// blocks between this row's entry and exit heights, nearest first.
  _CellHit? _intersectRun(
    VoxelShape? shape,
    int id,
    List<_Fragment> parts,
    int selected,
    int face,
    int lo,
    int hi,
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double near,
    double far,
  ) {
    var t = near;
    if (dy.abs() > 1e-10) {
      t = math.max(t, ((dy > 0 ? lo : hi) - y) / dy);
      far = math.min(far, ((dy > 0 ? hi : lo) - y) / dy);
    }
    int block = (y + (t + 1e-8) * dy).floor().clamp(lo, hi - 1);
    while (block >= lo && block < hi && t < far) {
      final next = dy.abs() < 1e-10
          ? far
          : math.min(far, ((dy > 0 ? block + 1 : block) - y) / dy);
      final hit = _intersectCell(
        shape,
        id,
        parts,
        selected,
        face,
        x,
        y - block,
        z,
        dx,
        dy,
        dz,
        t,
        next,
      );
      if (hit != null) return hit;
      t = next;
      block += dy > 0 ? 1 : -1;
      face = dy > 0 ? 1 : 0;
    }
    return null;
  }
}
