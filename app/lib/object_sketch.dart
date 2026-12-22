part of 'live_region.dart';

/// A lightweight placement sample. The desktop worker evaluates the full
/// Iris rules, including carving supports, biome transitions and rotations.
class _Footprint {
  final Model model;
  int left = 0, right = 0, near = 0, far = 0, low = 0, high = 0;
  final int centerY;
  _Footprint(this.model, {this.centerY = 0}) {
    final first = model.voxels.first;
    left = right = first.x;
    near = far = first.z;
    low = high = first.y;
    for (final cell in model.voxels) {
      left = math.min(left, cell.x);
      right = math.max(right, cell.x);
      near = math.min(near, cell.z);
      far = math.max(far, cell.z);
      low = math.min(low, cell.y);
      high = math.max(high, cell.y);
    }
  }
}

Future<Map<int, List<int>>> _placeObjects(
  RegionInput source,
  bool Function() active,
  Map<int, List<Json>> placements,
  Uint16List surface,
  Uint16List regions,
  Int32List water,
  int Function(int, int) ground,
  int Function(String) register,
  int top,
  int worldFloor,
  Map<int, List<(int, int, int)>> gaps,
  Map<int, int> dryMaterials,
  void Function()? onSampled,
) async {
  final columns = <int, List<int>>{};
  if (placements.values.every((rows) => rows.isEmpty)) return columns;
  final pack = source.pack;
  final recipes = <String, Recipe>{};
  final samples = <(String, int), _Footprint?>{};
  final invalid = <String>{};
  final memo = <(String, bool), int>{};
  final spaced = <String, List<(int, int, int)>>{};
  // The unpaired sketch keeps both sides of a comparison in browser memory.
  // Sample whole objects across the region for exceptionally dense designs.
  // The draft and the engine still receive the original density.
  const targetCells = 512 * 512 * 8;
  var remaining = targetCells * 2;
  var limited = false;
  void sampled() {
    if (!limited) onSampled?.call();
    limited = true;
  }

  _Footprint? load(String name, math.Random random) {
    if (invalid.contains(name)) return null;
    final key = name.split('#').first;
    try {
      final path = '$key.json';
      if (key.startsWith('procedural/') && pack.files.containsKey(path)) {
        final recipe = recipes.putIfAbsent(key, () => Recipe(pack.read(path)));
        final count = numberOr(recipe.doc['variants'], 6).round().clamp(1, 64);
        final variant = name.contains('#')
            ? int.tryParse(name.split('#').last)
            : random.nextInt(count);
        if (variant == null || variant < 0 || variant >= count) return null;
        return samples.putIfAbsent((key, variant), () {
          final seed = recipe.doc['seed'];
          final model = Growth(
            pack,
            recipe,
            seed is int ? seed : 1337,
            variant,
          ).model();
          return model.voxels.isEmpty ? null : _Footprint(model);
        });
      }
      return samples.putIfAbsent((key, 0), () {
        final bytes = pack.files['objects/$key.iob'];
        if (bytes == null) return null;
        final fixed = FixedObject.read(bytes);
        return fixed.model.voxels.isEmpty
            ? null
            : _Footprint(fixed.model, centerY: fixed.height ~/ 2);
      });
    } on FormatException {
      invalid.add(name);
      return null;
    }
  }

  // Keep a separate random stream for each chunk and rule. Adding an object
  // should not shuffle all the existing trees in the comparison.
  final clock = Stopwatch()..start();
  for (int x = 0; x < 512; x += 16) {
    for (int z = 0; z < 512; z += 16) {
      final i = (z + 8) * 512 + x + 8;
      for (final id in [surface[i], if (regions[i] != surface[i]) regions[i]]) {
        final rows = placements[id];
        if (rows == null) continue;
        for (final (index, row) in rows.indexed) {
          final ids = row['place'] as List;
          final key = ids.join(',');
          final separation = numberOr(
            row['separation'],
            0,
          ).round().clamp(0, 128);
          final requested = separation > 0
              ? 1
              : numberOr(row['density'], 1).round();
          if (requested < 1) continue;
          final n = math.min(requested, 256);
          final salt =
              source.seed ^
              ((source.x + x ~/ 16) * 73856093) ^
              ((source.z + z ~/ 16) * 19349663) ^
              (index * 83492791) ^
              (id * 65537);
          final random = math.Random(salt);
          final chance = numberOr(row['chance'], 1).clamp(0, 1);
          if (random.nextDouble() >= chance) {
            continue;
          }
          if (requested > n) sampled();
          late final thinning = math.Random(salt ^ 0x49a3f);
          final under = row['underwater'] == true,
              afloat = row['onwater'] == true;
          final mode = row['mode'] ?? 'CENTER_HEIGHT';
          final hanging = mode == 'CEILING_HANG';
          final cave = hanging || row['carvingSupport'] == 'CARVING_ONLY';
          final shift = resolveMaterial(pack, row['translate']);
          final dy = numberOr(shift?['y'], 0).round().clamp(-128, 128);
          final dx = numberOr(shift?['x'], 0).round().clamp(-128, 128);
          final dz = numberOr(shift?['z'], 0).round().clamp(-128, 128);
          for (int j = 0; j < n; j++) {
            if (clock.elapsedMilliseconds >= 9) {
              await Future<void>.delayed(Duration.zero);
              if (!active()) throw const FormatException('Estimate cancelled');
              clock.reset();
            }
            final u = x + random.nextInt(16) + dx,
                v = z + random.nextInt(16) + dz;
            if (u < 0 || u >= 512 || v < 0 || v >= 512) continue;
            final base = ground(u, v), wet = water[v * 512 + u];
            if (!cave &&
                mode != 'FLOATING' &&
                (wet > base) != (under || afloat)) {
              continue;
            }
            final anchors = spaced.putIfAbsent(key, () => []);
            if (separation > 0 &&
                anchors.any((a) {
                  final r = math.max(a.$3, separation);
                  final x = u - a.$1, z = v - a.$2;
                  return x * x + z * z < r * r;
                })) {
              continue;
            }
            final object = load(
              ids[random.nextInt(ids.length)].toString(),
              random,
            );
            if (object == null) continue;
            final cost = object.model.voxels.length;
            final span =
                math.min(512, object.right - object.left + 1) *
                math.min(512, object.far - object.near + 1);
            final demand = n * chance * math.max(cost, span) * 1024;
            if (remaining < cost ||
                (demand > targetCells &&
                    thinning.nextDouble() * demand > targetCells)) {
              sampled();
              continue;
            }
            int height(int a, int b) => afloat
                ? math.max(ground(a, b), water[b * 512 + a])
                : ground(a, b);
            var anchor = height(u, v);
            final minimum = const {
              'MIN_HEIGHT',
              'FAST_MIN_HEIGHT',
              'MIN_STILT',
              'FAST_MIN_STILT',
            }.contains(mode);
            if (minimum ||
                const {
                  'MAX_HEIGHT',
                  'FAST_MAX_HEIGHT',
                  'STILT',
                  'FAST_STILT',
                  'ERODE_STILT',
                }.contains(mode)) {
              for (
                int bx = math.max(0, u + object.left);
                bx <= math.min(511, u + object.right);
                bx++
              ) {
                for (
                  int bz = math.max(0, v + object.near);
                  bz <= math.min(511, v + object.far);
                  bz++
                ) {
                  final sample = height(bx, bz);
                  anchor = minimum
                      ? math.min(anchor, sample)
                      : math.max(anchor, sample);
                }
              }
            }
            var offset = dy + object.centerY;
            if (cave) {
              final openings = gaps[(v >> 2) * 128 + (u >> 2)];
              if (openings == null) continue;
              final gap = openings
                  .where(
                    (g) =>
                        g.$3 == 0 &&
                        g.$2 < base &&
                        g.$2 - g.$1 > object.high - object.low,
                  )
                  .firstOrNull;
              if (gap == null) continue;
              anchor = hanging ? gap.$2 - 1 : gap.$1;
              offset = dy + (hanging ? object.low : -object.low);
            } else if (mode == 'FLOATING') {
              anchor = -worldFloor;
            } else if (under && anchor + offset + object.high >= wet) {
              continue;
            }
            if (separation > 0) anchors.add((u, v, separation));
            final stilt = mode.toString().endsWith('STILT');
            int visited = 0;
            for (final block in object.model.voxels) {
              if (++visited % 4096 == 0 && clock.elapsedMilliseconds >= 9) {
                await Future<void>.delayed(Duration.zero);
                if (!active()) {
                  throw const FormatException('Estimate cancelled');
                }
                clock.reset();
              }
              final bx = u + block.x, bz = v + block.z;
              if (bx < 0 ||
                  bx >= 512 ||
                  bz < 0 ||
                  bz >= 512 ||
                  isAir(block.block)) {
                continue;
              }
              final level =
                  (mode == 'PAINT' ? height(bx, bz) : anchor) +
                  offset +
                  (hanging ? -block.y : block.y);
              final floor = ground(bx, bz);
              if (level < 1 || level > top) continue;
              if (cave) {
                final local = gaps[(bz >> 2) * 128 + (bx >> 2)];
                if (local == null ||
                    !local.any(
                      (g) => g.$3 == 0 && level >= g.$1 && level < g.$2,
                    )) {
                  continue;
                }
              }
              final column = bz * 512 + bx;
              if (!cave &&
                  !under &&
                  !afloat &&
                  row['waterloggable'] != true &&
                  floor < water[column] &&
                  level <= water[column]) {
                continue;
              }
              final log = under || row['waterloggable'] == true;
              final material = memo.putIfAbsent((block.block, log), () {
                final resolved = resolveBlock(pack, block.block);
                final name = resolved.id.split(':').last;
                if ((log || resolved.states['waterlogged'] == 'true') &&
                    (resolved.states.containsKey('waterlogged') ||
                        const [
                          '_stairs',
                          '_slab',
                          '_fence',
                          '_wall',
                          '_leaves',
                          '_trapdoor',
                        ].any(name.endsWith))) {
                  final wet = register(
                    resolveBlock(pack, block.block, {
                      'waterlogged': 'true',
                    }).key,
                  );
                  dryMaterials[wet] = register(
                    resolveBlock(pack, block.block, {
                      'waterlogged': 'false',
                    }).key,
                  );
                  return wet;
                }
                return register(resolved.key);
              });
              final start = !cave && stilt && block.y == object.low
                  ? math.min(level, floor + 1)
                  : level;
              remaining -= level - start + 1;
              if (remaining < 0) {
                sampled();
                break;
              }
              final cells = columns[column] ??= [];
              for (var h = start; h <= level; h++) {
                cells.add(h << 16 | material);
              }
            }
          }
        }
      }
    }
  }
  for (final cells in columns.values) {
    cells.sort();
  }
  return columns;
}

/// Merge sorted single-block placements into the original material runs.
/// Generating the unmodified column first preserves its random draws, so
/// placing a tree cannot change every subsequent decorator in the region.
void _overlayObject(
  List<int> runs,
  List<int> cells,
  int top,
  void Function(int, int) emit,
  Set<int> water,
  Map<int, int> dryMaterials,
) {
  int i = 0, j = 0, base = 0, previous = -1, y = 0;
  while (y <= top) {
    while (i < runs.length && runs[i] >> 16 <= y) {
      base = runs[i++] & 65535;
    }
    int id = base;
    final occupied = j < cells.length && cells[j] >> 16 == y;
    if (occupied) {
      id = cells[j] & 65535;
      // Test the actual generated run, including per-channel fluid palettes.
      // Water level alone also includes lava, banks and solid river beds.
      if (!water.contains(base)) id = dryMaterials[id] ?? id;
      while (j < cells.length && cells[j] >> 16 == y) {
        j++;
      }
    }
    if (id != previous) {
      emit(y, id);
      previous = id;
    }
    if (occupied) {
      y++;
    } else {
      y = math.min(
        i < runs.length ? runs[i] >> 16 : top + 1,
        j < cells.length ? cells[j] >> 16 : top + 1,
      );
    }
  }
}
