import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';

import '../app/test/water_fixture.dart' show mixedWaterPack, checkWaterPlants;
import 'lib/engine.dart';
import 'lib/river_jobs.dart';

Future<void> main(List<String> args) async {
  final cold = args.contains('--cold');
  final lavaChannels = args.contains('--lava-channels');
  final vegetation = args.contains('--vegetation');
  final policy = vegetation || args.contains('--biome-fluids');
  final mixed = lavaChannels || policy;
  args = args.where((value) => !value.startsWith('--')).toList();
  final fixture = args.isEmpty && policy;
  final bytes = fixture
      ? mixedWaterPack(vegetation: vegetation).zip()
      : File(args.first).readAsBytesSync();
  final pack = Pack.unzip(bytes);
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final terrain = Engine(engine.home, sharedInputs: engine.inputs);
  final atlas = await repositoryAtlas('..');
  const seed = 1337;
  final rx = args.length > 1
      ? int.parse(args[1])
      : fixture
      ? -1
      : 0;
  final rz = args.length > 2 ? int.parse(args[2]) : 0;
  final name = pack.key == 'rain-garden' ? 'water' : 'water-${pack.key}';
  final prefix = rx == 0 && rz == 0 ? name : '$name-r.$rx.$rz';
  final request = MapRequest(
    'RIVER',
    x: rx * 512 + 256,
    z: rz * 512 + 256,
    size: 512,
    scale: 1,
    shading: false,
    borders: false,
  );
  final watch = Stopwatch()..start();
  void log(String text, [double? fraction]) {
    if (fraction == null && !text.startsWith('Generated ')) {
      stdout.writeln('${watch.elapsed} $text');
    }
  }

  try {
    final jobs = RiverJobs(engine);
    int starts = 0;
    void track(String status, [double? fraction]) {
      if (status == 'Starting Iris') starts++;
    }

    Future<void> cancelled(Future<WorldMap> operation) async {
      try {
        await operation;
        throw StateError('Stale camera returned a frame');
      } on PreviewCancelled {
        return;
      }
    }

    final stale = cancelled(
      jobs.map(
        pack,
        seed,
        MapRequest(
          'RIVER',
          x: request.x + 8,
          z: request.z,
          size: 512,
          scale: 1,
        ),
        report: track,
      ),
    );
    jobs.cancelPreview();
    final superseded = cancelled(jobs.map(pack, seed, request, report: track));
    jobs.cancelPreview();
    final move = jobs.transferTo(terrain, pack, seed, () => true);
    await Future.wait([stale, superseded]);
    if (!await move || !engine.reuseIdleFrom(terrain, pack, seed)) {
      throw StateError(
        'Failed to transfer a running plan at the frame boundary',
      );
    }
    log('Discarded two stale cameras and transferred the running plan.');
    int frames = 0;
    final map = await followWater(
      sample: () => jobs.map(pack, seed, request, report: track),
      active: () => true,
      partial: (frame) => log(
        'Partial frame ${++frames} with ${frame.shares.length} water features',
      ),
      progressive: true,
    );
    if (starts != 1) throw StateError('Expected one planner, started $starts');
    if (!map.complete) throw StateError('Incomplete river plan');
    File('../build/$prefix-plan.png').writeAsBytesSync(map.image);
    bool same(List<int> a, List<int> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    for (final feature in map.shares.take(2)) {
      final filtered = await engine.map(
        pack,
        seed,
        MapRequest(
          'RIVER',
          x: request.x,
          z: request.z,
          size: 512,
          scale: 1,
          shading: false,
          borders: false,
          highlight: feature.subject.path,
        ),
      );
      if (same(filtered.image, map.image)) {
        throw StateError('Missing highlight');
      }
      if (!same(
        filtered.labels.buffer.asUint8List(),
        map.labels.buffer.asUint8List(),
      )) {
        throw StateError('Highlight changed coverage');
      }
    }
    final reset = await engine.map(pack, seed, request);
    if (!same(reset.image, map.image)) {
      throw StateError('Highlight changed cached water pixels');
    }
    log('Restored original pixels and labels after highlighting.');
    log(
      'Rivers: ${map.shares.map((s) => "${s.subject.name} ${s.fraction}").join(", ")}',
    );
    if (terrain.reuseIdleFrom(engine, pack, seed + 1) ||
        terrain.reuseIdleFrom(engine, Pack.unzip(bytes), seed)) {
      throw StateError('Reused a plan across seeds or revisions');
    }
    if (!cold && !terrain.reuseIdleFrom(engine, pack, seed)) {
      throw StateError('Failed to reuse the water plan');
    }
    final stream = RegionStream(rx * 32, rz * 32);
    late RegionVolume region;
    for (final tile in [5, 6, 10, 9, 8, 4, 0, 1, 2, 3, 7, 11, 15, 14, 13, 12]) {
      final data = await terrain.generateRegion(
        pack,
        seed,
        rx * 32 + tile ~/ 4 * 8,
        rz * 32 + tile % 4 * 8,
        chunks: 8,
      );
      region = stream.append(RegionVolume.read(data));
    }
    log('Generated r.$rx.$rz');
    if (vegetation) {
      final plants = checkWaterPlants(region, map);
      log(
        'Verified ${plants.lilies} floating lilies and ${plants.kelp} submerged kelp columns.',
      );
    }
    var reference = map;
    if (!cold) {
      if (!engine.reuseIdleFrom(terrain, pack, seed)) {
        throw StateError('Failed to return the completed region to Rivers');
      }
      final returned = await engine.map(pack, seed, request);
      if (!returned.complete) throw StateError('Incomplete return map');
      reference = returned;
      var pools = 0;
      for (int i = 0; i < request.size * request.size; i++) {
        final before = map.labels.getInt16(i * 2);
        final after = returned.labels.getInt16(i * 2);
        if (before < 0 && returned.subjects[after]?.path == 'water/cave_pool') {
          if (!const {
            'minecraft:water',
            'minecraft:lava',
          }.contains(returned.waterMaterials?[i])) {
            throw StateError('Missing cave fluid at pixel $i');
          }
          pools++;
        } else if (map.waterMaterials?[i] != returned.waterMaterials?[i]) {
          throw StateError('Surface material changed at pixel $i after 3D');
        } else if (before != after) {
          throw StateError(
            'Water type changed at ${i % request.size}, ${i ~/ request.size}',
          );
        }
      }
      log(
        'Returning to Rivers retained the plan and added $pools cave pool samples.',
      );
    }
    final counts = <String, int>{},
        wet = <String, int>{},
        surfaces = <String, int>{};
    final seams = <(int, int)>[];
    final covered = <(int, int)>[];
    final underCrust = <(int, int)>{};
    bool basin(String? label) => label == 'water/pond' || label == 'water/lake';
    if (mixed) {
      final hydro = pack.read(pack.dimension)['hydrology'];
      final profiles = {for (final p in hydro['fluids']) p['name']: p};
      final seam = profiles['lava']['seam'];
      if (profiles[seam]?['palette']['palette'].single['block'] !=
          'minecraft:obsidian') {
        throw StateError('Expected a configured obsidian seam for lava');
      }
    }
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        final label = map.at(x, z)?.path;
        if (label == null ||
            !const {
              'water/stream',
              'water/pond',
              'water/river',
              'water/major_river',
              'water/lake',
              'water/cascade',
              'water/waterfall',
            }.contains(label)) {
          continue;
        }
        counts[label] = (counts[label] ?? 0) + 1;
        for (int y = region.floor + region.height - 1; y >= region.floor; y--) {
          final value = region.block(x, z, y);
          final block = value.split('[').first.split(':').last;
          if (const {
                'water',
                'lava',
                'kelp',
                'kelp_plant',
                'seagrass',
                'tall_seagrass',
                'bubble_column',
              }.contains(block) ||
              value.contains('waterlogged=true')) {
            surfaces.update('$label/$block', (n) => n + 1, ifAbsent: () => 1);
            if (mixed &&
                map.waterMaterials?[z * 512 + x]?.split('[').first !=
                    'minecraft:$block') {
              throw StateError(
                'Rivers material disagrees at $x $z ($label, $block, ${map.describe(x, z)})',
              );
            }
            if (lavaChannels &&
                (basin(label) ? block == 'lava' : block != 'lava')) {
              // A higher lake can spill into a sealed channel. Check both
              // the falling surface and the actual seam below the water.
              int base = y;
              while (base >= region.floor &&
                  region.block(x, z, base) == 'minecraft:water[level=8]') {
                base--;
              }
              if (basin(label) ||
                  base == y ||
                  base < region.floor ||
                  region.block(x, z, base) != 'minecraft:obsidian') {
                throw StateError('Unexpected $value over $label at $x $z Y $y');
              }
              covered.add((x, z));
            }
            wet[label] = (wet[label] ?? 0) + 1;
            break;
          }
          if (!block.endsWith('air') &&
              !block.endsWith('leaves') &&
              !block.endsWith('log') &&
              !block.endsWith('grass') &&
              block != 'lily_pad') {
            surfaces.update('$label/$block', (n) => n + 1, ifAbsent: () => 1);
            if (mixed && (policy || !basin(label)) && block == 'obsidian') {
              if (map.waterMaterials?[z * 512 + x] != 'minecraft:obsidian') {
                throw StateError(
                  'Missing seam on Rivers at $x $z (${map.describe(x, z)})',
                );
              }
              // A fall from a lava reach can seal the top of a water
              // column. Inspect the landing before looking for contacts.
              var landing = y;
              while (landing > region.floor &&
                  region.block(x, z, landing) == 'minecraft:obsidian') {
                landing--;
              }
              if (region.block(x, z, landing).split('[').first ==
                  'minecraft:water') {
                underCrust.add((x, z));
              }
              seams.add((x, z));
            } else {
              throw StateError('Unexpected $block over $label at $x $z Y $y');
            }
            break;
          }
        }
      }
    }
    if (mixed) {
      if (seams.isEmpty) throw StateError('Expected mixed-fluid seams');
      if (policy) {
        for (final fluid in ['water', 'lava']) {
          if (!surfaces.keys.any((key) => key.endsWith('/$fluid'))) {
            throw StateError('No $fluid surface to compare in this region');
          }
        }
      }
      final zoomed = await engine.map(
        pack,
        seed,
        MapRequest('RIVER', x: request.x, z: request.z, size: 512, scale: .5),
      );
      if (!zoomed.complete || zoomed.waterMaterials == null) {
        throw StateError('No materials at half-block zoom');
      }
      for (int z = 0; z < 512; z++) {
        for (int x = 0; x < 512; x++) {
          final index = (z ~/ 2 + 128) * 512 + x ~/ 2 + 128;
          if (zoomed.waterMaterials![z * 512 + x] !=
              reference.waterMaterials![index]) {
            throw StateError('Zoom changed water material at $x $z');
          }
        }
      }
      log('Verified material samples after zooming to half a block per pixel.');
      for (final scale in [.75, 1.6, 2.0]) {
        const size = 256;
        final sample = await engine.map(
          pack,
          seed,
          MapRequest(
            'RIVER',
            x: request.x,
            z: request.z,
            size: size,
            scale: scale,
          ),
        );
        if (!sample.complete || sample.waterMaterials == null) {
          throw StateError('No materials at $scale blocks per pixel');
        }
        int matches = 0;
        final left = request.x - size * scale / 2;
        final top = request.z - size * scale / 2;
        for (int j = 0; j < size; j++) {
          for (int i = 0; i < size; i++) {
            final label = sample.at(i, j)?.path;
            final key = sample.waterMaterials![j * size + i];
            if (label == null) {
              if (key != null) throw StateError('False surface at $i $j');
              continue;
            }
            final source = <String>{};
            for (
              int z = (top + j * scale).floor();
              z < (top + (j + 1) * scale).ceil();
              z++
            ) {
              for (
                int x = (left + i * scale).floor();
                x < (left + (i + 1) * scale).ceil();
                x++
              ) {
                final a = x - rx * 512, b = z - rz * 512;
                if (reference.at(a, b)?.path != label) continue;
                final value = reference.waterMaterials![b * 512 + a];
                if (value != null) source.add(value);
              }
            }
            if (source.isEmpty && key == null) continue;
            if (!source.contains(key)) {
              throw StateError(
                'Wrong material at $i $j scale $scale for $label. Got $key from $source',
              );
            }
            matches++;
          }
        }
        if (matches == 0) {
          throw StateError('No water at $scale blocks per pixel');
        }
        log('Matched $matches surface materials at $scale blocks per pixel.');
      }
      // Include the two-block halo Iris reads across MCA boundaries.
      final edges = await followWater(
        sample: () => engine.map(
          pack,
          seed,
          MapRequest(
            'RIVER',
            x: request.x,
            z: request.z,
            size: 516,
            scale: 1,
            shading: false,
            borders: false,
          ),
        ),
        active: () => true,
        partial: (_) {},
        progressive: true,
      );
      if (!edges.complete) throw StateError('Incomplete seam halo');
      if (lavaChannels) {
        log('Found ${covered.length} seams covered by falling lake water.');
      }
      if (policy) {
        log('Found ${underCrust.length} water columns below falling crust.');
      }
      for (final (x, z) in [...seams, ...covered]) {
        var contact = false;
        for (var dz = -2; dz <= 2; dz++) {
          for (var dx = -2; dx <= 2; dx++) {
            final u = x + dx + 2, v = z + dz + 2;
            final material = edges.waterMaterials?[v * 516 + u];
            contact |= policy
                ? material?.split('[').first == 'minecraft:water' ||
                      underCrust.contains((x + dx, z + dz))
                : basin(edges.at(u, v)?.path);
          }
        }
        if (!contact) {
          throw StateError('Isolated obsidian over channel at $x $z');
        }
      }
    }
    log('Planned $counts, wet $wet, exposed $surfaces');
    final dry = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'hydrology': {'enabled': false},
    });
    final dryMap = await engine.map(dry, seed, request);
    if (!dryMap.complete || dryMap.shares.isNotEmpty) {
      throw StateError('Disabling hydrology left water features on the map');
    }
    if (!terrain.reuseIdleFrom(engine, dry, seed)) {
      throw StateError('Failed to load the dry revision');
    }
    final dryStream = RegionStream(rx * 32, rz * 32);
    late RegionVolume dryRegion;
    for (var tile = 0; tile < 16; tile++) {
      dryRegion = dryStream.append(
        RegionVolume.read(
          await terrain.generateRegion(
            dry,
            seed,
            rx * 32 + tile ~/ 4 * 8,
            rz * 32 + tile % 4 * 8,
            chunks: 8,
          ),
        ),
      );
    }
    // An inlet may pass through ocean fluid already present without
    // hydrology. Grotto labels describe a swept footprint below a roof.
    // Compare the entire column against the disabled revision in both cases.
    final coastal = <String, int>{},
        liquid = <String, int>{},
        changed = <String, int>{};
    final fluids = <String, String>{
      for (final entry in region.palette)
        if (entry.split('[').first.split(':').last case final name)
          if (name == 'lava' ||
              Atlas.containsWater(
                name,
                entry.contains('waterlogged=true')
                    ? 'true'
                    : entry.contains('waterlogged=false')
                    ? 'false'
                    : null,
              ))
            entry: name == 'lava' ? 'lava' : 'water',
    };
    int removed = 0;
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        final path = map.at(x, z)?.path;
        if (path == null) continue;
        if (const {
          'water/grotto',
          'water/sea_inlet',
          'water/cave_pool',
          'water/mouth',
        }.contains(path)) {
          coastal[path] = (coastal[path] ?? 0) + 1;
          final kinds = <String>{};
          bool differs = false;
          for (
            int y = region.floor + region.height - 1;
            y >= region.floor;
            y--
          ) {
            final block = region.block(x, z, y);
            if (fluids[block] case final kind?) kinds.add(kind);
            differs |= dryRegion.block(x, z, y) != block;
          }
          if (differs) changed[path] = (changed[path] ?? 0) + 1;
          for (final kind in kinds) {
            final key = '$path/$kind';
            liquid[key] = (liquid[key] ?? 0) + 1;
          }
          continue;
        }
        if (!counts.containsKey(path)) continue;
        for (int y = region.floor + region.height - 1; y >= region.floor; y--) {
          final block = region.block(x, z, y);
          if (!fluids.containsKey(block)) continue;
          if (dryRegion.block(x, z, y) != block) removed++;
          break;
        }
      }
    }
    if (coastal.isNotEmpty) {
      log(
        'Coastal and cave footprints $coastal, liquid $liquid, changed $changed',
      );
    }
    if (counts.isNotEmpty) {
      log('Disabling hydrology changed $removed formerly wet surface columns');
    }
    final scene = RegionOrbit(region.renderer(atlas));
    File('../build/$prefix-3d.png').writeAsBytesSync(scene.render().png());
    scene.pitch = 1.565;
    scene.yaw = 0;
    File('../build/$prefix-top.png').writeAsBytesSync(scene.render().png());
    if (counts.isEmpty && coastal.isEmpty) {
      throw StateError('No fluid features to compare');
    }
    if (counts.isNotEmpty && removed == 0) {
      throw StateError('Surface fluids unchanged');
    }
    for (final key in coastal.keys) {
      if (changed[key] == null ||
          liquid['$key/lava'] == null && liquid['$key/water'] == null) {
        throw StateError('No terrain response or fluid for $key');
      }
    }
    final total = wet.values.fold<int>(0, (a, b) => a + b);
    if (counts.values.fold<int>(0, (a, b) => a + b) != total + seams.length) {
      throw StateError('Missing planned surface water');
    }
    log(
      'Verified $total liquid columns, ${seams.length} seams, ${coastal.values.fold<int>(0, (a, b) => a + b)} coastal or cave samples and an empty disabled plan.',
    );
  } finally {
    await terrain.close();
    await engine.close();
  }
}
