import 'dart:async';
import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/object_placement.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/region.dart';

import 'lib/engine.dart';
import 'lib/river_jobs.dart';

Future<RegionVolume> sample(Engine parent, Pack pack) async {
  final done = Completer<RegionVolume>();
  late final LiveRegion live;
  live = LiveRegion(GeographyWorker(parent), () {
    if (done.isCompleted) return;
    if (live.error != null) {
      done.completeError(StateError(live.error!));
    } else if (live.ready && live.exact) {
      done.complete(live.area!);
    }
  });
  try {
    live.follow(pack, 1337, -1, 0);
    return await done.future.timeout(const Duration(minutes: 4));
  } finally {
    live.dispose();
  }
}

Future<void> main(List<String> args) async {
  final parent = Engine(File('../build/engine-path').readAsStringSync().trim());
  final source =
      (Creation(Foundation.blank)
            ..name = 'Trial'
            ..key = 'trial')
          .build()
          .write(
            'objects/test.iob',
            encodeFixedObject(1, 1, 1, [
              (x: 0, y: 0, z: 0, block: 'minecraft:gold_block'),
            ]),
          )
          .write(
            'procedural/trees/crown.json',
            recipeTemplate('Branching oak'),
          );
  try {
    for (final (owner, key) in [
      ('regions/starter.json', 'test'),
      ('biomes/starter.json', 'procedural/trees/crown#2'),
    ]) {
      final fixed = key == 'test';
      final rule = ObjectPlacement(
        source,
        owner,
        key,
        chance: 1,
        density: 1,
        mode: 'CENTER_HEIGHT',
        shift: fixed ? 2 : 0,
        separation: fixed ? 0 : 32,
      );
      final frames = await Future.wait([
        sample(parent, terrainSource(source, owner)),
        sample(parent, rule.preview),
      ]);
      final comparison = (await RegionDifference.compare(
        frames.first,
        frames.last,
        () => true,
      ))!;
      final p = comparison.nearest;
      if (p == null || comparison.blocks == 0) {
        throw StateError('No placement for $key');
      }
      final state = frames.last.block(p.x + 512, p.z, p.y);
      if (fixed && (!state.contains('gold_block') || p.y != 161)) {
        throw StateError('Unexpected placement $p $state');
      }
      if (source.read(owner).containsKey('objects')) {
        throw StateError('Trial leaked');
      }
      stdout.writeln(
        '$owner $key changed ${comparison.blocks} blocks in ${comparison.columns} columns. Nearest $p $state',
      );
    }
    if (args.isNotEmpty) {
      final actual = Pack.unzip(File(args.first).readAsBytesSync());
      final placements = actual.read('regions/starter.json')['objects'] as List;
      final biome = actual.read('biomes/starter.json')['objects'] as List;
      if (placements.single['place'].single != 'ridge' ||
          placements.single['translate']['y'] != 3 ||
          placements.single['separation'] != 24 ||
          placements.single['mode'] != 'STILT' ||
          biome.single['place'].single != 'procedural/trees/crown#2') {
        throw StateError('Incorrect saved placement');
      }
      final region = await sample(parent, actual);
      if (!region.palette.any((b) => b.contains('amethyst')) ||
          !region.palette.any((b) => b.contains('oak_log'))) {
        throw StateError(
          'Missing landmark or oak in exported pack. ${region.palette.take(20)}',
        );
      }
      stdout.writeln(
        'Verified placement export, including original region and biome assignments.',
      );
    }
  } finally {
    await parent.close();
  }
}
