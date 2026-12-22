import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';

import 'engine.dart';

/// Coalesce pointer movement while one short water batch finishes. Only the
/// latest camera can request the next frame. A move into 3D can take the
/// planner after the same boundary without interrupting an active command.
class RiverJobs {
  final Engine engine;
  RiverJobs(this.engine);

  int _revision = 0;
  ({Pack pack, int seed, Future<void> ready})? _batch;

  void cancelPreview() {
    _revision++;
    if (_batch == null) engine.cancel();
  }

  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
    Engine? terrain,
  }) async {
    final revision = ++_revision;
    final batch = _batch;
    if (batch != null) {
      if (batch.pack != pack || batch.seed != seed) engine.cancel();
      await batch.ready;
    }
    if (revision != _revision) throw const PreviewCancelled();
    // If a new region finished during the previous map batch, its engine
    // owns the generated pools even when the surface planner has the same seed.
    if (terrain != null) {
      engine.reuseIdleFrom(terrain, pack, seed, preferSource: true);
    }
    final done = Completer<void>();
    _batch = (pack: pack, seed: seed, ready: done.future);
    try {
      final frame = await engine.map(
        pack,
        seed,
        request,
        report: report,
        progressive: true,
      );
      if (revision != _revision) throw const PreviewCancelled();
      return frame;
    } finally {
      _batch = null;
      done.complete();
    }
  }

  // Finish an in-flight batch before switching commands on the same JVM.
  // A new map or a closed window supersedes the waiting request.
  Future<void> finishBatch(Pack pack, int seed) async {
    final revision = ++_revision;
    final batch = _batch;
    if (batch == null) return;
    if (batch.pack != pack || batch.seed != seed) engine.cancel();
    await batch.ready;
    if (revision != _revision) throw const PreviewCancelled();
  }

  Future<bool> transferTo(
    Engine terrain,
    Pack pack,
    int seed,
    bool Function() active,
  ) async {
    final revision = _revision;
    final batch = _batch;
    if (batch != null && batch.pack == pack && batch.seed == seed) {
      await batch.ready;
    }
    if (!active()) throw const PreviewCancelled();
    return revision == _revision && terrain.reuseIdleFrom(engine, pack, seed);
  }
}

/// A resource window owns both its map and its streamed terrain.
class GeographyWorker implements RegionWorker, MapWorker {
  final Engine engine;
  final Engine parent;
  int _generation = 0;
  late final jobs = RiverJobs(engine);
  GeographyWorker(this.parent)
    : engine = Engine(parent.home, sharedInputs: parent.inputs);
  @override
  bool get hasEngine => engine.installed;
  @override
  void cancelLiveRegion() => cancel();
  @override
  void cancel() {
    _generation++;
    jobs.cancelPreview();
    engine.cancel();
  }

  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    _generation++;
    if (request.layer == 'RIVER') {
      return jobs.map(pack, seed, request, report: report);
    }
    return engine.map(pack, seed, request, report: report);
  }

  @override
  Future<Uint8List> liveRegion(
    Pack pack,
    int seed,
    int x,
    int z,
    Report report, {
    int chunks = 32,
  }) async {
    final current = ++_generation;
    await jobs.finishBatch(pack, seed);
    if (current != _generation) throw const PreviewCancelled();
    engine.reuseIdleFrom(parent, pack, seed);
    return engine.generateRegion(
      pack,
      seed,
      x,
      z,
      report: report,
      chunks: chunks,
    );
  }
}
