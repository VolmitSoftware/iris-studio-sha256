part of 'atlas.dart';

/// Model bounds in block coordinates, after the block state's quarter turns.
class VoxelBox {
  final double x0, y0, z0, x1, y1, z1;
  const VoxelBox(this.x0, this.y0, this.z0, this.x1, this.y1, this.z1);
}

class VoxelShape {
  final List<VoxelBox> boxes;
  final bool crossed, wet;
  final List<_Surface> _planes;
  const VoxelShape(this.boxes, this.crossed, this.wet) : _planes = const [];
  const VoxelShape._(this.boxes, this.crossed, this.wet, this._planes);

  bool get hasPlanes => _planes.isNotEmpty;

  /// Unclipped bounds of the textured faces, including the fourth corner
  /// of rotated quads. Collision boxes remain local to the owning block.
  VoxelBox? get overhang {
    double x0 = 0, y0 = 0, z0 = 0, x1 = 1, y1 = 1, z1 = 1;
    for (final face in _planes) {
      for (final point in [face.a, face.b, face.c, face.b + face.c - face.a]) {
        final x = (point.x + 8) / 16;
        final y = (point.y + 8) / 16;
        final z = (point.z + 8) / 16;
        x0 = math.min(x0, x);
        y0 = math.min(y0, y);
        z0 = math.min(z0, z);
        x1 = math.max(x1, x);
        y1 = math.max(y1, y);
        z1 = math.max(z1, z);
      }
    }
    // Ignore quarter-turn roundoff at the face of a cube.
    const epsilon = 1e-7;
    if (x0 >= -epsilon && y0 >= -epsilon && z0 >= -epsilon &&
        x1 <= 1 + epsilon && y1 <= 1 + epsilon && z1 <= 1 + epsilon) {
      return null;
    }
    return VoxelBox(x0, y0, z0, x1, y1, z1);
  }

  VoxelHit? intersect(
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double near,
    double far,
  ) {
    VoxelHit? result;
    for (final plane in _planes) {
      final hit = plane.hit(x, y, z, dx, dy, dz, near, result?.t ?? far);
      if (hit == null) continue;
      if (result != null && (result.t - hit.t).abs() < 1e-7) {
        result = (
          t: hit.t,
          side: hit.side,
          color: _over(hit.color, result.color),
        );
      } else {
        result = hit;
      }
    }
    return result;
  }
}

extension ModelGeometry on Atlas {
  /// Fluids have their own front surface in the orbit and walking cameras.
  Uint32List solidFace(String name, Map<String, String> state, String side) =>
      _face(name, state, side, false);

  /// Full cubes stay on the fast path. Read partial shapes from the same
  /// block state and multipart models as the sprite browser.
  VoxelShape? shape(String name, Map<String, String> state) {
    if (!blocks.contains(name)) return null;
    final geometry = _geometry(name, state);
    if (geometry != null) return geometry.shape;
    final boxes = <VoxelBox>[];
    var crossed = false;
    for (final spec in models(name, state)) {
      final model = _read('models/${spec["model"].split(":").last}');
      _Point position(List point) =>
          _Point.read(point)
              .rotate('x', -(spec['x'] ?? 0))
              .rotate('y', -(spec['y'] ?? 0));
      for (final element in model['elements']) {
        if (element['rotation'] case final Json rotation) {
          if (rotation['axis'] == 'y' &&
              rotation['angle'].abs() == 45 &&
              element['from'][2] == 8 &&
              element['to'][2] == 8) {
            crossed = true;
            continue;
          }
          return null;
        }
        final a = position(element['from']), b = position(element['to']);
        double unit(double v) => (v + 8).round().clamp(0, 16) / 16;
        final box = VoxelBox(
          unit(math.min(a.x, b.x)),
          unit(math.min(a.y, b.y)),
          unit(math.min(a.z, b.z)),
          unit(math.max(a.x, b.x)),
          unit(math.max(a.y, b.y)),
          unit(math.max(a.z, b.z)),
        );
        if (box.x0 == 0 &&
            box.y0 == 0 &&
            box.z0 == 0 &&
            box.x1 == 1 &&
            box.y1 == 1 &&
            box.z1 == 1) {
          return null;
        }
        if (box.x0 < box.x1 && box.y0 < box.y1 && box.z0 < box.z1) {
          boxes.add(box);
        }
      }
    }
    if (boxes.isEmpty && !crossed) return null;
    return VoxelShape(
      boxes,
      crossed,
      Atlas.containsWater(name, state['waterlogged']),
    );
  }
}
