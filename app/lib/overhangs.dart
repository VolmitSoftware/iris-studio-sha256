part of 'region.dart';

/// A face that extends into another cell still uses its owner's coordinates,
/// texture and highlight. Offsets point from that cell back to the owner.
typedef _Fragment = ({int id, int dx, int dy, int dz});
typedef _ExtensionRun = ({int lo, int hi, _Fragment part});
typedef _DrawRun = ({int lo, int hi, int id, List<_Fragment> parts});
typedef _DrawColumn = ({int x, int z, List<_DrawRun> runs});

class _OverhangView {
  final SliceBox box;
  final Map<int, _DrawColumn> columns = {};
  final int stride;
  int minX, maxX, minZ, maxZ;
  _OverhangView(this.box, this.stride)
    : minX = box.x.$1,
      maxX = box.x.$2,
      minZ = box.z.$1,
      maxZ = box.z.$2;
}

/// Index only the neighboring columns touched by overhanging geometry. Keep
/// long vertical runs intact, even if a pack repeats a model for every Y.
class _Overhangs {
  final RegionVolume area;
  final _targets = <(int, int), List<_ExtensionRun>>{};
  late final int _stride;
  _OverhangView? _last;
  double margin = 0, verticalMargin = 0;

  _Overhangs(this.area, List<VoxelShape?> shapes) {
    final ranges = [for (final s in shapes) s?.overhang];
    if (ranges.every((b) => b == null)) return;
    final n = area.width;
    final bounds = area.local(area.limits);
    int lowZ = 0, highZ = n - 1;

    void index(int x, int z, int column) {
      final stop = area._offsets[column + 1];
      for (int i = area._offsets[column]; i < stop; i++) {
        final entry = area._runs[i], id = entry >>> 16;
        final b = ranges[id];
        if (b == null) continue;
        final lo = entry & 65535;
        final hi = i + 1 < stop ? area._runs[i + 1] & 65535 : area.height;
        margin = math.max(
          margin,
          math.max(
            math.max(-x - b.x0, x + b.x1 - n),
            math.max(-z - b.z0, z + b.z1 - n),
          ),
        );
        verticalMargin = math.max(
          verticalMargin,
          math.max(-lo - b.y0, hi - 1 + b.y1 - area.height),
        );
        const e = 1e-7;
        for (int a = (b.x0 + e).floor(); a < b.x1 - e; a++) {
          for (int c = (b.z0 + e).floor(); c < b.z1 - e; c++) {
            for (int d = (b.y0 + e).floor(); d < b.y1 - e; d++) {
              if (a == 0 && c == 0 && d == 0) continue;
              lowZ = math.min(lowZ, z + c);
              highZ = math.max(highZ, z + c);
              (_targets[(x + a, z + c)] ??= []).add((
                lo: lo + d,
                hi: hi + d,
                part: (id: id, dx: -a, dy: -d, dz: -c),
              ));
            }
          }
        }
      }
    }

    if (area._modelColumns case final columns?) {
      for (final entry in columns.entries) {
        index(entry.key ~/ n, entry.key % n, entry.value);
      }
    } else {
      for (int x = bounds.x.$1; x <= bounds.x.$2; x++) {
        for (int z = bounds.z.$1; z <= bounds.z.$2; z++) {
          index(x, z, area._column(x, z));
        }
      }
    }
    _stride = highZ - lowZ + 1;
  }

  _OverhangView? slice(SliceBox box) {
    if (_targets.isEmpty) return null;
    if (_last?.box == box) return _last;
    final view = _OverhangView(box, _stride);
    final full = area.local(area.limits);
    // At natural edges the model may protrude. A slicer cut clips both the
    // destination and the owner, so removing a plant leaves no floating tips.
    bool clipped(int v, SliceRange cut, SliceRange all) =>
        v < cut.$1 && cut.$1 > all.$1 || v > cut.$2 && cut.$2 < all.$2;
    for (final entry in _targets.entries) {
      final (x, z) = entry.key;
      if (clipped(x, box.x, full.x) || clipped(z, box.z, full.z)) continue;
      final pieces = <_ExtensionRun>[];
      final edges = <int>{};
      for (final run in entry.value) {
        final p = run.part;
        if (!box.x.contains(x + p.dx) || !box.z.contains(z + p.dz)) continue;
        var lo = math.max(run.lo, box.y.$1 - p.dy);
        var hi = math.min(run.hi, box.y.$2 + 1 - p.dy);
        if (box.y.$1 > full.y.$1) lo = math.max(lo, box.y.$1);
        if (box.y.$2 < full.y.$2) hi = math.min(hi, box.y.$2 + 1);
        if (lo >= hi) continue;
        pieces.add((lo: lo, hi: hi, part: p));
        edges
          ..add(lo)
          ..add(hi);
      }
      if (pieces.isEmpty) continue;
      final inside = box.x.contains(x) && box.z.contains(z);
      final column = inside ? area._column(x, z) : null;
      if (column != null) {
        edges
          ..add(box.y.$1)
          ..add(box.y.$2 + 1);
        for (
          int i = area._offsets[column];
          i < area._offsets[column + 1];
          i++
        ) {
          final y = area._runs[i] & 65535;
          if (box.y.contains(y)) edges.add(y);
        }
      }
      final levels = edges.toList()..sort();
      final runs = <_DrawRun>[];
      for (int i = 1; i < levels.length; i++) {
        final y = levels[i - 1];
        int id = -1;
        if (column != null && box.y.contains(y)) {
          final material = area._runs[area._run(column, y)] >>> 16;
          if (area._air[material] == 0) id = material;
        }
        final parts = [
          for (final piece in pieces)
            if (piece.lo <= y && y < piece.hi) piece.part,
        ];
        if (id >= 0 || parts.isNotEmpty) {
          runs.add((lo: y, hi: levels[i], id: id, parts: parts));
        }
      }
      view.columns[x * _stride + z] = (x: x, z: z, runs: runs);
      view.minX = math.min(view.minX, x);
      view.maxX = math.max(view.maxX, x);
      view.minZ = math.min(view.minZ, z);
      view.maxZ = math.max(view.maxZ, z);
    }
    return _last = view;
  }
}
