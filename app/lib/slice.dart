part of 'region.dart';

typedef SliceRange = (int, int);
typedef SliceBox = ({SliceRange x, SliceRange y, SliceRange z});

extension SliceLimits on SliceRange {
  int get length => $2 - $1 + 1;
  bool contains(int coordinate) => coordinate >= $1 && coordinate <= $2;
  SliceRange shift(int delta) => ($1 + delta, $2 + delta);
}

/// Inclusive block coordinates. Keep selections in source space so rotating
/// the camera never changes which columns or material runs are visible.
extension SliceBounds on SliceBox {
  SliceRange along(String axis) => switch (axis) {
    'X' => x,
    'Y' => y,
    'Z' => z,
    _ => throw const FormatException('Expected X, Y or Z.'),
  };

  SliceBox withRange(String axis, SliceRange range) => (
    x: axis == 'X' ? range : x,
    y: axis == 'Y' ? range : y,
    z: axis == 'Z' ? range : z,
  );

  SliceBox withCut(String axis, int? value) {
    if (value == null) return this;
    final r = along(axis);
    return withRange(axis, (r.$1, value.clamp(r.$1, r.$2)));
  }

  /// Uncut faces follow changes in size. A cut stays on its original block
  /// while that block still exists, including when a model grows downwards.
  SliceBox adapt(SliceBox previous, SliceBox next) {
    SliceRange fit(SliceRange r, SliceRange before, SliceRange after) => (
      r.$1 == before.$1 ? after.$1 : r.$1.clamp(after.$1, after.$2),
      r.$2 == before.$2 ? after.$2 : r.$2.clamp(after.$1, after.$2),
    );
    return (
      x: fit(x, previous.x, next.x),
      y: fit(y, previous.y, next.y),
      z: fit(z, previous.z, next.z),
    );
  }

  Map<String, List<int>> get coordinates => {
    'x': [x.$1, x.$2],
    'y': [y.$1, y.$2],
    'z': [z.$1, z.$2],
  };

  SliceBox parse(Object? input) {
    if (input == null) return this;
    if (input is! Map ||
        input.keys.any((k) => !const ['x', 'y', 'z'].contains(k))) {
      throw const FormatException('Use x, y and z ranges.');
    }
    SliceRange range(String key, SliceRange full) {
      if (!input.containsKey(key)) return full;
      final pair = input[key];
      if (pair case [final int low, final int high]
          when low <= high && full.contains(low) && full.contains(high)) {
        return (low, high);
      }
      throw FormatException(
        'Expected $key [min,max] within ${full.$1} to ${full.$2}.',
      );
    }

    return (x: range('x', x), y: range('y', y), z: range('z', z));
  }
}

extension ChunkLimits on Chunk {
  SliceBox get limits => (
    x: (16 * x, 16 * x + 15),
    y: (minY, minY + height - 1),
    z: (16 * z, 16 * z + 15),
  );
}
