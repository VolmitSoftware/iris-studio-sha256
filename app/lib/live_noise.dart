import 'dart:async';

import 'host.dart';
import 'noise.dart';
import 'pack.dart';

/// One visible field owns one sampler. Changes to palette, layout or selection
/// never invalidate the underlying samples or start another engine.
class LiveNoise {
  final NoiseWorker worker;
  final void Function() changed;
  final Duration delay;
  LiveNoise(
    this.worker,
    this.changed, {
    this.delay = const Duration(milliseconds: 260),
  });

  Timer? _timer;
  int _revision = 0;
  bool _running = false;
  Object? _key;
  NoiseGrid? grid;
  String? error;
  bool get pending => _running || _timer?.isActive == true;

  void follow(Pack pack, int seed, NoiseRequest request) {
    final key = (
      pack,
      seed,
      request.path,
      request.x,
      request.z,
      request.span,
      request.size,
    );
    if (_key == key) return;
    _key = key;
    final revision = ++_revision;
    _timer?.cancel();
    if (_running) worker.cancel();
    _running = false;
    grid = null;
    error = null;
    _timer = Timer(delay, () async {
      _running = true;
      try {
        final data = await worker.noise(pack, seed, request);
        if (revision != _revision) return;
        if (data.length != request.size * request.size) {
          throw const FormatException('Incomplete noise samples.');
        }
        grid = NoiseGrid(data, request.size);
      } catch (e) {
        if (revision != _revision) return;
        error = e is FormatException ? e.message : e.toString();
      }
      _running = false;
      changed();
    });
  }

  void dispose() {
    _revision++;
    _timer?.cancel();
    _running = false;
    worker.cancel();
  }
}
