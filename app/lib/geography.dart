import 'dart:math' as math;

import 'atlas.dart';
import 'caves.dart';
import 'components.dart';
import 'creation.dart';
import 'host.dart';
import 'materials.dart';
import 'iob.dart';
import 'noise.dart';
import 'pack.dart';
import 'preview.dart';
import 'recipes.dart';
import 'terrain_source.dart';

import 'water.dart';
export 'water_config.dart' show climates, climatePolicy;

const terrainShapes = <String, (int, int, String?)>{
  'Rolling hills': (3, 32, null),
  'Mountain range': (18, 136, 'Ridges'),
  'Mesa': (12, 68, 'Eroded cliffs'),
  'Coastal cliffs': (-7, 56, 'Eroded cliffs'),
  'Dunes': (4, 24, 'Dunes'),
  'River valley': (-5, 22, 'Valleys'),
  'Low meadow': (2, 6, null),
};
const groundCover = <String, (double, List<String>)>{
  'Wildflowers': (.15, ['poppy', 'allium', 'dandelion', 'azure_bluet']),
  'Forest ferns': (.24, ['fern', 'short_grass']),
  'Mushrooms': (.12, ['brown_mushroom', 'red_mushroom']),
  'Desert scrub': (.055, ['dead_bush']),
  'Meadow grass': (.34, ['short_grass']),
  'Crimson roots': (.18, ['crimson_roots', 'crimson_fungus']),
};
Json coverRecipe(String name) {
  final (chance, flowers) = groundCover[name]!;
  return {
    'chance': chance,
    'palette': [
      for (final flower in flowers) {'block': 'minecraft:$flower'},
    ],
  };
}

class BiomePlan {
  String id = '',
      name = '',
      terrain = 'Rolling hills',
      surface = 'Forest floor',
      climate = 'Temperate',
      derivative = 'minecraft:forest',
      vegetation = 'Branching oak',
      cover = 'Forest ferns',
      cave = 'None',
      water = 'From climate',
      waterPlant = 'Inherit';
  String? fluid;
  bool enableHydrology = false;
  int heightShift = 0;
  int get low => terrainShapes[terrain]!.$1 + heightShift;
  int get high => terrainShapes[terrain]!.$2 + heightShift;

  // Use an explicit, comparable generator range. Composite biome stacks
  // and linked entries need the actual region preview to judge their height.
  ({String biome, int low, int high, int shift})? neighbor(Pack source) {
    final entries = source.read(region)['landBiomes'];
    if (entries is! List) return null;
    for (final entry in entries) {
      final key = entry is Json ? entry['biome'] : entry;
      if (key is! String || !source.files.containsKey('biomes/$key.json')) {
        continue;
      }
      try {
        final rows = source.read('biomes/$key.json')['generators'];
        if (rows is! List || rows.length != 1 || rows.first is! Json) continue;
        final a = rows.first['min'], b = rows.first['max'];
        if (a is! int || b is! int || b < a) continue;
        final (min, max, _) = terrainShapes[terrain]!;
        return (
          biome: key,
          low: a,
          high: b,
          shift: ((a + b - min - max) / 2).round(),
        );
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  Json get policy => {
    ...climatePolicy(climate),
    ...?waterPolicies[water],
    'fluid': ?fluid,
    if (waterPlant != 'Inherit')
      'decorators': [if (waterPlant != 'None') waterPlants[waterPlant]!],
  };
  String region;
  BiomePlan(this.region);

  void preset(String title) {
    final (shape, material, weather, biome, tree, plants) = presets[title]!;
    terrain = shape;
    heightShift = 0;
    surface = material;
    climate = weather;
    derivative = 'minecraft:$biome';
    vegetation = tree;
    cover = plants;
  }

  static const presets = {
    'Forest': (
      'Rolling hills',
      'Forest floor',
      'Temperate',
      'forest',
      'Branching oak',
      'Forest ferns',
    ),
    'Meadow': (
      'Low meadow',
      'Forest floor',
      'Temperate',
      'meadow',
      'None',
      'Wildflowers',
    ),
    'Swamp': (
      'River valley',
      'Forest floor',
      'Tropical',
      'swamp',
      'Mangrove',
      'Mushrooms',
    ),
    'Jungle': (
      'Coastal cliffs',
      'Forest floor',
      'Tropical',
      'jungle',
      'Jungle giant',
      'Forest ferns',
    ),
    'Tundra': (
      'Mountain range',
      'Glacial shelf',
      'Polar',
      'snowy_plains',
      'Tall spruce',
      'None',
    ),
    'Badlands': (
      'Mesa',
      'Sandstone',
      'Arid',
      'badlands',
      'None',
      'Desert scrub',
    ),
    'Ash fields': (
      'Mountain range',
      'Volcanic stone',
      'Volcanic',
      'basalt_deltas',
      'Basalt spires',
      'None',
    ),
  };
  String get biomePath => 'biomes/$id.json';
  String get generatorPath => 'generators/terrain/$id.json';
  String get treePath => 'procedural/biomes/$id.json';
  String get cavePath => 'caves/biomes/$id.json';
  List<String> get files => [
    biomePath,
    generatorPath,
    if (vegetation != 'None') treePath,
    if (cave != 'None') cavePath,
  ];
  String? error(Pack source) {
    if (!identifier.hasMatch(id)) {
      return 'Use lowercase letters, numbers, underscores or hyphens.';
    }
    if (name.trim().length < 2) {
      return 'Choose a biome name with at least two characters.';
    }
    if (!source.files.containsKey(region) || !region.startsWith('regions/')) {
      return 'Choose a region for this biome.';
    }
    final land = source.read(region)['landBiomes'];
    if (land != null && land is! List) {
      return 'Fix the land biome list in $region before adding a biome.';
    }
    for (final key in files) {
      if (source.files.containsKey(key)) return '$key already exists.';
    }
    final root = source.read(geographyDimension(source, region));
    if (enableHydrology &&
        root.containsKey('hydrology') &&
        root['hydrology'] is! Json) {
      return 'Check the dimension hydrology settings before enabling water.';
    }
    if (fluid != null &&
        !activeFluids(objectOrEmpty(root['hydrology'])).contains(fluid)) {
      return 'Choose a filling fluid from the dimension.';
    }
    final world = WorldHeight.read(root, source);
    if (world.boundsIssue case final error?) return error;
    if (world.sea + low < world.floor || world.sea + high >= world.ceiling) {
      return 'Terrain exceeds the build limits. Change the shape or elevation shift.';
    }
    return null;
  }

  Pack build(Pack source) {
    final issue = error(source);
    if (issue != null) throw FormatException(issue);
    var next = source.insertBiome(region, id, Foundation.overworld);
    final biome = next.read(biomePath), gen = next.read(generatorPath);
    final noise = terrainShapes[terrain]!.$3;
    if (noise != null) gen['composite'] = noiseTemplates[noise];
    biome.addAll({
      'name': name.trim(),
      'layers': materialLayers(surface),
      'derivative': derivative,
      'vanillaDerivative': derivative,
      'hydrologyPolicy': policy,
      if (cover != 'None') 'decorators': [coverRecipe(cover)],
    });
    biome['generators'].first.addAll({'min': low, 'max': high});
    next = next.write(biomePath, biome).write(generatorPath, gen);
    if (vegetation != 'None') {
      next = next
          .write(treePath, recipeTemplate(vegetation))
          .attach(biomePath, treePath);
    }
    if (cave != 'None') {
      next = next
          .write(cavePath, caveTemplates[cave]!)
          .placeCave(cavePath, biomePath);
    }
    if (cave != 'None' || enableHydrology) {
      final owner = geographyDimension(source, region);
      final dimension = next.read(owner);
      if (cave != 'None') dimension['carvingEnabled'] = true;
      if (enableHydrology) {
        dimension['hydrology'] = {
          ...objectOrEmpty(dimension['hydrology']),
          'enabled': true,
        };
      }
      next = next.write(owner, dimension);
    }
    return next;
  }
}

extension Geography on Pack {
  String? firstLandBiome(String dimension) {
    final regions = read(dimension)['regions'];
    if (regions is! List) return null;
    for (final item in regions) {
      final key = item is Json ? item['region'] : item;
      final path = 'regions/$key.json';
      if (!files.containsKey(path)) continue;
      try {
        final pool = read(path)['landBiomes'];
        if (pool is! List) continue;
        for (final member in pool) {
          final name = member is Json ? member['biome'] : member;
          if (name is String && files.containsKey('biomes/$name.json')) {
            return name;
          }
        }
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  Pack addRegion(
    String dimension,
    String id,
    String name,
    String climate,
    String biome,
  ) {
    final dest = 'regions/$id.json';
    if (!identifier.hasMatch(id) ||
        name.trim().length < 2 ||
        files.containsKey(dest)) {
      throw const FormatException('Enter a region name and an unused key.');
    }
    if (!files.containsKey('biomes/$biome.json')) {
      throw const FormatException('Choose an existing biome.');
    }
    return write(dest, {
      'name': name.trim(),
      'landBiomes': [biome],
      'hydrologyPolicy': climatePolicy(climate),
    }).attach(dimension, dest);
  }
}

Model biomeSketch(Pack pack, Json doc, int seed, {NoiseAtlas? noise}) {
  final layers = layersFor(doc, 'layers');
  final ground = PaletteSample(
    pack,
    layers,
    seed,
    relief: noise == null ? null : biomeRelief(pack, doc, noise, seed),
  ).model;
  final surface = <(int, int), int>{};
  for (final v in ground.voxels) {
    surface.putIfAbsent((v.x, v.z), () => v.y);
  }
  final rng = math.Random(seed);
  final placements = doc['objects'];
  final recipes = resolveMaterial(pack, doc['proceduralObjects'])?['recipes'];
  final decorators = doc['decorators'];
  if (decorators is List) {
    for (final entry in decorators) {
      final row = resolveMaterial(pack, entry);
      if (row == null) continue;
      final palette = row['palette'];
      if (palette is! List || palette.isEmpty) continue;
      final chance = numberOr(row['chance'], .1).clamp(0, 1);
      for (int x = 0; x < 22; x++) {
        for (int z = 0; z < 14; z++) {
          if (rng.nextDouble() >= chance) continue;
          final pick = palette[rng.nextInt(palette.length)];
          if (pick is Json && pick['block'] is String) {
            ground.voxels.add((
              x: x,
              y: 1 + (surface[(x, z)] ?? 0),
              z: z,
              block: resolveBlock(pack, blockWithState(pick)).key,
            ));
          }
        }
      }
    }
  }
  for (final collection in [recipes, placements]) {
    if (collection is! List) continue;
    for (final entry in collection) {
      final row = resolveMaterial(pack, entry);
      if (row == null || row['chance'] == 0) continue;
      final keys = row['place'];
      if (keys is! List) continue;
      for (final key in keys.whereType<String>()) {
        final id = key.split('#').first;
        final file = '$id.json';
        final bytes = pack.files['objects/$id.iob'];
        final Model object;
        int lift = 1 + (surface[(11, 7)] ?? 0);
        if (file.startsWith('procedural/') && pack.files.containsKey(file)) {
          object = Growth(pack, Recipe(pack.read(file)), seed, 0).model();
        } else if (bytes != null) {
          object = FixedObject.read(bytes).model;
          if (object.voxels.isEmpty) continue;
          lift -= object.voxels.map((v) => v.y).reduce(math.min);
        } else {
          continue;
        }
        for (final v in object.voxels) {
          ground.voxels.add((
            x: v.x + 11,
            y: v.y + lift,
            z: v.z + 7,
            block: v.block,
          ));
        }
        return ground;
      }
    }
  }
  return ground;
}

/// Sample the linked generators over the same footprint as the material
/// swatch. Center the relief at the object anchor so absolute height offsets
/// do not leave a large empty margin around the model.
int Function(int, int)? biomeRelief(
  Pack pack,
  Json doc,
  NoiseAtlas noise,
  int seed,
) {
  final heights = List.filled(22 * 14, 0.0);
  for (final entry in layersFor(doc, 'generators')) {
    final row = resolveMaterial(pack, entry);
    if (row == null) continue;
    final path = 'generators/${row['generator']}.json';
    if (!pack.files.containsKey(path)) continue;
    final range = numberOr(row['max'], 0) - numberOr(row['min'], 0);
    try {
      final grid = NoiseSketch(
        pack,
        noise,
        seed,
      ).sample(NoiseRequest(path, size: 22, span: 22));
      for (int i = 0; i < heights.length; i++) {
        final value = grid.at(i % 22, i ~/ 22 + 4);
        if (value.isFinite) heights[i] += value * range;
      }
    } on FormatException {
      // A missing engine-only noise style still allows a material preview.
    }
  }
  return (x, z) =>
      (heights[z * 22 + x] - heights[7 * 22 + 11]).clamp(-12, 12).round();
}
