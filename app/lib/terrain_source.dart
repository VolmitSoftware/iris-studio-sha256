import 'atlas.dart';
import 'pack.dart';
import 'resources.dart';

Iterable<String> _members(dynamic entries, String field) sync* {
  if (entries is! List) return;
  for (final entry in entries) {
    final key = entry is Json ? entry[field] : entry;
    if (key is String && key.isNotEmpty) yield key;
  }
}

/// Follow the region order used by IrisDimension.resolveFocusRegion.
/// A direct assignment takes priority over a parent biome in another pool.
String? focusedRegion(
  Json dimension,
  String biome,
  Json Function(String) read,
) {
  final pools = <String, List<String>>{};
  for (final id in _members(dimension['regions'], 'region')) {
    final region = read('regions/$id.json');
    final keys = pools[id] = [
      for (final pool in [
        'landBiomes',
        'seaBiomes',
        'shoreBiomes',
        'caveBiomes',
      ])
        ..._members(region[pool], 'biome'),
    ];
    if (keys.contains(biome)) return id;
  }
  final seen = <String>{};
  for (final entry in pools.entries) {
    final pending = entry.value;
    while (pending.isNotEmpty) {
      final key = pending.removeLast();
      if (key == biome) return entry.key;
      if (!seen.add(key)) continue;
      final doc = read('biomes/$key.json');
      pending.addAll(_members(doc['children'], 'biome'));
      if (doc['carvingBiome'] case final String carving) pending.add(carving);
    }
  }
  return null;
}

// A snapshot never changes. Avoid decoding the same region lists while
// typing a name or redrawing the preview toolbar.
final _owners = Expando<Map<String, String>>();

String geographyDimension(Pack pack, String path) {
  final owners = _owners[pack] ??= {};
  return owners.putIfAbsent(path, () {
    final primary = pack.dimension;
    final others =
        pack.files.keys
            .where(
              (name) =>
                  name != primary &&
                  name.startsWith('dimensions/') &&
                  name.endsWith('.json') &&
                  identifier.hasMatch(loadKey(name)),
            )
            .toList()
          ..sort();
    if (others.isEmpty) return primary;
    Json read(String file) {
      if (!pack.files.containsKey(file)) return {};
      try {
        return pack.read(file);
      } on FormatException {
        return {};
      }
    }

    final key = loadKey(path);
    for (final file in [primary, ...others]) {
      final dimension = read(file);
      final assigned = path.startsWith('regions/')
          ? _members(dimension['regions'], 'region').contains(key)
          : focusedRegion(dimension, key, read) != null;
      if (assigned) return file;
    }
    return primary;
  });
}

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
  final owner = geographyDimension(pack, path);
  if (owner != pack.dimension) pack = Pack(loadKey(owner), pack.files);
  if (!pack.files.containsKey(pack.dimension)) {
    throw FormatException('Missing dimension: ${pack.dimension}');
  }
  final biome = path.startsWith('biomes/');
  final doc = pack.read(pack.dimension)
    ..remove(biome ? 'focusRegion' : 'focus')
    ..[biome ? 'focus' : 'focusRegion'] = key;
  return pack.write(pack.dimension, doc);
}
