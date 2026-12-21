import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

// Each row selects a climate, land pool, sea, shore and underground pool.
// Keep the source file names so that all subresources remain editable.
const regions = {
  'orchards': (
    'Golden orchards',
    'temperate',
    'temperate/golden-poplar-grove temperate/meadows temperate/flower-forest temperate/cherry-blossom-forest',
    'ocean/deep',
    'temperate/shore/oak-beach',
    'chalk-gardens travertine-gardens',
  ),
  'redwoods': (
    'Redwood foothills',
    'tundra',
    'tundra/redwood-forest tundra/amber-poplar-forest tundra/autumn tundra/taiga',
    'tundra/sea/lake',
    'tundra/shore/beach-stone',
    'moss-pillars drip',
  ),
  'summits': (
    'Alpine divide',
    'terralost',
    'terralost/alpine-grove terralost/alpine-highlands mountain/mountain mountain/calcite-base',
    'ocean/dark-depth-ocean',
    'tundra/shore/beach',
    'mountain-caves calcite',
  ),
  'marsh': (
    'Willow floodplain',
    'swamp',
    'swamp/marsh swamp/handy-willow-forest swamp/swamp-mangrove-lake estranged/stiltroot-shallows',
    'swamp/sea/lake',
    'swamp/shore/beach',
    'swamp lush',
  ),
  'dunes': (
    'Oasis country',
    'hot',
    'hot/desert-dunes hot/desert-dunes-red hot/oasis hot/small-valley',
    'hot/sea/ocean',
    'hot/shore/beach',
    'sandstone sand-hollows',
  ),
  'mesas': (
    'Painted mesas',
    'hot',
    'mesa/red mesa/plateau mesa/valleys mesa/yellow',
    'hot/sea/ocean-cliffs',
    'hot/shore/beach-grass',
    'red-sandstone mixed-sandstone',
  ),
  'rime': (
    'Blue ice fields',
    'frozen',
    'frozen/ice-spikes frozen/hills frozen/pale-pines frozen/tundra-winter',
    'frozen/sea/ocean',
    'frozen/shore/beach',
    'glacial frost-shards',
  ),
  'taiga': (
    'Winter pines',
    'frozen',
    'frozen/pines frozen/pine-hills frozen/spruce-plains tundra/frosted-peaks',
    'frozen/sea/ocean',
    'frozen/shore/beach',
    'ice-lite ice-caves',
  ),
  'caldera': (
    'Cinder highlands',
    'tropical',
    'tropical/volcanoes tropical/volcanic-plains tropical/beach-charred tropical/mountain-middle',
    'tropical/submerged-volcanic',
    'tropical/beach-charred',
    'sulfur-hollows volcanic',
  ),
  'reefs': (
    'Coral keys',
    'tropical',
    'tropical/rainforest-island tropical/island-beach tropical/plains temperate/island',
    'ocean/warm',
    'tropical/beach',
    'travertine-gardens lantern-grotto',
  ),
  'rainforest': (
    'Bamboo headwaters',
    'tropical',
    'tropical/rainforest tropical/bamboo-forest tropical/wilds tropical/rainforest-hills',
    'tropical/sea/coral-ocean',
    'tropical/beach-bamboo',
    'jungle moss-pillars',
  ),
  'orchid': (
    'Bloomspire groves',
    'estranged',
    'estranged/bloomspire-orchard estranged/birchglass-heath estranged/bonsai estranged/candlewood-grove',
    'ocean/rich-oceans',
    'temperate/shore/beach',
    'amethyst crystalized-overgrown',
  ),
  'needles': (
    'Windcut spires',
    'estranged',
    'estranged/skyreach-pines estranged/slinky-spires estranged/spindlewood estranged/baobab-grove',
    'ocean/deep',
    'temperate/shore/beach',
    'flux-crystal-caverns magnetic-hollows',
  ),
  'glass': (
    'Magnetic badlands',
    'magnetics',
    'magnetics/glass magnetics/dunes magnetics/plains magnetics/mycelium',
    'ocean/deep',
    'ocean/shore/beach',
    'polarity-grotto magnetic-hollows',
  ),
  'fungi': (
    'Giant mushroom beds',
    'mushroom',
    'mushroom/forest mushroom/crimson-forest mushroom/warped-forest mushroom/plains',
    'mushroom/sea/lake',
    'mushroom/shore/beach',
    'mushroom lantern-grotto',
  ),
  'geodes': (
    'Amethyst terraces',
    'terralost',
    'terralost/amethyst-rainforest terralost/amethyst-canyon estranged/weeping-mire estranged/mistveil-swamp',
    'ocean/deep',
    'tundra/shore/beach',
    'amethyst travertine-gardens',
  ),
  'embers': (
    'Emberbark wastes',
    'estranged',
    'estranged/emberbark-woods estranged/emberbark-poplar-grove hot/desert-dunes tropical/volcanic-plains',
    'hot/sea/ocean',
    'hot/shore/beach',
    'ember-rifts ember-vaults',
  ),
  'souls': (
    'Soul glass barrens',
    'frozen',
    'frozen/ice-spikes frozen/plains frozen/pines frozen/pale-pines',
    'frozen/sea/ocean',
    'frozen/shore/beach',
    'frost-vaults glacial',
  ),
  'warped': (
    'Warped canopy',
    'mushroom',
    'mushroom/warped-forest estranged/candlewood-grove estranged/baobab-grove mushroom/crimson-forest',
    'mushroom/sea/lake',
    'mushroom/shore/beach',
    'mushroom lava-lamp',
  ),
  'basalt': (
    'Basalt rift',
    'hot',
    'mesa/red mesa/dark hot/mountain-plains tropical/beach-charred',
    'hot/sea/ocean-cliffs',
    'hot/shore/beach',
    'volcanic sulfur',
  ),
};
const nether = {'embers', 'souls', 'warped', 'basalt'};

// Group the original IrisDimensions builds by silhouette. Each start pool
// rolls one complete model, with ordinary editable pieces and equal weights.
const landmarks = {
  'overworld': {
    'watchtowers': ('Watchtowers', 'tower tower-twin'),
    'broken-mill': ('Broken mill', 'brokmill1'),
    'woodland-homes': ('Woodland homes', 'hut rustic4'),
    'temple': ('Temple ruins', 'ruins-greek-temple'),
    'sandstone-ruins': ('Sandstone ruins', 'ruins-desert-1 ruins-desert-2'),
    'lost-outposts': ('Lost outposts', 'ruin2 ruin3 ruin4'),
    'fallen-swords': (
      'Fallen swords',
      'swordnp1 swordnp2 swordnpstr1 swordnpstr2',
    ),
    'stone-gates': ('Stone gates', 'giantportal1 giantportal2 giantportal3'),
    'oak-spindles': ('Oak spindles', 'oakspindle1 oakspindle3 oakspindle5'),
    'amethyst': ('Amethyst geodes', 'amethyst1 amethyst3 amethyst5'),
    'marsh-giants': (
      'Marsh giants',
      'swampforearm1 swampforearm3 swampforearm5',
    ),
    'buried-hands': ('Buried hands', 'bonehand1 bonehand2 bonehand3'),
  },
  'underworld': {
    'titan-skull': ('Titan skull', 'basalt/clutter/skull1'),
    'magma-spires': (
      'Magma spires',
      'soul/clutter/magmaspire1 soul/clutter/magmaspire2 soul/clutter/magmaspire3',
    ),
    'soul-crystals': (
      'Soul crystals',
      'soul/structures/crystal1 soul/structures/crystal5 soul/structures/crystal7',
    ),
    'bone-spires': (
      'Bone spires',
      'basalt/clutter/bonespire1 basalt/clutter/bonespire6 basalt/clutter/bonespire14',
    ),
    'crimson-spires': (
      'Crimson spires',
      'crimson/trees/jungle/spire1 crimson/trees/jungle/spire3 crimson/trees/jungle/spire6',
    ),
  },
};

// Several older .iob headers understate the occupied bounds by one block.
// Widen just those axes in the catalog copy. Keep all coordinates, block
// states and block entity payloads intact for the Iris structure compiler.
void fitLandmark(Uint8List bytes) {
  final object = FixedObject.read(bytes);
  if (object.model.voxels.isEmpty) throw StateError('Empty landmark');
  final header = ByteData.sublistView(bytes);
  int fit(int size, int pos) {
    final needed = pos < 0 ? -2 * pos : 2 * pos + 1;
    return size < needed ? needed : size;
  }

  int x = object.width, y = object.height, z = object.depth;
  for (final v in object.model.voxels) {
    x = fit(x, v.x);
    y = fit(y, v.y);
    z = fit(z, v.z);
  }
  header
    ..setInt32(0, x)
    ..setInt32(4, y)
    ..setInt32(8, z);
}

void main(List<String> args) {
  final root = args.firstOrNull ?? '../../../IrisDimensions';
  final inspector = PackInspector(
    Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
  );
  final zip = Archive();
  void add(String path, Uint8List bytes) {
    checkPath(path);
    zip.add(ArchiveFile.bytes(path, bytes)..lastModTime = 0);
  }

  for (final source in ['overworld', 'underworld']) {
    final dir = '$root/$source';
    final files = <String, Uint8List>{};
    final graph = <String, Json>{};
    final names = <String, String>{};
    Json read(String file) =>
        jsonDecode(File('$dir/$file.json').readAsStringSync());
    // Limit each habitat to its characteristic models. Retain the original
    // placement, rotation, scale and replacement rules for the selected models.
    List<Json> objects(List entries) {
      final candidates = <Json>[];
      for (final raw in entries) {
        final obj = raw is String && raw.startsWith('snippet/')
            ? read(raw)
            : raw;
        if (obj is! Json || obj['place'] is! List) continue;
        final models = (obj['place'] as List)
            .whereType<String>()
            .where((key) {
              final f = File('$dir/objects/$key.iob');
              return f.existsSync() && f.lengthSync() < 65536;
            })
            .take(2)
            .toList();
        if (models.isNotEmpty) candidates.add({...obj, 'place': models});
      }
      int score(Json m) =>
          RegExp(
            'tree|palm|willow|redwood|coral|mushroom|sphinx|cactus|crystal',
          ).hasMatch(m['place'].first)
          ? 0
          : 1;
      candidates.sort((a, b) => score(a).compareTo(score(b)));
      return candidates.take(2).toList();
    }

    void collect(String path, [Json? initial]) {
      if (files.containsKey(path)) return;
      checkPath(path);
      if (path.endsWith('.iob')) {
        files[path] = File('$dir/$path').readAsBytesSync();
        return;
      }
      final doc = initial ?? read(path.substring(0, path.length - 5));
      if (path.startsWith('biomes/')) {
        // Keep an independent, finite pool. The source packs' child links
        // otherwise pull in whole continents, towns and their loot tables.
        for (final key in [
          'children',
          'floatingChildBiomes',
          'childStyle',
          'childShrinkFactor',
          'structures',
          'loot',
        ]) {
          doc.remove(key);
        }
        if (!path.startsWith('biomes/carving/')) doc.remove('caves');
        final placements = doc.remove('objects');
        if (placements is List) {
          final keep = objects(placements);
          if (keep.isNotEmpty) doc['objects'] = keep;
        }
        if (path == 'biomes/terralost/amethyst-canyon.json') {
          doc['name'] = 'Amethyst Canyon';
        }
        names[loadKey(path)] = doc['name'] ?? loadKey(path);
      }
      final bytes = files[path] = utf8.encode(jsonEncode(doc));
      final facts = inspector.inspect(path, bytes);
      if (facts.issues.isNotEmpty) throw StateError(facts.issues.join('\n'));
      final outgoing = graph[path] = <String, dynamic>{};
      for (final link in facts.links) {
        if (link.type == 'blocks' && !File('$dir/${link.to}').existsSync()) {
          continue;
        }
        final targets = outgoing.putIfAbsent(
          link.trail.first,
          () => <String>[],
        ) as List<String>;
        if (!targets.contains(link.to)) targets.add(link.to);
        collect(link.to);
      }
    }

    for (final e in regions.entries) {
      if (nether.contains(e.key) != (source == 'underworld')) continue;
      final (title, climate, land, sea, shore, caves) = e.value;
      final reference = read('regions/$climate');
      final data = <String, dynamic>{
        for (final k in [
          'hydrologyPolicy',
          'landBiomeZoom',
          'shoreBiomeZoom',
          'seaBiomeZoom',
          'shoreHeightMin',
          'shoreHeightMax',
          'shoreHeightZoom',
          'caveBiomeZoom',
          'caves',
        ])
          if (reference.containsKey(k)) k: reference[k],
        // Give regions from the same climate distinct colors on the map.
        'color':
            const {
              'mesas': '#CE7141',
              'taiga': '#6EA78F',
              'caldera': '#D85836',
              'reefs': '#3AC8CB',
              'needles': '#8873C7',
              'geodes': '#BD83DE',
              'embers': '#D35A47',
            }[e.key] ??
            reference['color'],
        'name': title,
        'landBiomes': land.split(' '),
        'seaBiomes': [sea],
        'shoreBiomes': [shore],
        'caveBiomes': [for (final id in caves.split(' ')) 'carving/$id'],
      };
      collect('regions/wild/${e.key}.json', data);
    }
    final dimension = read('dimensions/$source');
    collect('loot/global-clutter.json');
    final features = <Json>[];
    for (final feature
        in (dimension['subterrainFeatures'] as List).cast<Json>()) {
      if (!names.containsKey(feature['biome'])) continue;
      final child = feature['childBiome'];
      if (child is String && child.isNotEmpty) collect('biomes/$child.json');
      features.add(feature);
    }
    // These bands have no dependencies on the full source packs' biome pools.
    final deposits = <String, Json>{};
    for (final key in (dimension['deposits'] as List).cast<String>()) {
      final band = read(key);
      if (band.containsKey('includedBiomes') ||
          band.containsKey('excludedBiomes')) {
        continue;
      }
      deposits[key.split('/').last] = band;
    }
    final builds = <String, Json>{};
    for (final entry in landmarks[source]!.entries) {
      final id = 'wild/${entry.key}';
      final (name, variants) = entry.value;
      final pieces = <Json>[];
      final models = <String>[];
      final prefix = source == 'overworld' ? 'structures' : 'underworld';
      for (final variant in variants.split(' ')) {
        final piece = '$id/${variant.split('/').last}';
        final model = 'objects/$piece.iob';
        final original = File('$dir/objects/$prefix/$variant.iob');
        // Biomes may use the same source as an ordinary object. Keep their
        // copy intact when adapting the header for jigsaw assembly.
        files[model] = original.readAsBytesSync();
        fitLandmark(files[model]!);
        collect('jigsaw-pieces/$piece.json', {
          'object': piece,
          'displayName': '$name ${pieces.length + 1}',
          'rotatable': true,
          'connectors': [],
        });
        models.add(model);
        pieces.add({'piece': piece, 'weight': 1, 'chance': 1});
      }
      collect('jigsaw-pools/$id.json', {'pieces': pieces});
      collect('structures/$id.json', {
        'startPool': id,
        'maxDepth': 1,
        'maxSizeChunks': 8,
        'placeMode': 'CENTER_HEIGHT',
      });
      builds[id] = {'name': name, 'models': models};
    }
    final metadata = {
      'landmarks': builds,
      'graph': graph,
      'names': names,
      'features': features,
      'deposits': deposits,
      'height': dimension['dimensionHeight'],
      'fallbacks': dimension['blockFallbacks'],
      'loot': dimension['loot'],
    };
    add('$source/catalog.json', utf8.encode(jsonEncode(metadata)));
    for (final e in files.entries) {
      add('$source/${e.key}', e.value);
    }
    stdout.writeln(
      '$source: ${files.length} resources, ${names.length} biomes',
    );
  }
  File('lib/assets/landscapes.zip')
      .writeAsBytesSync(ZipEncoder().encodeBytes(zip));
}
