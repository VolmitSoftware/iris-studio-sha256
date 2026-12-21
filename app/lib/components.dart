import 'atlas.dart';
import 'caves.dart';
import 'creation.dart';
import 'pack.dart';

enum BiomeRole {
  land('Land', 'landBiomes'),
  sea('Sea', 'seaBiomes'),
  shore('Shore', 'shoreBiomes'),
  cave('Caves', 'caveBiomes');

  final String label, field;
  const BiomeRole(this.label, this.field);
}

/// A guided insertion writes all dependencies in a single undoable revision.
extension Components on Pack {
  Pack insertBiome(String region, String id, Foundation preset) {
    if (!identifier.hasMatch(id)) {
      throw const FormatException('Invalid biome key');
    }
    final path = 'biomes/$id.json', generator = 'generators/terrain/$id.json';
    if (files.containsKey(path) || files.containsKey(generator)) {
      throw StateError('Choose a key with no biome or terrain generator.');
    }
    final template =
        (Creation(preset)
              ..name = preset.title
              ..key = 'sample')
            .build();
    final biome = template.read('biomes/starter.json');
    // A single biome assistant imports terrain and layers. Vegetation
    // and model placements are optional additions with their own files.
    biome.remove('proceduralObjects');
    if (biome['floatingChildBiomes'] is List) {
      for (final island
          in (biome['floatingChildBiomes'] as List).whereType<Json>()) {
        if (island['biome'] == 'starter') island['biome'] = id;
      }
    }
    final link = biome['generators'].first as Json;
    final source = template.read('generators/${link["generator"]}.json');
    // Iris groups identical generators by value. Keep each new biome's
    // generator distinct even when the same preset is used repeatedly.
    final used = <int>{};
    for (final file in files.keys.where(
      (file) => file.startsWith('generators/') && file.endsWith('.json'),
    )) {
      try {
        final value = read(file)['seed'];
        if (value is int) used.add(value);
      } on FormatException {
        // An unrelated invalid resource is reported by the pack inspector.
      }
    }
    var seed = source['seed'] as int;
    while (used.contains(seed)) {
      seed++;
    }
    source['seed'] = seed;
    link['generator'] = 'terrain/$id';
    biome['name'] = id.replaceAll('_', ' ');
    final parent = read(region);
    final roots = parent.putIfAbsent('landBiomes', () => <dynamic>[]);
    if (roots is! List) {
      throw const FormatException('Region needs a land biome list');
    }
    if (!roots.contains(id)) roots.add(id);
    return write(generator, source).write(path, biome).write(region, parent);
  }

  Pack attach(String parent, String asset, {BiomeRole role = BiomeRole.land}) {
    final owner = read(parent);
    final kind = asset.split('/').first;
    if (!files.containsKey(asset)) throw StateError('Missing $asset');
    final key = asset.substring(kind.length + 1, asset.lastIndexOf('.'));
    void add(String field, Object value) {
      final list = owner.putIfAbsent(field, () => <dynamic>[]);
      if (list is! List) throw FormatException('Expected a list for $field');
      if (!list.contains(value)) list.add(value);
    }

    switch (kind) {
      case 'regions':
        if (!parent.startsWith('dimensions/')) {
          throw const FormatException('Choose a dimension for this region.');
        }
        add('regions', key);
      case 'biomes':
        if (!parent.startsWith('regions/')) {
          throw const FormatException('Choose a region for this biome.');
        }
        add(role.field, key);
      case 'caves':
        return placeCave(asset, parent, mode: owner['caveMode'] ?? 'ADD');
      case 'procedural':
      case 'objects':
        add('objects', {
          'place': [kind == 'objects' ? key : 'procedural/$key'],
          'chance': .1,
          'density': 1,
        });
      case 'structures':
        add('structures', {
          'structures': [key],
          'anchor': 'SURFACE',
          'spacing': 32,
          'separation': 8,
        });
      case 'spawners':
        add('entitySpawners', key);
      default:
        throw FormatException('No placement for $kind');
    }
    return write(parent, owner);
  }

  Pack insertTree(String biome, String id, {required bool pine}) {
    final path = 'procedural/trees/$id.json';
    if (!identifier.hasMatch(id) || files.containsKey(path)) {
      throw StateError('Choose an unused tree key.');
    }
    final draft = Creation(Foundation.overworld);
    if (pine) {
      draft.trunk = 'spruce_log';
      draft.foliage = 'spruce_leaves';
      draft.treeHeight = 14;
      draft.branches = 9;
    }
    return write(path, draft.tree()).attach(biome, path);
  }
}
