import 'dart:async';
import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_geography.dart';
import 'package:iris_studio/pack.dart';

import 'lib/engine.dart';
import 'lib/river_jobs.dart';

Future<void> settled(LiveGeography preview) async {
  final done = Completer<void>();
  void check() {
    if (!preview.pending && !done.isCompleted) done.complete();
  }

  preview.listeners.add(check);
  try {
    check();
    await done.future.timeout(const Duration(minutes: 6));
    if (preview.error != null) throw StateError(preview.error!);
  } finally {
    preview.listeners.remove(check);
  }
}

// Use the water authoring fixture so every planned river reaches open air.
Future<void> main(List<String> args) async {
  final input = Pack.unzip(await File(args.first).readAsBytes());
  final focused = args.length > 1 ? args[1] : null;
  const other = 'dimensions/other.json';
  const region = 'regions/check/isolated.json';
  const biome = 'biomes/check/isolated.json';
  final pack = input
      .write(other, input.read(input.dimension))
      .write(biome, {...input.read('biomes/starter.json'), 'name': 'Isolated'})
      .write(region, {
        ...input.read('regions/starter.json'),
        for (final pool in ['landBiomes', 'seaBiomes', 'shoreBiomes'])
          pool: ['check/isolated'],
      });
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final a = LiveGeography(GeographyWorker(engine), region, -1, 0);
  final b = LiveGeography(GeographyWorker(engine), focused ?? other, -1, 0);
  try {
    a.follow(pack, 1337);
    b.follow(pack, 1337);
    b.select(GeographyLayer.rivers);
    await settled(a);
    final map = a.frame!;
    if (!map.exact || map.shares.single.subject.path != biome) {
      throw StateError(
        'Unexpected region assignments: ${map.shares.map((s) => s.subject.path)}',
      );
    }
    stdout.writeln('Iris sampled the isolated biome in an unassigned region.');
    await settled(b);
    final water = b.frame!;
    if (!water.exact || !water.complete || water.shares.isEmpty) {
      throw StateError('No water');
    }
    b.select(
      GeographyLayer.terrain,
      selection: const MapBounds(122, 121, 258, 256),
    );
    await settled(b);
    final area = b.terrain.area!;
    if (!b.terrain.exact || area.x != -32 || area.z != 0 || area.width != 512) {
      throw StateError('Wrong region');
    }
    final liquid = {
      for (final entry in area.palette)
        if (Atlas.containsWater(
          entry.split('[').first.split(':').last,
          entry.contains('waterlogged=true')
              ? 'true'
              : entry.contains('waterlogged=false')
              ? 'false'
              : null,
        ))
          entry,
    };
    final wet = <(int, int, int)>[];
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        final feature = water.at(x, z);
        if (feature == null) continue;
        int? top;
        for (int y = area.floor + area.height - 1; y >= area.floor; y--) {
          final block = area.block(x, z, y);
          if (liquid.contains(block)) {
            top = y;
            break;
          }
        }
        if (top == null) {
          throw StateError('Missing ${feature.name} at ${x - 512}, $z');
        }
        wet.add((x, z, top));
      }
    }
    stdout.writeln(
      'Matched ${wet.length} planned water columns in ${focused ?? other} r.-1.0.',
    );
    b.select(GeographyLayer.rivers);
    await settled(b);
    if (!b.frame!.request.matches(water.request) || b.frame!.shares.isEmpty) {
      throw StateError('Lost water after 3D');
    }
    b.follow(
      pack.write(focused == null ? other : pack.dimension, {
        ...pack.read(focused == null ? other : pack.dimension),
        'hydrology': {'enabled': false},
      }),
      1337,
    );
    await settled(b);
    if (!b.frame!.complete ||
        b.frame!.shares.isNotEmpty ||
        !identical(a.frame, map)) {
      throw StateError('Stale or shared water frame');
    }
    b.select(GeographyLayer.terrain);
    await settled(b);
    if (!b.terrain.exact || identical(b.terrain.area, area)) {
      throw StateError('Stale terrain');
    }
    final dry = b.terrain.area!;
    final changed = wet.where((point) {
      final (x, z, y) = point;
      return !liquid.contains(dry.block(x, z, y));
    }).length;
    if (changed == 0) throw StateError('All water remained in the dry region');
    stdout.writeln(
      'Disabling hydrology cleared $changed wet locations. Independent region retained its frame.',
    );
  } finally {
    a.dispose();
    b.dispose();
    await engine.close();
  }
}
