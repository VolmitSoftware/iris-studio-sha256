import 'atlas.dart';
import 'components.dart';
import 'pack.dart';

enum PopulationPreset {
  pasture('Grazing sheep', 'sheep', 'NORMAL', 'ANIMAL', 'white_wool', 6, 18, 4),
  forest(
    'Woodland foxes',
    'fox',
    'NORMAL',
    'ANIMAL',
    'sweet_berries',
    18,
    6,
    2,
  ),
  patrol('Night patrol', 'skeleton', 'NORMAL', 'LAND', 'arrow', 20, 5, 2),
  cave('Cave spiders', 'cave_spider', 'CAVE', 'LAND', 'string', 0, 0, 3),
  school('School of fish', 'cod', 'UNDERWATER', 'WATER', 'cod', 0, 0, 5);

  final String title, mob, group, surface, item;
  final int start, end, amount;
  const PopulationPreset(
    this.title,
    this.mob,
    this.group,
    this.surface,
    this.item,
    this.start,
    this.end,
    this.amount,
  );
}

class Population {
  String key = '',
      owner,
      entity = '',
      item = '',
      name = '',
      group = '',
      surface = '';
  bool replaceDrops = false, initial = false, marker = false;
  int start = 0, end = 0, amount = 1;
  Population(this.owner) {
    preset(PopulationPreset.pasture);
  }
  void preset(PopulationPreset p) {
    entity = 'minecraft:${p.mob}';
    group = p.group;
    surface = p.surface;
    item = 'minecraft:${p.item}';
    start = p.start;
    end = p.end;
    amount = p.amount;
  }

  Map<String, Json> get documents => {
    'spawners/$key.json': {
      'group': group,
      'maxEntitiesPerChunk': amount,
      if (!initial && start != end)
        'timeBlock': {'startHour': start, 'endHour': end},
      initial ? 'initialSpawns' : 'spawns': [
        {'entity': key, 'rarity': 1, 'minSpawns': 1, 'maxSpawns': amount},
      ],
    },
    'entities/$key.json': {
      'type': entity,
      'surface': surface,
      if (name.trim().isNotEmpty) 'customName': name.trim(),
      if (replaceDrops)
        'loot': {
          'tables': [key],
        },
    },
    if (replaceDrops)
      'loot/$key.json': {
        'name': '$key drops',
        'minPicked': 1,
        'maxPicked': 1,
        'maxTries': 4,
        'loot': [
          {'type': item, 'rarity': 1, 'minAmount': 1, 'maxAmount': 3},
        ],
      },
    if (marker)
      'markers/$key.json': {
        'spawners': [key],
        'removeOnChange': true,
        'emptyAbove': true,
      },
  };

  String? error(Pack pack) {
    if (!key.split('/').every(identifier.hasMatch)) {
      return 'Use lowercase words, digits, hyphens or underscores. Separate folders with /.';
    }
    if (marker && ['cave_floor', 'cave_ceiling'].contains(key)) {
      return 'This key is reserved for cave markers.';
    }
    for (final file in documents.keys) {
      if (pack.files.containsKey(file)) {
        return '$file already exists. Choose a different key.';
      }
    }
    if (!marker &&
        (!pack.files.containsKey(owner) ||
            ![
              'dimensions',
              'regions',
              'biomes',
            ].contains(owner.split('/').first))) {
      return 'Select a dimension, region or biome.';
    }
    if (entity.isEmpty || replaceDrops && item.isEmpty || amount < 1) {
      return 'Choose an entity, group size and drop item.';
    }
    return null;
  }

  Pack build(Pack pack) {
    final problem = error(pack);
    if (problem != null) throw FormatException(problem);
    final result = Pack(pack.key, {
      ...pack.files,
      for (final e in documents.entries) e.key: encodeDocument(e.value),
    });
    return marker ? result : result.attach(owner, 'spawners/$key.json');
  }
}

bool activeHour(num start, num end, num hour) {
  if (start == end) return start != -1;
  return start > end
      ? hour >= start || hour <= end
      : hour >= start && hour <= end;
}

extension MarkerPlacement on Pack {
  Pack tagPlacement(String owner, int position, String marker, Json block) {
    if (!files.containsKey('markers/$marker.json') ||
        marker == 'cave_floor' ||
        marker == 'cave_ceiling') {
      throw const FormatException('Choose an existing non-reserved marker.');
    }
    final root = read(owner);
    final placements = root['objects'];
    if (placements is! List ||
        position < 0 ||
        position >= placements.length ||
        placements[position] is! Json) {
      throw const FormatException('Choose an inline object placement.');
    }
    final entries = placements[position].putIfAbsent(
      'markers',
      () => <dynamic>[],
    );
    if (entries is! List) {
      throw const FormatException('Expected a marker list.');
    }
    entries.add({
      'mark': [block],
      'marker': marker,
      'maximumMarkers': 1,
    });
    return write(owner, root);
  }
}

Iterable<String> populationErrors(String type, Json doc) sync* {
  String? bounds(Json data, String a, String b, num min, num max) {
    final low = data[a] ?? min, high = data[b] ?? max;
    if (low is num && high is num && low > high) return '$a exceeds $b';
    return null;
  }

  if (type == 'loot') {
    final issue = bounds(doc, 'minPicked', 'maxPicked', 1, 5);
    if (issue != null) yield issue;
  }
  final light = doc['allowedLightLevels'];
  if (type == 'spawners' && light is Json) {
    final issue = bounds(light, 'min', 'max', 0, 15);
    if (issue != null) yield 'Light range   $issue';
  }
  for (final key in type == 'loot' ? ['loot'] : ['spawns', 'initialSpawns']) {
    final rows = doc[key];
    if (rows is! List) continue;
    for (final (i, row) in rows.indexed) {
      if (row is! Json) continue;
      final issue = type == 'loot'
          ? bounds(row, 'minAmount', 'maxAmount', 1, 1)
          : bounds(row, 'minSpawns', 'maxSpawns', 1, 1);
      if (issue != null) yield '$key #${i + 1}   $issue';
    }
  }
}
