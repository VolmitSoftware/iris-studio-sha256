import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'caves.dart';
import 'cave_water.dart';
import 'host.dart';
import 'iob.dart';
import 'materials.dart';
import 'noise.dart';
import 'pack.dart';
import 'preview.dart';
import 'preview_link.dart';
import 'recipes.dart';
import 'region.dart';
import 'terrain_grid.dart';
import 'water.dart';

export 'terrain_source.dart';

part 'object_sketch.dart';

/// A named class keeps saved view state compatible across hot reloads.
class SliceCamera {
  final double yaw, pitch;
  final SliceBox bounds, limits;
  final SliceBox? pivot;
  final OrbitAnchor? anchor;
  final String axis;
  final bool section;
  final int? level;
  final int x, z;
  const SliceCamera({
    required this.yaw,
    required this.pitch,
    required this.bounds,
    required this.limits,
    this.pivot,
    this.anchor,
    required this.axis,
    required this.section,
    this.level,
    required this.x,
    required this.z,
  });

  Map<String, Object?> toJson() => {
    'x': x,
    'z': z,
    'yaw': yaw,
    'pitch': pitch,
    'axis': axis,
    'section': section,
    'level': level,
    'bounds': bounds.coordinates,
    'limits': limits.coordinates,
    if (pivot != null) 'pivot': pivot!.coordinates,
    if (anchor case final a?) 'anchor': [a.x, a.y, a.z, a.u, a.v],
  };

  /// View state is optional. A corrupt preference must never block the draft.
  static SliceCamera? read(Object? value) {
    if (value
        case {
          'x': int x,
          'z': int z,
          'yaw': num yaw,
          'pitch': num pitch,
          'axis': String axis,
          'section': bool section,
          'level': int? level,
          'bounds': Map bounds,
          'limits': Map limits,
        }
        when const ['X', 'Y', 'Z'].contains(axis) &&
            yaw.isFinite &&
            pitch.isFinite &&
            pitch.abs() <= math.pi / 2 &&
            limits.length == 3 &&
            bounds.length == 3) {
      const span = (-30000000, 30000000);
      const world = (x: span, y: span, z: span);
      try {
        final box = world.parse(limits);
        final pivot = value['pivot'];
        final anchor = switch (value['anchor']) {
          [num a, num b, num c, num u, num v]
              when [
                a,
                b,
                c,
                u,
                v,
              ].every((n) => n.isFinite && n.abs() <= 30000000) =>
            (
              x: a.toDouble(),
              y: b.toDouble(),
              z: c.toDouble(),
              u: u.toDouble(),
              v: v.toDouble(),
            ),
          _ => null,
        };
        return SliceCamera(
          x: x,
          z: z,
          yaw: yaw.toDouble(),
          pitch: pitch.toDouble(),
          axis: axis,
          section: section,
          level: level,
          limits: box,
          bounds: box.parse(bounds),
          pivot: pivot == null ? null : box.parse(pivot),
          anchor: anchor,
        );
      } on FormatException {
        return null;
      }
    }
    return null;
  }
}

typedef RegionInput = ({Pack pack, int seed, int x, int z});

/// One pending edit and one visible frame. All callbacks are scoped to the
/// request that started them, including errors and late engine progress.
class LiveRegion {
  final RegionWorker host;
  final void Function() refresh;
  final NoiseAtlas? noise;
  LiveRegion(this.host, this.refresh, {this.noise});
  PreviewLink? _link;
  bool get _engine => host.hasEngine || _link != null;

  RegionInput? input;
  RegionVolume? _lastFrame;
  // Retain the previous frame across rapid edits and coordinate changes.
  // Only display it when it actually belongs to the requested region.
  RegionVolume? get area =>
      _lastFrame?.x == input?.x && _lastFrame?.z == input?.z
      ? _lastFrame
      : null;
  SliceCamera? terrainSlice, caveSlice, sideCamera;
  Timer? _timer;
  int _version = 0;
  bool _closed = false;
  String status = '';
  String? error;
  bool exact = false;
  bool ready = false;
  // Iris records cave pools while building the chunks. The completed
  // surface plan from before that build does not include those records.
  bool waterChanged = false;
  CaveWater? _pools;
  CaveWater? poolsFor(Pack pack, int seed) =>
      ready && !exact && input?.pack == pack && input?.seed == seed
      ? _pools
      : null;

  void follow(
    Pack pack,
    int seed,
    int cx,
    int cz, {
    bool force = false,
    PreviewLink? link,
  }) {
    if (link?.supportsRegions != true || host.hasEngine) link = null;
    final next = (pack: pack, seed: seed, x: cx - cx % 32, z: cz - cz % 32);
    if (_closed ||
        input == next && _link == link && !force && !(exact && area == null)) {
      return;
    }
    final first = input == null;
    final reuse =
        ready && _link == link && input?.pack == pack && input?.seed == seed;
    input = next;
    final id = ++_version;
    _timer?.cancel();
    // An idle Iris engine can continue the water plan in a neighboring MCA.
    if (!first && _engine && (!reuse || force)) host.cancelLiveRegion();
    _link = link;
    waterChanged = false;
    _pools = null;
    exact = ready = false;
    error = null;
    status = area == null ? 'Preparing terrain…' : 'Updating…';
    _timer = Timer(
      Duration(milliseconds: first || force ? 0 : 360),
      () => _render(next, id),
    );
  }

  Future<void> _render(RegionInput source, int id) async {
    bool current() => !_closed && id == _version;
    final watch = Stopwatch()..start();
    void report(String activity, [double? fraction]) {
      if (!current() || watch.elapsedMilliseconds < 200) return;
      watch.reset();
      status = activity;
      refresh();
    }

    if (!_engine) {
      try {
        var sampled = false;
        final estimate = await estimateRegion(
          source,
          current,
          noise: noise,
          onSampled: () => sampled = true,
          onPools: (pools) {
            if (current()) _pools = pools;
          },
        );
        if (!current()) return;
        _lastFrame = estimate;
        waterChanged = _pools != null;
        ready = true;
        exact = false;
        status = sampled
            ? 'Offline sketch · Approximate terrain · Sampled objects'
            : 'Offline sketch · Approximate terrain';
        refresh();
      } catch (e) {
        if (!current()) return;
        error = '$e';
        status = 'Estimate unavailable';
        refresh();
      }
      return;
    }
    if (!current()) return;
    try {
      if (_link case final remote?) {
        final raw = await remote.generateRegion(
          source.pack,
          source.seed,
          source.x,
          source.z,
          report,
        );
        if (!current()) return;
        final result = RegionVolume.read(raw);
        if (result.chunks != 32 ||
            result.x != source.x ||
            result.z != source.z) {
          throw const FormatException('Iris returned a different region');
        }
        _lastFrame = result;
      } else {
        final stream = RegionStream(source.x, source.z);
        // Start at the centre. Keep a single Iris engine open for all groups.
        const order = [5, 6, 10, 9, 8, 4, 0, 1, 2, 3, 7, 11, 15, 14, 13, 12];
        for (final (i, tile) in order.indexed) {
          final x = source.x + tile ~/ 4 * 8, z = source.z + tile % 4 * 8;
          final raw = await host.liveRegion(source.pack, source.seed, x, z, (
            text, [
            fraction,
          ]) {
            if (i == 0 && !text.startsWith('Generated ')) {
              report(text, fraction);
            }
          }, chunks: 8);
          if (!current()) return;
          final result = RegionVolume.read(raw);
          if (result.x != x || result.z != z) {
            throw const FormatException('Wrong Iris tile');
          }
          _lastFrame = stream.append(result);
          status = 'Iris · ${(i + 1) * 64} / 1,024 chunks';
          if (i < order.length - 1) refresh();
          if (!current()) return;
        }
      }
      exact = ready = true;
      waterChanged = _link == null;
      status = 'Generated by Iris';
    } catch (e) {
      if (!current()) return;
      error = '$e';
      status = area == null
          ? 'Generation failed'
          : 'Update failed · Incomplete region';
    }
    refresh();
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    if (_engine) host.cancelLiveRegion();
  }
}

/// Approximate the linked biome surfaces locally. Java is authoritative for
/// noise, cave carving, decoration, structure placement and final block states.
Future<RegionVolume> estimateRegion(
  RegionInput source,
  bool Function() active, {
  NoiseAtlas? noise,
  void Function()? onSampled,
  void Function(CaveWater)? onPools,
}) async {
  final pack = source.pack;
  final dimension = pack.read(pack.dimension);
  final bounds = WorldHeight.read(dimension, pack);
  if (bounds.boundsIssue case final issue?) throw FormatException(issue);
  const n = 128;
  final banks = <int, (Json, int)>{};
  final shores = <int, List>{};
  final grid = await sampleTerrainGrid(
    pack,
    source.seed,
    MapRequest(
      'HEIGHT',
      size: 512,
      scale: 1,
      x: source.x * 16 + 256,
      z: source.z * 16 + 256,
    ),
    bounds,
    dimension,
    active,
    noise: noise,
    includeMaterials: true,
    paintBank: (index, palette, depth) => banks[index] = (palette, depth),
    shorePlants: dimension['decorate'] == false
        ? null
        : (index, rows) => shores[index] = rows,
  );
  final surface = grid.surface, regions = grid.regions, docs = grid.docs;
  final water = grid.water, heights = grid.heights, courses = grid.courses;
  final top = bounds.span - 1;
  final names = <String, int>{'minecraft:air': 0};
  int register(String key) => names.putIfAbsent(key, () => names.length);
  final rng = math.Random(source.seed ^ source.x * 65537 ^ source.z);
  int Function() material(dynamic raw, String fallback) {
    final palette = resolveMaterial(pack, raw)?['palette'];
    final choices = <(int, int)>[];
    int total = 0;
    if (palette is List) {
      for (final item in palette) {
        final block = resolveMaterial(pack, item);
        if (block == null || block['block'] is! String) continue;
        total += weightOf(block);
        choices.add((
          total,
          register(resolveBlock(pack, blockWithState(block)).key),
        ));
      }
    }
    if (choices.length < 2) {
      final id = choices.isEmpty ? register(fallback) : choices.first.$2;
      return () => id;
    }
    return () {
      final roll = rng.nextInt(total);
      for (final pair in choices) {
        if (roll < pair.$1) return pair.$2;
      }
      return choices.last.$2;
    };
  }

  final rock = material(dimension['rockPalette'], 'minecraft:stone');
  final fluid = material(dimension['fluidPalette'], 'minecraft:water');
  final layers = <int, List<(int, int, int Function())>>{};
  final cover = <int, List<(num, int Function())>>{};
  final placements = <int, List<Json>>{};
  void collect(int id, Json doc) {
    final objects = placements[id] = [];
    if (dimension['decorate'] == false) return;
    for (final group in [
      resolveMaterial(pack, doc['proceduralObjects'])?['recipes'],
      doc['objects'],
    ]) {
      if (group is! List) continue;
      for (final item in group) {
        final row = resolveMaterial(pack, item);
        if (row != null && row['place'] is List && row['place'].isNotEmpty) {
          objects.add(row);
        }
      }
    }
  }

  for (final id in regions.toSet()) {
    final path = grid.subjects[id]!.path;
    if (pack.files.containsKey(path)) collect(id, pack.read(path));
  }
  for (final id in docs.keys) {
    final doc = docs[id]!;
    final raw = doc['layers'];
    final decorators = cover[id] = [];
    collect(id, doc);
    if (dimension['decorate'] != false) {
      for (final item in layersFor(doc, 'decorators')) {
        final row = resolveMaterial(pack, item);
        if (row == null || row['palette'] is! List) continue;
        decorators.add((
          numberOr(row['chance'], .1),
          material(row, 'minecraft:air'),
        ));
      }
    }
    final stack = layers[id] = [];
    if (raw is List) {
      for (final layer in raw.take(12)) {
        final row = resolveMaterial(pack, layer);
        final min = numberOr(row?['minHeight'], 1).round().clamp(1, top);
        final max = numberOr(row?['maxHeight'], min).round().clamp(min, top);
        stack.add((min, max, material(layer, 'minecraft:stone')));
      }
    }
  }
  // Register channel palettes before freezing the region palette.
  final beds = <Json, int Function()>{};
  final waterMaterials = grid.waterMaterials;
  final fluids = [
    0,
    for (final block in waterMaterials?.palette ?? const <String>[])
      register(block),
  ];
  final falling = [
    0,
    for (final block in waterMaterials?.palette ?? const <String>[])
      if (const {
        'water',
        'lava',
      }.contains(block.split('[').first.split(':').last))
        register('${block.split('[').first}[level=8]')
      else
        register(block),
  ];
  final vegetation = <List, WaterPlants<int>>{};
  for (final course in courses) {
    if (course == null) continue;
    if (course.bed case final palette?) {
      beds.putIfAbsent(palette, () => material(palette, 'minecraft:gravel'));
    }
    if (dimension['decorate'] != false && course.decorators != null) {
      final rows = course.decorators!;
      vegetation.putIfAbsent(
        rows,
        () => WaterPlants<int>(pack, rows, register),
      );
    }
  }
  final coatings = <Json, int Function()>{};
  for (final (palette, _) in banks.values) {
    coatings.putIfAbsent(palette, () => material(palette, 'minecraft:stone'));
  }
  int ground(int u, int v) => heights[v * 512 + u];

  String? caveBiome;
  final gaps = await _caveRuns(
    source,
    dimension,
    bounds,
    active,
    register,
    fluid(),
    (biome) => caveBiome = biome,
  );
  String? policy(Json doc) {
    final key = objectOrEmpty(doc['hydrologyPolicy'])['fluid'];
    return key is String && key.isNotEmpty ? key : null;
  }

  final caveFile = 'biomes/$caveBiome.json';
  final override = caveBiome != null && pack.files.containsKey(caveFile)
      ? policy(pack.read(caveFile))
      : null;
  final regionPolicy = <int, String?>{};
  final pools = fillCavePools(
    gaps,
    pack,
    dimension,
    bounds.floor,
    source.seed ^ source.x * 65537 ^ source.z,
    register,
    (i) {
      if (override != null) return override;
      final region = regions[(i ~/ n * 512 + i % n) * 4];
      return regionPolicy.putIfAbsent(region, () {
        final path = grid.subjects[region]?.path;
        final local = path != null && pack.files.containsKey(path)
            ? policy(pack.read(path))
            : null;
        return local ?? policy(dimension);
      });
    },
  );
  final dryMaterials = <int, int>{};
  final props = await _placeObjects(
    source,
    active,
    placements,
    surface,
    regions,
    water,
    ground,
    register,
    top,
    bounds.floor,
    gaps,
    dryMaterials,
    onSampled,
  );
  final starts = Int32List(12);
  final waterIds = <int>{
    for (final entry in names.entries)
      if (entry.key.split('[').first.split(':').last == 'water') entry.value,
  };
  final sources = <int>{
    for (final entry in names.entries)
      if (isWaterSource(entry.key)) entry.value,
  };
  bool still(int column, int level) {
    bool calm(int next) => water[next] == level || heights[next] >= water[next];
    return (column < 512 || calm(column - 512)) &&
        (column >= water.length - 512 || calm(column + 512)) &&
        (column % 512 == 0 || calm(column - 1)) &&
        (column % 512 == 511 || calm(column + 1));
  }

  final groundRuns = <int>[];
  void record(int y, int id) => groundRuns.add(y << 16 | id);
  final volume = await RegionVolume.estimate(
    source.x,
    source.z,
    bounds.floor,
    bounds.span,
    names.keys.toList(),
    (u, v, output) {
      final cells = props[v * 512 + u];
      final emit = cells == null ? output : record;
      final i = (v >> 2) * n + (u >> 2), h = ground(u, v);
      final stack = layers[surface[v * 512 + u]]!;
      final column = v * 512 + u;
      final course = courses[column];
      final bed = beds[course?.bed];
      final bank = banks[column];
      final coating = bed ?? coatings[bank?.$1];
      final thickness = bank?.$2 ?? 1;
      final base = coating == null ? h + 1 : math.max(0, h + 1 - thickness);
      int y = base, count = 0;
      while (count < stack.length && y > 0) {
        final layer = stack[count];
        final extra = layer.$2 - layer.$1;
        y = (y - layer.$1 - (extra > 0 ? rng.nextInt(extra + 1) : 0)).clamp(
          0,
          top,
        );
        starts[count++] = y;
      }
      if (y > 0) {
        final stone = rock();
        emit(0, stone);
        final cuts = gaps[i];
        if (cuts != null) {
          for (final (index, (base, end, id)) in cuts.indexed) {
            if (base >= y || base < 1) continue;
            emit(base, id);
            if (end < y &&
                (index + 1 == cuts.length || cuts[index + 1].$1 > end)) {
              emit(end, stone);
            }
          }
        }
      }
      while (count > 0) {
        count--;
        emit(starts[count], stack[count].$3());
      }
      if (coating != null) {
        for (int layer = base; layer <= h; layer++) {
          emit(layer, coating());
        }
      }
      final wet = water[column];
      var air = (wet > h ? wet : h) + 1;
      if (wet > h) {
        final id = waterMaterials?.indices.getUint16(column * 2) ?? 0;
        final fall = grid.falls[column];
        final liquid = id == 0 ? fluid() : fluids[fall?.base ?? id];
        final plants = course == null || !sources.contains(liquid)
            ? null
            : vegetation[course.decorators];
        final start =
            plants?.place('SEA_FLOOR', rng, h + 1, wet, emit) ?? h + 1;
        emit(start, liquid);
        if (fall != null) {
          emit(wet + 1, falling[id]);
          air = fall.top + 1;
        } else if (plants != null && still(column, wet)) {
          air = plants.place('SEA_SURFACE', rng, air, top + 1, emit);
        }
      }
      if (wet <= h && air <= top) {
        air =
            vegetation[shores[column]]?.place(
              'SHORE_LINE',
              rng,
              air,
              top + 1,
              emit,
            ) ??
            air;
        if (air == h + 1) {
          for (final (chance, pick) in cover[surface[column]]!) {
            if (rng.nextDouble() >= chance) continue;
            emit(air++, pick());
            break;
          }
        }
      }
      if (air <= top) emit(air, 0);
      if (cells != null) {
        _overlayObject(groundRuns, cells, top, output, waterIds, dryMaterials);
        groundRuns.clear();
      }
    },
    active,
  );
  if (pools.isNotEmpty && onPools != null) {
    final snapshot = CaveWater(volume.startX, volume.startZ);
    for (final entry in pools.entries) {
      final (base, end, id) = entry.value;
      final u = entry.key % n * 4, v = entry.key ~/ n * 4;
      final block = volume.palette[id];
      final fluidName = block.split(':').last;
      for (int z = v; z < v + 4; z++) {
        for (int x = u; x < u + 4; x++) {
          for (int y = end - 1; y >= base; y--) {
            if (volume.caveFluids.block(x, z, bounds.floor + y) == fluidName) {
              snapshot.columns[z * 512 + x] = block;
              break;
            }
          }
        }
      }
    }
    if (snapshot.columns.isNotEmpty) onPools(snapshot);
  }
  return volume;
}

/// A coarse horizontal sample of the same cave volume shown in the cave
/// editor. Store openings as runs so moving the slice needs no resampling.
Future<Map<int, List<(int, int, int)>>> _caveRuns(
  RegionInput source,
  Json dimension,
  WorldHeight bounds,
  bool Function() active,
  int Function(String) register,
  int fluid,
  void Function(String) onBiome,
) async {
  final runs = <int, List<(int, int, int)>>{};
  if (dimension['carvingEnabled'] == false || dimension['caves'] is! List) {
    return runs;
  }
  final pack = source.pack;
  final keys = (dimension['caves'] as List)
      .whereType<String>()
      .where((k) => pack.files.containsKey('caves/$k.json'))
      .toList();
  if (keys.isEmpty) return runs;
  final key = keys[math.Random(source.seed).nextInt(keys.length)];
  final path = 'caves/$key.json', doc = pack.read(path);
  if (doc['biome'] case final String biome) onBiome(biome);
  final range = objectOrEmpty(doc['depth']);
  final center =
      ((numberOr(range['min'], bounds.floor) +
                  numberOr(range['max'], bounds.sea)) /
              2)
          .round();
  final lava = register('minecraft:lava'), water = register('minecraft:water');
  for (int u = 0; u < 128; u += 64) {
    for (int v = 0; v < 128; v += 64) {
      await Future<void>.delayed(Duration.zero);
      if (!active()) throw const FormatException('Estimate cancelled');
      final volume = caveSketch(
        doc,
        dimension,
        CavePosition(
          path,
          x: source.x * 16 + 4 * u + 128,
          z: source.z * 16 + 4 * v + 128,
          y: center,
        ),
        source.seed,
        pack: pack,
        horizontalStep: 4,
      );
      for (int i = 0; i < 4096; i++) {
        final x = i % 64, z = i ~/ 64;
        final column = (v + z) * 128 + u + x;
        int start = 0, material = 0;
        for (int y = 0; y <= 64; y++) {
          final cell = y == 64 ? 0 : volume.cells[CaveVolume.index(x, y, z)];
          final next = switch (cell) {
            1 => 0,
            3 => water,
            4 => lava,
            5 => fluid,
            _ => -1,
          };
          if (start > 0 && next != material) {
            final end = volume.y + y - bounds.floor;
            if (end > start) (runs[column] ??= []).add((start, end, material));
            start = 0;
          }
          if (start == 0 && next >= 0) {
            start = math.max(1, volume.y + y - bounds.floor);
            material = next;
          }
        }
      }
    }
  }
  return runs;
}
