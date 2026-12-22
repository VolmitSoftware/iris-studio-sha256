import 'pack.dart';
import 'resources.dart';

/// A ceiling can hide the entire water surface of a stacked dimension.
/// Open the first terrain view below it, leaving the full Y ruler available.
int? terrainRoofCut(Pack source) {
  final dimension = source.read(source.dimension);
  final upper = dimension['upperDimension'];
  if (upper is! String || upper.isEmpty) return null;
  final bounds = WorldHeight.read(dimension, source);
  return bounds.boundsIssue == null
      ? (bounds.sea + 49).clamp(bounds.floor, bounds.ceiling - 1)
      : null;
}

/// Resolve the dimension used to preview a resource. The chosen entry point
/// and Iris focus flags belong only to the preview. Unchanged files retain
/// their original bytes so desktop can reuse its staged inputs.
Pack terrainSource(Pack pack, String path) {
  if (!path.endsWith('.json') ||
      !const {
        'dimensions',
        'regions',
        'biomes',
      }.contains(path.split('/').first)) {
    throw const FormatException('Choose a dimension, region or biome.');
  }
  if (!pack.files.containsKey(path)) {
    throw FormatException('Missing preview resource: $path');
  }
  pack.read(path);
  final key = loadKey(path);
  if (path.startsWith('dimensions/')) {
    if (path == pack.dimension) return pack;
    return Pack(key, pack.files);
  }
  if (!pack.files.containsKey(pack.dimension)) {
    throw FormatException('Missing dimension: ${pack.dimension}');
  }
  final biome = path.startsWith('biomes/');
  final doc = pack.read(pack.dimension)
    ..remove(biome ? 'focusRegion' : 'focus')
    ..[biome ? 'focus' : 'focusRegion'] = key;
  return pack.write(pack.dimension, doc);
}
