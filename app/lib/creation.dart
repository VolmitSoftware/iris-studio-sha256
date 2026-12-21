import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'pack.dart';

enum Foundation {
  blank('Blank', 'grass_block', 'plains', 96, 96),
  overworld('Rolling hills', 'grass_block', 'plains', 3, 32),
  desert('Desert', 'sand', 'desert', 4, 42),
  frozen('Frozen', 'snow_block', 'snowy_plains', 10, 78),
  volcanic('Volcanic', 'basalt', 'badlands', 8, 116),
  islands('Archipelago', 'sand', 'beach', -12, 27);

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
  Creation(this.base)
    : low = base.low,
      high = base.high,
      surface = base.surface;
  void preset(Foundation next) {
    surfaceState = {};
    base = next;
    low = next.low;
    high = next.high;
    surface = next.surface;
  }

  List<String> get errors => [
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
    if (scale <= 0) 'Terrain scale must be positive.',
    if (spacing <= 8) 'Structure spacing must exceed eight chunks.',
    if (branches < 1 || treeHeight < 2)
      'Use at least one branch and a trunk height of two or more.',
  ];

  Pack build() {
    if (errors.isNotEmpty) throw FormatException(errors.first);
    final files = <String, Uint8List>{};
    void add(String path, Json data) =>
        files['$path.json'] = encodeDocument(data);
    final flat = low == high;
    final gen = flat ? 'flat' : 'terrain';
    final starter = base == Foundation.blank;
    final land = ['starter', ...biomes.keys];
    final regionKeys = ['starter', ...regions];
    add('dimensions/$key', {
      'name': name.trim(),
      'version': 1,
      'regions': regionKeys,
      'logicalHeight': ceiling - floor,
      'dimensionHeight': {'min': floor, 'max': ceiling},
      if (!starter || sea != 63) 'fluidHeight': sea,
      if (environment != 'NORMAL') 'environment': environment,
      if (!starter) 'landChance': base == Foundation.islands ? 0.29 : .68,
      if (scale != 1) 'continentZoom': scale,
      if (rock != 'stone' || rockState.isNotEmpty)
        'rockPalette': palette(rock, rockState),
      if (rivers)
        'hydrology': {
          'enabled': true,
          'density': waterDensity,
          'climate': {'enabled': true},
        },
      if (caves) ...{
        'carvingEnabled': true,
        'caves': ['halls'],
      },
      if (spawns) 'entitySpawners': ['night'],
      if (model != null && jigsaw)
        'structures': [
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
        'landBiomes': i == 0 ? land : [land[i % land.length]],
        'seaBiomes': ['starter'],
        'shoreBiomes': ['starter'],
        if (rivers)
          'hydrologyPolicy': {'rainfall': rainfall, 'pondDensity': rainfall},
      });
    }
    for (final entry in {'starter': base, ...biomes}.entries) {
      final primary = entry.key == 'starter', kind = entry.value;
      add('biomes/${entry.key}', {
        'name': primary ? (starter ? 'Starter Plains' : base.title) : entry.key,
        'layers': [
          primary ? palette(surface, surfaceState) : palette(kind.surface),
        ],
        'generators': [
          {
            'generator': gen,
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
        if (flowers)
          'decorators': [
            {'chance': .15, ...palette('poppy')},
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
    add('generators/$gen', {
      'interpolator': {
        'function': flat ? 'NONE' : 'BILINEAR_STARCAST_9',
        'horizontalScale': flat ? 1 : 12,
      },
      'seed': seed,
      'composite': [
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
      add('caves/halls', {
        'depth': {'min': -48, 'max': 30},
        'surfaceClearance': 14,
        'cavern': {
          'size': 80,
          'height': 38,
          'coverage': .12,
          'pillars': {
            'spacing': 23,
            'thickness': {
              'min': 5,
              'max': 8,
              'style': {'style': 'SIMPLEX', 'zoom': 1.4},
            },
            'flare': 5,
          },
        },
      });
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
    return Pack(key, files);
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
