import 'dart:typed_data';

import 'atlas.dart';
import 'iob.dart';
import 'pack.dart';
import 'preview.dart';

const jigsawTemplates = [
  'Basic dungeon',
  'Branching tunnels',
  'Modular settlement',
];
const directions = [
  'NORTH_NEGATIVE_Z',
  'EAST_POSITIVE_X',
  'SOUTH_POSITIVE_Z',
  'WEST_NEGATIVE_X',
  'UP_POSITIVE_Y',
  'DOWN_NEGATIVE_Y',
];

Json facePosition(int width, int height, int depth, int face) => {
  'x': face == 1
      ? width - 1
      : face == 3
      ? 0
      : width ~/ 2,
  'y': face == 4
      ? height - 1
      : face == 5
      ? 0
      : height ~/ 2,
  'z': face == 0
      ? 0
      : face == 2
      ? depth - 1
      : depth ~/ 2,
};
Json jigsawSocket(
  int width,
  int height,
  int depth,
  int face,
  String pool, {
  String name = 'iris:door',
  String target = 'iris:door',
  String channel = '',
}) => {
  'position': facePosition(width, height, depth, face),
  'direction': directions[face],
  'top': directions[face < 4 ? 4 : 0],
  'pool': pool,
  'name': name,
  'targetName': target,
  'joint': 'ALIGNED',
  'channel': channel,
  'finalState': 'minecraft:air',
};

extension StructureKits on Pack {
  Pack insertKit(String id, String name, {String? parent}) {
    if (!jigsawTemplates.contains(name) ||
        !id.split('/').every(identifier.hasMatch)) {
      throw const FormatException(
        'Choose a template and a valid unused structure key.',
      );
    }
    final settlement = name == jigsawTemplates[2],
        tunnels = name == jigsawTemplates[1];
    final parts = <String, List<int>>{
      'start': settlement
          ? [0, 1, 2, 3]
          : tunnels
          ? [0, 1, 3]
          : [0, 2],
      'hall': [0, 2],
      'bend': [0, 1],
      if (settlement || tunnels) 'fork': [0, 1, 3],
      'end': [0],
    };
    final extras = <String, Uint8List>{};
    void add(String key, Json doc) => extras['$key.json'] = encodeDocument(doc);
    for (final entry in parts.entries) {
      final part = entry.key, exits = entry.value;
      final size = part == 'start'
          ? 11
          : part == 'end'
          ? 9
          : tunnels
          ? 5
          : 7;
      final model = _constructPiece(size, part, exits, settlement, tunnels);
      extras['objects/$id/$part.iob'] = model;
      add('jigsaw-pieces/$id/$part', {
        'object': '$id/$part',
        'displayName': switch (part) {
          'start' =>
            settlement
                ? 'Village square'
                : tunnels
                ? 'Shaft'
                : 'Entry hall',
          'end' =>
            settlement
                ? 'Cottage'
                : tunnels
                ? 'Ore face'
                : 'Vault',
          'hall' => settlement ? 'Lantern walk' : 'Passage',
          'bend' => 'Turn',
          _ => 'Junction',
        },
        'rotatable': true,
        'collidable': true,
        'connectors': [
          for (final exit in exits)
            {
              ...jigsawSocket(size, 7, size, exit, '$id/paths'),
              if (settlement) 'finalState': 'minecraft:structure_void',
            },
        ],
        if (part == 'end') 'rules': {'terminal': true},
      });
    }
    Json weighted(String part, int weight) => {
      'piece': '$id/$part',
      'weight': weight,
      'chance': 1,
    };
    add('jigsaw-pools/$id/start', {
      'pieces': [weighted('start', 1)],
    });
    add('jigsaw-pools/$id/paths', {
      'pieces': [
        weighted('hall', 4),
        weighted('bend', 2),
        if (parts.containsKey('fork')) weighted('fork', 3),
        weighted('end', 2),
      ],
      'fallback': '$id/caps',
    });
    add('jigsaw-pools/$id/caps', {
      'pieces': [weighted('end', 1)],
    });
    add('structures/$id', {
      'startPool': '$id/start',
      'maxDepth': settlement ? 4 : 3,
      'maxSizeChunks': 8,
      'cellSize': {'x': 15, 'y': 9, 'z': 15},
      'mode': 'SPATIAL_JIGSAW',
      'branchFailurePolicy': 'TERMINATE_BRANCH',
    });
    if (extras.keys.any(files.containsKey)) {
      throw const FormatException(
        'A kit file already exists. Use a different key.',
      );
    }
    final next = Pack(key, {...files, ...extras});
    if (parent == null) return next;
    return next.placeKit(id, parent, underground: !settlement);
  }

  Pack placeKit(
    String id,
    String host, {
    bool underground = false,
    int spacing = 32,
    int separation = 8,
  }) {
    if (!files.containsKey('structures/$id.json') ||
        !files.containsKey(host) ||
        !{'dimensions', 'regions', 'biomes'}.contains(host.split('/').first)) {
      throw const FormatException('Select a structure and a placement host.');
    }
    if (spacing <= separation || separation < 0) {
      throw const FormatException('Spacing must exceed separation.');
    }
    final owner = read(host), dim = read(dimension);
    final current = owner.putIfAbsent('structures', () => <dynamic>[]);
    if (current is! List) {
      throw const FormatException('Expected a structure list.');
    }
    final limits = dim['dimensionHeight'];
    final low = limits is Json && limits['min'] is num
        ? (limits['min'] as num).round()
        : -64;
    final high = limits is Json && limits['max'] is num
        ? (limits['max'] as num).round() - 1
        : 319;
    final sea = dim['fluidHeight'] is num
        ? (dim['fluidHeight'] as num).round()
        : 63;
    final label = id.replaceAll('/', '-');
    final used = {
      for (final entry in current.whereType<Json>()) entry['placementId'],
    };
    var identity = label;
    for (int i = 2; used.contains(identity); i++) {
      identity = '$label-$i';
    }
    current.add({
      'placementId': identity,
      'structures': [id],
      'spacing': spacing,
      'separation': separation,
      'anchor': underground ? 'HEIGHT_BAND' : 'SURFACE',
      if (underground) ...{
        'minHeight': (low + 10).clamp(low, high),
        'maxHeight': (sea - 16).clamp((low + 10).clamp(low, high), high),
      },
    });
    return write(host, owner);
  }
}

Uint8List _constructPiece(
  int size,
  String part,
  List<int> exits,
  bool village,
  bool tunnels,
) {
  final cells = <Voxel>[];
  final edge = size ~/ 2;
  final room = part == 'start' || part == 'end';
  final solid = tunnels ? 'deepslate_tiles' : 'stone_bricks';
  final timber = village ? 'oak_log' : 'stripped_spruce_log';
  for (int x = -edge; x <= edge; x++) {
    for (int z = -edge; z <= edge; z++) {
      final path =
          exits.contains(0) && x.abs() <= 1 && z <= 0 ||
          exits.contains(2) && x.abs() <= 1 && z >= 0 ||
          exits.contains(1) && z.abs() <= 1 && x >= 0 ||
          exits.contains(3) && z.abs() <= 1 && x <= 0;
      final rim = x.abs() == edge || z.abs() == edge;
      final corner = x.abs() == edge && z.abs() == edge;
      final near = x.abs() == edge - 1 && z.abs() == edge - 1;
      for (int y = 0; y < 7; y++) {
        String? block;
        if (village) {
          final hut = part == 'end';
          if (y == 0) {
            block = path
                ? 'dirt_path'
                : hut
                ? 'spruce_planks'
                : 'grass_block';
          }
          if (hut) {
            if (y >= 1 && y <= 4 && rim && !path) {
              block = corner
                  ? timber
                  : y == 2 && (z == 0 || x == 0)
                  ? 'glass'
                  : 'oak_planks';
            }
            if (y == 5 || y == 6 && !rim) block = 'dark_oak_planks';
            if (y == 1 && near) block = 'crafting_table';
            if (y == 4 && x == 0 && z == 0) block = 'lantern[hanging=true]';
          } else if (near && (part == 'start' || (x > 0 && z > 0))) {
            if (y >= 1 && y <= 3) block = 'oak_fence';
            if (y == 4) block = 'lantern';
          } else if (part == 'start' &&
              x.abs() <= 1 &&
              z.abs() <= 1 &&
              y == 1) {
            block = (x == 0 && z == 0) ? 'water' : 'mossy_cobblestone';
          } else if (y == 1 && !path && (x * 7 + z * 11) % 5 == 0) {
            block = 'poppy';
          }
        } else {
          if (y == 0) {
            block = (x * 7 + z * 3) % 8 == 0 ? 'cracked_stone_bricks' : solid;
          } else if (y == 6 || rim && (!path || y >= 5)) {
            block = corner
                ? timber
                : ((x + 3 * y - 2 * z) % 11 == 0
                      ? (tunnels ? 'deepslate_iron_ore' : 'mossy_stone_bricks')
                      : solid);
          } else if (near && y < 6) {
            block = room ? 'chiseled_stone_bricks' : timber;
          } else if (y == 5 && (z == 0 || x == 0)) {
            block = x == 0 && z == 0 ? 'sea_lantern' : timber;
          } else if (part == 'end' && y == 1 && z == 2 && x.abs() == 2) {
            block = tunnels ? 'raw_copper_block' : 'gold_block';
          } else {
            block = 'air';
          }
        }
        if (block != null) {
          cells.add((x: x, y: y - 3, z: z, block: 'minecraft:$block'));
        }
      }
    }
  }
  return encodeFixedObject(size, 7, size, cells);
}
