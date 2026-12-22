import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

class _Worker implements NoiseWorker {
  final requests = <Completer<Float32List>>[];
  int cancelled = 0;
  @override
  void cancel() => cancelled++;
  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
    requests.add(Completer<Float32List>());
    return requests.last.future;
  }
}

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'sample'
            ..name = 'Sample')
          .build();
  const path = 'generators/terrain.json';
  const a = NoiseRequest(path, size: 2);
  const b = NoiseRequest(path, x: 17, size: 2);
  Future<void> tick() => Future<void>.delayed(Duration.zero);

  test(
    'coalesces edits, discards stale results and reuses the settled field',
    () async {
      final worker = _Worker();
      var updates = 0;
      final live = LiveNoise(worker, () => updates++, delay: Duration.zero);
      live.follow(pack, 8, a);
      live.follow(pack, 9, a);
      await tick();
      expect(worker.requests, hasLength(1));
      live.follow(pack, 9, b);
      expect(worker.cancelled, 1);
      await tick();
      worker.requests.last.complete(Float32List.fromList([1, 2, 3, 4]));
      await tick();
      worker.requests.first.completeError(const FormatException('old result'));
      await tick();
      expect(live.grid!.stats.mean, 2.5);
      expect(live.error, isNull);
      expect(live.pending, isFalse);
      live.follow(pack, 9, const NoiseRequest(path, x: 17, size: 2));
      await tick();
      expect(worker.requests, hasLength(2));
      expect(updates, 1);
      live.follow(pack.write(path, {'seed': 1}), 9, b);
      await tick();
      expect(worker.requests, hasLength(3));
      live.dispose();
      worker.requests.last.complete(Float32List(4));
      await tick();
      expect(updates, 1);
    },
  );

  test(
    'one window can close while another detects invalid data and recovers',
    () async {
      final worker = _Worker(), other = _Worker();
      final live = LiveNoise(worker, () {}, delay: Duration.zero);
      final window = LiveNoise(
        other,
        () => fail('closed'),
        delay: Duration.zero,
      );
      live.follow(pack, 1, a);
      window.follow(pack, 2, b);
      window.dispose();
      await tick();
      expect(other.requests, isEmpty);
      expect(worker.cancelled, 0);
      worker.requests.single.complete(Float32List(3));
      await tick();
      expect(live.error, contains('Incomplete'));
      expect(live.pending, isFalse);
      live.follow(pack, 1, b);
      await tick();
      worker.requests.last.complete(Float32List(4));
      await tick();
      expect(live.error, isNull);
      expect(live.grid!.max, 0);
      live.dispose();
    },
  );
}
