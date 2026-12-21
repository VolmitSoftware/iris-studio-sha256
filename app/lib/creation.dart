import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'pack.dart';
import 'caves.dart';
import 'jigsaw_kits.dart';
import 'materials.dart';
import 'landscapes.dart';
import 'noise.dart';
import 'water.dart' show waterFluid;
part 'world_profiles.dart';

enum Foundation {
  blank('Blank', 'grass_block', 'plains', 96, 96),
  overworld('Rolling hills', 'grass_block', 'plains', 3, 32),
  desert('Desert', 'sand', 'desert', 4, 42),
  frozen('Frozen', 'snow_block', 'snowy_plains', 10, 78),
  volcanic('Volcanic', 'basalt', 'badlands', 8, 116),
  islands('Archipelago', 'sand', 'beach', 1, 27),
  standard('Standard Overworld', 'grass_block', 'forest', 2, 36),
  continental('Continental', 'grass_block', 'meadow', 4, 68),
  skylands('Skylands', 'grass_block', 'meadow', 3, 14),
  cavernous('Cavernous', 'moss_block', 'lush_caves', 6, 31),
  tropical('Tropical', 'grass_block', 'jungle', 1, 49),
  fantasy('Fantasy', 'moss_block', 'cherry_grove', 18, 108),
  underworld('Underworld', 'crimson_nylium', 'crimson_forest', 1, 43),
  sandbox('Flat Sandbox', 'grass_block', 'plains', 4, 4);

  final String title, surface, derivative;
  final int low, high;
  const Foundation(
    this.title,
    this.surface,
    this.derivative,
    this.low,
    this.high,
  );
}

class Creation {
  String name = '', key = '', author = '', description = '';
  Foundation base;
  String surface, rock = 'stone', environment = 'NORMAL';
  int floor = -64, ceiling = 320, sea = 63, low, high, seed = 310;
  double scale = 1, rainfall = 1, waterDensity = .5;
  bool rivers = false,
      caves = false,
      trees = false,
      flowers = false,
      spawns = false;
  int treeHeight = 8, branches = 5, spacing = 32;
  String trunk = 'oak_log', foliage = 'oak_leaves';
  Map<String, String> surfaceState = {}, rockState = {};
  final biomes = <String, Foundation>{};
  final regions = <String>[];
  Uint8List? model;
  bool jigsaw = false;
  String? kit;
  final landmarks = <String>{};
  bool get hasStructures =>
      kit != null || model != null && jigsaw || landmarks.isNotEmpty;
  String caveTemplate = 'Pillar halls';
  String fluid = 'water';
  double? landShare;
  int skyBottom = 155, skyTop = 196;
  double footprint = .52;
  final Map<String, Set<String>> assignments = {};
  final LandscapeCatalog? catalog;
  final habitats = <String>{};
  bool decorateHabitats = true, regionalSpawns = true, regionalLoot = true;
  final excludedMinerals = <String>{}, excludedRooms = <String>{};
  Map<String, List<Json>> get mineralBands =>
      habitats.isEmpty ? {} : catalog!.minerals(edition, ceiling - floor);
  Iterable<Json> get regionalRooms => !caves || habitats.isEmpty
      ? const []
      : catalog!.formations(edition, selectedHabitats, floor, sea);
  String get edition =>
      base == Foundation.underworld ? 'underworld' : 'overworld';
  Iterable<Habitat> get availableHabitats => catalog == null
      ? const []
      : [
          for (final id in base.habitats) catalog!.regions[id]!,
          for (final r in catalog!.regions.values)
            if (r.source == edition && !base.habitats.contains(r.id)) r,
        ];
  Iterable<Habitat> get selectedHabitats sync* {
    for (final id in habitats) {
      yield catalog!.regions[id]!;
    }
  }

  void restoreHabitats() {
    assignments.removeWhere((key, _) => key.startsWith('wild/'));
    habitats.clear();
    if (catalog != null) habitats.addAll(base.habitats);
  }

  Creation(this.base, {this.catalog})
    : low = base.low,
      high = base.high,
      surface = base.surface {
    _defaults(Foundation.blank);
    restoreHabitats();
  }
  void _defaults(Foundation before) {
    if (rock == before.rock && rockState.isEmpty) rock = base.rock;
    if (fluid == before.fluid) fluid = base.fluid;
    if (environment == before.environment) environment = base.environment;
    if (sea == before.sea) sea = base.sea;
    if (scale == before.scale) scale = base.scale;
    if (rivers == before.rivers) rivers = base.rivers;
    if (caves == before.caves) caves = base.caves;
    if (trees == before.trees) trees = base.trees;
    if (caveTemplate == before.cave) caveTemplate = base.cave;
    if (trunk == before.trunk) trunk = base.trunk;
    if (foliage == before.leaves) foliage = base.leaves;
    if (treeHeight == before.treeHeight) treeHeight = base.treeHeight;
    if (rainfall == before.rainfall) rainfall = base.rainfall;
    if (landShare == before.chance) landShare = null;
  }

  void preset(Foundation next) {
    surfaceState = {};
    final old = base;
    base = next;
    if (old != next) restoreHabitats();
    _defaults(old);
    low = next.low;
    high = next.high;
    surface = next.surface;
  }

  List<String> get errors => [
    if (habitats.any((id) => catalog?.regions[id]?.source != edition))
      'Choose regions from the current foundation’s dimension pack.'
    else
      for (final region in selectedHabitats)
        if (assignments.containsKey(region.key) &&
            !region.keys.any(assignments[region.key]!.contains))
          'Choose a land biome for ${region.name}.',
    if (biomes.keys.any((id) => id == 'starter' || !identifier.hasMatch(id)) ||
        regions.toSet().length != regions.length ||
        regions.any((id) => id == 'starter' || !identifier.hasMatch(id)))
      'Choose distinct, valid region and biome keys.',
    if (name.trim().length < 2) 'Use at least two characters for the name.',
    if (!identifier.hasMatch(key)) 'Use 1–64 lowercase letters, digits, underscores or hyphens for the identifier.',
    if (floor % 16 != 0 ||
        ceiling % 16 != 0 ||
        floor >= ceiling ||
        floor < -2032 ||
        ceiling > 2032 ||
        ceiling - floor > 2032)
      'Choose build limits in steps of 16 with a span of 16–2032.',
    if (sea < floor || sea >= ceiling) 'Sea level must be inside the world.',
    if (low > high || low + sea < floor || high + sea >= ceiling)
      'Keep terrain above the floor and below the ceiling.',
    if (sea < 0 || sea > 1024) 'Iris sea level must be between Y 0 and 1024.',
    if (base == Foundation.skylands &&
        (skyBottom < 0 ||
            skyTop < skyBottom ||
            skyTop + 24 >= ceiling ||
            skyBottom - 24 <= sea + high))
      'Leave room for islands above the terrain and below the ceiling.',
    if (landShare != null && (landShare! < 0 || landShare! > 1))
      'Land chance must be between 0 and 1.',
    if (caves && !caveTemplates.containsKey(caveTemplate))
      'Choose a cave template.',
    if (kit != null && !jigsawTemplates.contains(kit))
      'Choose a structure template.',
    if (scale <= 0) 'Terrain scale must be positive.',
    if (landmarks.any((id) => catalog?.landmarks.containsKey(id) != true))
      'Choose a landmark from the catalog.',
    if (hasStructures && (spacing <= 8 || spacing > 4096))
      'Use structure spacing between 9 and 4096 chunks.',
    if (scale > 512) 'Terrain scale must be at most 512.',
    if (footprint < 0 || footprint > 1) 'Use an island threshold from 0 to 1.',
    if (waterDensity < 0 || waterDensity > 1)
      'Use a water density from 0 to 1.',
    if (rainfall < 0) 'Rainfall cannot be negative.',
    if (branches < 1 || treeHeight < 2)
      'Use at least one branch and a trunk height of two or more.',
  ];

  /// A cache key for the live wizard. Imported bytes are immutable.
  Object get fingerprint => (
    base,
    name,
    key,
    author,
    description,
    floor,
    ceiling,
    sea,
    low,
    high,
    seed,
    scale,
    landShare,
    environment,
    surface,
    rock,
    fluid,
    surfaceState.toString(),
    rockState.toString(),
    regions.toString(),
    habitats.join(","),
    decorateHabitats,
    regionalSpawns,
    regionalLoot,
    excludedMinerals.join(','),
    excludedRooms.join(','),
    biomes.toString(),
    assignments.toString(),
    rainfall,
    waterDensity,
    rivers,
    caves,
    caveTemplate,
    trees,
    flowers,
    spawns,
    treeHeight,
    branches,
    trunk,
    foliage,
    model,
    jigsaw,
    kit,
    landmarks.join(","),
    spacing,
    skyBottom,
    skyTop,
    footprint,
  );
  Pack build() {
    if (errors.isNotEmpty) throw FormatException(errors.first);
    final files = <String, Uint8List>{};
    void add(String path, Json data) =>
        files['$path.json'] = encodeDocument(data);
    final flat = low == high;
    final gen = flat ? 'flat' : 'terrain';
    final starter = base == Foundation.blank;
    final land = ['starter', ...biomes.keys];
    final coast = base.hasCoast;
    final altGen = flat && biomes.values.any((b) => b.low != b.high);
    final regionKeys = ['starter', ...regions];
    final rooms = [
      for (final room in regionalRooms)
        if (!excludedRooms.contains(room['id'])) room,
    ];
    final deposits = [
      for (final group in mineralBands.entries)
        if (!excludedMinerals.contains(group.key)) ...group.value,
    ];
    add('dimensions/$key', {
      if (habitats.isNotEmpty) ...{
        'blockFallbacks': catalog!.fallbacks(edition),
        if (regionalLoot) 'loot': catalog!.loot(edition),
        if (rooms.isNotEmpty) 'subterrainFeatures': rooms,
        if (deposits.isNotEmpty) 'deposits': deposits,
      },
      'name': name.trim(),
      'version': 1,
      'regions': [
        ...regionKeys,
        for (final region in selectedHabitats) region.key,
      ],
      'logicalHeight': ceiling - floor,
      'dimensionHeight': {'min': floor, 'max': ceiling},
      if (!starter || sea != 63) 'fluidHeight': sea,
      if (environment != 'NORMAL') 'environment': environment,
      if (!starter || landShare != null) 'landChance': landShare ?? base.chance,
      if (base.roof) ...{
        'upperDimension': key,
        'upperDimensionGap': base == Foundation.cavernous ? 32 : 59,
        'upperDimensionCarving': caves,
        'dimensionOptions': {
          'skylight': 'FALSE',
          'ceiling': 'TRUE',
          'ambientLight': base == Foundation.cavernous ? .13 : .08,
        },
      },
      if (base == Foundation.sandbox &&
          habitats.isEmpty &&
          !flowers &&
          !trees &&
          biomes.isEmpty)
        'decorate': false,
      if (fluid != 'water') 'fluidPalette': palette(fluid),
      if (scale != 1) 'continentZoom': scale,
      if (rock != 'stone' || rockState.isNotEmpty)
        'rockPalette': palette(rock, rockState),
      if (rivers)
        'hydrology': {
          'enabled': true,
          'density': waterDensity,
          'climate': {'enabled': true},
          // Volcanic biomes route lava locally even in a water dimension.
          if (habitats.isNotEmpty)
            'fluids': [
              waterFluid('water', 'water'),
              waterFluid('lava', 'lava', 'crust'),
              waterFluid('crust', 'obsidian'),
            ],
        },
      if (caves) ...{
        'carvingEnabled': true,
        'caves': ['halls'],
      },
      if (spawns) 'entitySpawners': ['night'],
      if (landmarks.isNotEmpty || model != null && jigsaw)
        'structures': [
          if (landmarks.isNotEmpty)
            {
              'structures': landmarks.toList(),
              'placementId': 'wild-landmarks',
              'spacing': spacing,
              'separation': 8,
              'salt': 463075321,
              'anchor': 'SURFACE',
            },
          if (model != null && jigsaw)
            {
              'structures': ['landmark'],
              'placementId': 'landmark',
              'spacing': spacing,
              'separation': 8,
              'anchor': 'SURFACE',
            },
        ],
    });
    if (author.isNotEmpty || description.isNotEmpty) {
      files['README.txt'] = Uint8List.fromList(
        utf8.encode('$name\n$author\n\n$description\n'),
      );
    }
    for (final (i, region) in regionKeys.indexed) {
      add('regions/$region', {
        'name': region == 'starter' ? 'Starter' : region,
        'landBiomes': assigned(region, i, land),
        'seaBiomes': [coast ? 'coast/sea' : 'starter'],
        'shoreBiomes': [coast ? 'coast/shore' : 'starter'],
        if (coast) 'shoreMinimumWidth': base == Foundation.tropical ? 6 : 3,
        if (rivers)
          'hydrologyPolicy': {'rainfall': rainfall, 'pondDensity': rainfall},
      });
    }
    for (final entry in {'starter': base, ...biomes}.entries) {
      final primary = entry.key == 'starter', kind = entry.value;
      add('biomes/${entry.key}', {
        'name': primary ? (starter ? 'Starter Plains' : base.title) : entry.key,
        ...kind.biomeFeatures,
        'layers': kind.strata(
          primary ? surface : kind.surface,
          primary ? surfaceState : {},
        ),
        if (primary && base == Foundation.skylands)
          'floatingChildBiomes': [floating],
        'generators': [
          {
            'generator': !primary && altGen && kind.low != kind.high
                ? 'terrain'
                : gen,
            'min': primary ? low : kind.low,
            'max': primary ? high : kind.high,
          },
        ],
        'derivative': 'minecraft:${kind.derivative}',
        'vanillaDerivative': 'minecraft:${kind.derivative}',
        if (trees)
          'proceduralObjects': {
            'recipes': [
              {
                'place': ['procedural/trees/canopy'],
                'chance': .4,
                'density': 2,
              },
            ],
          },
        if (flowers || kind.decorations.isNotEmpty)
          'decorators': [
            ...kind.decorations,
            if (flowers) {'chance': .15, ...palette('poppy')},
          ],
        if (model != null && !jigsaw)
          'objects': [
            {
              'place': ['landmark'],
              'chance': .03,
              'density': 1,
            },
          ],
      });
    }
    if (coast) {
      add('biomes/coast/sea', seaBiome(gen));
      add('biomes/coast/shore', shoreBiome(gen));
    }
    if (altGen) {
      add('generators/terrain', {
        'seed': seed + 1,
        'composite': [
          {
            'seed': seed + 1,
            'style': {'style': 'SIMPLEX'},
          },
        ],
      });
    }
    add('generators/$gen', {
      'interpolator': {
        'function': flat ? 'NONE' : 'BILINEAR_STARCAST_9',
        'horizontalScale': flat ? 1 : 12,
      },
      'seed': seed,
      'composite': !flat && base.noise != null
          ? [
              for (final (i, c) in noiseTemplates[base.noise]!.indexed)
                {...c, 'seed': seed + i},
            ]
          : [
              {
                'seed': seed,
                'style': {
                  'style': flat ? 'FLAT' : 'SIMPLEX',
                  if (!flat) 'zoom': scale,
                },
              },
            ],
    });
    if (caves) {
      add('caves/halls', caveTemplates[caveTemplate]!);
    }
    if (trees) add('procedural/trees/canopy', tree());
    if (spawns) {
      add('loot/drops', {
        'name': 'Night drops',
        'minPicked': 1,
        'maxPicked': 1,
        'maxTries': 4,
        'loot': [
          {'type': 'iron_nugget', 'rarity': 1, 'minAmount': 1, 'maxAmount': 3},
        ],
      });
      add('entities/stalker', {
        'type': 'minecraft:zombie',
        'surface': 'LAND',
        'loot': {
          'tables': ['drops'],
        },
      });
      add('spawners/night', {
        'group': 'NORMAL',
        'maxEntitiesPerChunk': 3,
        'timeBlock': {'startHour': 20, 'endHour': 5},
        'spawns': [
          {'entity': 'stalker', 'rarity': 1, 'minSpawns': 1, 'maxSpawns': 2},
        ],
      });
    }
    if (model != null) {
      files['objects/landmark.iob'] = model!;
      if (jigsaw) {
        add('jigsaw-pieces/landmark', {'object': 'landmark', 'connectors': []});
        add('jigsaw-pools/landmark', {
          'pieces': [
            {'piece': 'landmark', 'weight': 1, 'chance': 1},
          ],
        });
        add('structures/landmark', {
          'startPool': 'landmark',
          'maxDepth': 1,
          'maxSizeChunks': 8,
        });
      }
    }
    catalog?.include(
      files,
      habitats,
      caves: caves,
      decoration: decorateHabitats,
      population: regionalSpawns,
      loot: regionalLoot,
      extraBiomes: [
        for (final room in rooms)
          if (room['childBiome'] != null) room['childBiome'] as String,
      ],
      assignments: assignments,
      rivers: rivers,
      floating: base == Foundation.skylands ? floating : null,
    );
    catalog?.addLandmarks(files, landmarks);
    final result = Pack(key, files);
    if (kit == null) return result;
    final identity = [
      'dungeon',
      'tunnels',
      'settlement',
    ][jigsawTemplates.indexOf(kit!)];
    return result
        .insertKit(identity, kit!)
        .placeKit(
          identity,
          result.dimension,
          spacing: spacing,
          underground: kit != jigsawTemplates.last,
        );
  }

  Json tree() => {
    'seed': seed,
    'variants': 6,
    'rootRole': 'wood',
    'canopyRole': 'crown',
    'rootExtension': 3,
    'materials': [
      {'role': 'wood', 'block': 'minecraft:$trunk'},
      {'role': 'crown', 'block': 'minecraft:$foliage'},
    ],
    'parts': [
      {
        'role': 'wood',
        'stem': {
          'length': [treeHeight, treeHeight + 2],
          'radius': 1,
          'taper': [
            [0, 1.3],
            [.4, .8],
            [1, .45],
          ],
          'lean': [2, 8],
        },
        'children': [
          {
            'branches': {
              'count': branches,
              'along': {'from': .5, 'to': .95},
              'azimuth': 'GOLDEN',
              'pitch': [15, 45],
              'part': {
                'stem': {
                  'length': [3, 5],
                },
                'children': [
                  {
                    'role': 'crown',
                    'mode': 'FILL',
                    'blob': {'radius': 2.4, 'height': 2, 'depth': 1.5},
                  },
                ],
              },
            },
          },
          {
            'role': 'crown',
            'mode': 'FILL',
            'blob': {'radius': 2.5},
          },
        ],
      },
    ],
  };

  static Json palette(String block, [Map<String, String> state = const {}]) => {
    'palette': [
      {'block': 'minecraft:$block', if (state.isNotEmpty) 'data': state},
    ],
  };
}
