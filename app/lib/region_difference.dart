part of 'region.dart';

/// Counts the actual changed blocks, including any effects on later generation.
/// Both inputs may have different palette order and chunk storage order.
class RegionDifference {
  final int blocks, columns;
  final ({int x, int y, int z})? nearest;
  const RegionDifference._(this.blocks, this.columns, this.nearest);

  static Future<RegionDifference?> compare(
    RegionVolume before,
    RegionVolume after,
    bool Function() active,
  ) async {
    if (before._modelColumns != null ||
        after._modelColumns != null ||
        before.limits != after.limits ||
        before.width != after.width) {
      throw const FormatException('Compare the same region and build limits.');
    }
    final names = <String, int>{};
    Int32List ids(RegionVolume v) => Int32List.fromList([
      for (final block in v.palette)
        names.putIfAbsent(block, () => names.length),
    ]);
    final oldIds = ids(before), newIds = ids(after);
    final size = before.width;
    int blocks = 0, columns = 0, distance = size * size * 2;
    ({int x, int y, int z})? nearest;
    for (int u = 0; u < size; u++) {
      if (u % 32 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) return null;
      }
      for (int v = 0; v < size; v++) {
        final a = before._column(u, v), b = after._column(u, v);
        final endA = before._offsets[a + 1], endB = after._offsets[b + 1];
        int i = before._offsets[a], j = after._offsets[b], y = 0, highest = -1;
        while (y < before.height) {
          final nextA = i + 1 < endA
              ? before._runs[i + 1] & 65535
              : before.height;
          final nextB = j + 1 < endB
              ? after._runs[j + 1] & 65535
              : after.height;
          final next = math.min(nextA, nextB);
          if (oldIds[before._runs[i] >>> 16] != newIds[after._runs[j] >>> 16]) {
            blocks += next - y;
            highest = next - 1;
          }
          if (next == nextA) i++;
          if (next == nextB) j++;
          y = next;
        }
        if (highest < 0) continue;
        columns++;
        final dx = u - size ~/ 2, dz = v - size ~/ 2, d = dx * dx + dz * dz;
        if (d < distance) {
          nearest = (
            x: after.startX + u,
            y: after.floor + highest,
            z: after.startZ + v,
          );
          distance = d;
        }
      }
    }
    return RegionDifference._(blocks, columns, nearest);
  }
}
