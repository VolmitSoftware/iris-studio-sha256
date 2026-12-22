import 'dart:math' as math;

import 'atlas.dart';
import 'pack.dart';
import 'preview.dart';

/// A suggested layer stack, from the visible surface down. The tuples are
/// (minimum thickness, maximum thickness, material weights).
typedef Stratum = (int, int, Map<String, int>);

const materialPresets = <String, List<Stratum>>{
  'Forest floor': [
    (1, 1, {'grass_block': 7, 'podzol': 2, 'coarse_dirt': 1}),
    (2, 4, {'dirt': 8, 'rooted_dirt': 2}),
    (2, 3, {'stone': 5, 'andesite': 1}),
  ],
  'Sedimentary rock': [
    (1, 2, {'gravel': 3, 'clay': 1}),
    (1, 2, {'calcite': 4, 'diorite': 1}),
    (3, 6, {'tuff': 4, 'stone': 3}),
  ],
  'Sandstone': [
    (2, 3, {'sand': 8, 'suspicious_sand': 1}),
    (3, 5, {'sandstone': 9, 'cut_sandstone': 1}),
    (1, 3, {'smooth_sandstone': 1}),
  ],
  'Volcanic stone': [
    (1, 2, {'blackstone': 6, 'basalt': 3, 'magma_block': 1}),
    (2, 5, {'smooth_basalt': 5, 'tuff': 1}),
    (1, 3, {'deepslate': 1}),
  ],
  'Glacial shelf': [
    (1, 2, {'snow_block': 6, 'packed_ice': 1}),
    (2, 6, {'packed_ice': 5, 'blue_ice': 1}),
    (2, 4, {'stone': 5, 'gravel': 1}),
  ],
  'Reef bed': [
    (1, 2, {'sand': 4, 'gravel': 2, 'clay': 1}),
    (2, 4, {'sandstone': 4, 'stone': 1}),
  ],
};

List<Json> materialLayers(String preset) => [
  for (final (min, max, weights) in materialPresets[preset]!)
    {
      'minHeight': min,
      'maxHeight': max,
      'palette': [
        for (final entry in weights.entries)
          {
            'block': 'minecraft:${entry.key}',
            if (entry.value > 1) 'weight': entry.value,
          },
      ],
    },
];

int weightOf(dynamic item) => item is Map && item['weight'] is int
    ? (item['weight'] as int).clamp(1, 1000)
    : 1;

Map<String, String> inlineStates(String key) {
  if (!key.contains('[')) return {};
  return {
    for (final pair in key.split('[').last.replaceAll(']', '').split(','))
      if (pair.contains('='))
        pair.split('=').first.trim(): pair.split('=').last.trim(),
  };
}

Map<String, String> blockStates(String id, dynamic data) => {
  ...inlineStates(id),
  if (data is Map)
    for (final e in data.entries) '${e.key}': '${e.value}',
};

String blockWithState(Json item) {
  final name = item['block'] is String
      ? item['block'] as String
      : 'minecraft:stone';
  if (item['data'] is! Map || item['data'].isEmpty) return name;
  final data = blockStates(name, item['data']);
  return '${name.split("[").first}[${data.entries.map((e) => "${e.key}=${e.value}").join(",")}]';
}

/// Iris merges the placement's state overrides on top of each linked block.
/// Keep the original key in the document and only resolve for display.
class BlockAppearance {
  final String id;
  final Map<String, String> states;
  final bool cyclic;
  BlockAppearance(this.id, this.states, {this.cyclic = false});
  String get key => blockWithState({'block': id, 'data': states});
}

BlockAppearance resolveBlock(
  Pack? pack,
  String key, [
  Map<String, String>? overrides,
]) {
  var id = key.split('[').first;
  var states = <String, String>{...inlineStates(key), ...?overrides};
  final seen = <String>{};
  while (pack != null &&
      !id.contains(':') &&
      pack.files.containsKey('blocks/$id.json')) {
    if (!seen.add(id)) return BlockAppearance(id, states, cyclic: true);
    try {
      final doc = pack.read('blocks/$id.json');
      final base = doc['block'];
      if (base is! String) break;
      states = {...blockStates(base, doc['data']), ...states};
      id = base.split('[').first;
    } on FormatException {
      break; // The document inspector reports the invalid definition.
    }
  }
  return BlockAppearance(id, states);
}

Json? resolveMaterial(Pack pack, dynamic item) {
  if (item is Json) return item;
  if (item is String && item.startsWith('snippet/')) {
    final path = item.endsWith('.json') ? item : '$item.json';
    if (pack.files.containsKey(path)) {
      try {
        return pack.read(path);
      } on FormatException {
        return null;
      }
    }
  }
  return null;
}

/// Deterministic illustrative cross-section. Actual slope and style sampling
/// are handled by the native Studio palette inspector.
class PaletteSample {
  final model = Model();
  final Map<String, int> counts = {};
  final unresolved = <String>{};
  PaletteSample(
    Pack pack,
    List layers,
    int seed, {
    int? isolate,
    int Function(int, int)? relief,
  }) {
    final prepared = <({int min, int max, List<(int, String)> blocks})>[];
    for (final (i, entry) in layers.indexed) {
      if (isolate != null && isolate != i) continue;
      final layer = resolveMaterial(pack, entry);
      if (layer == null || layer['palette'] is! List) {
        unresolved.add(entry.toString());
        continue;
      }
      final min = layer['minHeight'] is int
          ? (layer['minHeight'] as int).clamp(0, 2032)
          : 1;
      final max = layer['maxHeight'] is int
          ? (layer['maxHeight'] as int).clamp(1, 2032)
          : 1;
      var total = 0;
      final blocks = <(int, String)>[];
      for (final raw in layer['palette']) {
        final item = resolveMaterial(pack, raw);
        if (item == null) {
          unresolved.add('$raw');
          continue;
        }
        final resolved = resolveBlock(pack, blockWithState(item));
        if (resolved.cyclic) unresolved.add(resolved.id);
        total += weightOf(item);
        blocks.add((total, resolved.key));
      }
      if (blocks.isNotEmpty) {
        prepared.add((min: min, max: math.max(min, max), blocks: blocks));
      }
    }
    final random = math.Random(seed);
    for (var x = 0; x < 22; x++) {
      for (var z = 0; z < 14; z++) {
        var depth = 0;
        final y0 = relief?.call(x, z) ?? 0;
        for (final item in prepared) {
          final fraction =
              (2 + math.sin(.6 * x + seed) + math.cos(.45 * z + depth)) / 4;
          final thickness = (item.min + (item.max - item.min) * fraction)
              .round();
          for (var y = 0; y < thickness && depth < 30; y++, depth++) {
            final pick = random.nextInt(item.blocks.last.$1);
            final block = item.blocks.firstWhere((row) => row.$1 > pick).$2;
            counts[block] = (counts[block] ?? 0) + 1;
            // An orbit or a layer cut can expose any column from below.
            model.voxels.add((x: x, y: y0 - depth, z: z, block: block));
          }
          if (depth >= 30) break;
        }
      }
    }
  }
}

List<dynamic> layersFor(Json doc, String channel) {
  if (channel == '') return [doc];
  final values = doc[channel];
  return values is List
      ? values
      : values == null
      ? []
      : [values];
}
