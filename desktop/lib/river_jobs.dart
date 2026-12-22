import 'dart:async';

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
  }) async {
    final revision = ++_revision;
    final batch = _batch;
    if (batch != null) {
      if (batch.pack != pack || batch.seed != seed) engine.cancel();
      await batch.ready;
    }
    if (revision != _revision) throw const PreviewCancelled();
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
