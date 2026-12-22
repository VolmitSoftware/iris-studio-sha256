import 'host.dart';

/// Interactive desktop requests advance a retained Iris tile in short batches.
/// A preview link uses the longer single-shot request and can retry once.
Future<WorldMap> followWater({
  required Future<WorldMap> Function() sample,
  required bool Function() active,
  required void Function(WorldMap) partial,
  required bool progressive,
}) async {
  final elapsed = Stopwatch()..start();
  var attempts = 0;
  WorldMap? previous;
  while (true) {
    final map = await sample();
    if (!active()) throw const PreviewCancelled();
    attempts++;
    if (map.complete ||
        map.request.layer != 'RIVER' ||
        !progressive && attempts >= 2 ||
        elapsed.elapsed >= const Duration(minutes: 5)) {
      return map;
    }
    // A pending catchment can be completely empty. Keep the loader or
    // previous visible frame instead of reporting a dry landscape.
    // The bundled engine reuses a frame while its catchment is unchanged.
    // Leave selection, hover and the displayed image alone during that wait.
    if (!identical(previous, map) && map.shares.isNotEmpty) partial(map);
    previous = map;
  }
}
