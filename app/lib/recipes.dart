import 'dart:math' as math;

import 'atlas.dart';
import 'creation.dart';
import 'materials.dart';
import 'pack.dart';
import 'preview.dart';
import 'schema.dart';

part 'growth.dart';

const partKinds = ['stem', 'blob', 'branches', 'cluster'];
const curveShapes = <String, Map<String, num>>{
  'linear': {},
  'smooth': {},
  'power': {'exponent': 2},
  'sigmoid': {'mid': .5, 'steepness': 10},
  'bell': {'mid': .5, 'width': .15},
  'periodic': {'periods': 4, 'sharpness': 8},
  'sine': {'periods': 1},
};

/// Preview a constant, roll a range once, or interpolate the procedural curve.
/// Named functions follow Iris ProceduralValue.CurveShape.
double recipeValue(
  dynamic value,
  double position, {
  num fallback = 0,
  math.Random? random,
}) {
  double scalar(dynamic n, num defaultValue) =>
      (n is num && n.isFinite ? n : defaultValue).toDouble();
  final t = position.clamp(0.0, 1.0);
  if (value is num) return scalar(value, fallback);
  if (value is Json && value['shape'] is String) {
    double p(String key, num base) => scalar(value[key], base);
    final from = p('from', 0), to = p('to', 1);
    final f = switch ((value['shape'] as String).toLowerCase()) {
      'smooth' => t * t * (3 - 2 * t),
      'power' => math.pow(t, p('exponent', 2)),
      'sigmoid' => 1 / (1 + math.exp(-p('steepness', 10) * (t - p('mid', .5)))),
      'bell' => math.exp(
        -.5 * math.pow((t - p('mid', .5)) / math.max(1e-6, p('width', .15)), 2),
      ),
      'periodic' => math.pow(
        math.max(0.0, math.sin(2 * math.pi * t * p('periods', 4))),
        p('sharpness', 8),
      ),
      'sine' => .5 + .5 * math.sin(2 * math.pi * t * p('periods', 1)),
      _ => t,
    };
    return scalar(from + (to - from) * f, fallback);
  }
  if (value is Json && value.containsKey('min') && value.containsKey('max')) {
    value = [value['min'], value['max']];
  }
  if (value is List && value.isNotEmpty) {
    if (value.length == 2 && value.first is num && value.last is num) {
      final a = scalar(value.first, fallback), b = scalar(value.last, fallback);
      return a + (b - a) * (random?.nextDouble() ?? .5);
    }
    final points =
        value
            .whereType<List>()
            .where((e) => e.length == 2 && e.first is num && e.last is num)
            .toList()
          ..sort((a, b) => (a.first as num).compareTo(b.first as num));
    if (points.isNotEmpty) {
      if (t <= points.first.first) return scalar(points.first.last, fallback);
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        if (t <= b.first && a.first != b.first) {
          return scalar(
            a.last + (b.last - a.last) * ((t - a.first) / (b.first - a.first)),
            fallback,
          );
        }
      }
      return scalar(points.last.last, fallback);
    }
  }
  return fallback.toDouble();
}

class RecipePart {
  final Json data;
  final List<dynamic> trail;
  final RecipePart? parent;
  final int depth;
  RecipePart(this.data, this.trail, this.parent, this.depth);
  String get key => trail.join('.');
  String get kind =>
      partKinds.firstWhere(data.containsKey, orElse: () => 'unknown');
  Json get shape => data[kind] is Json ? data[kind] as Json : {};
  bool get isCopy => trail.last == 'part';
  String get title =>
      '${isCopy ? "Copy" : (trail.last as int) + 1}  $kind${data["role"] == null ? "" : " · ${data["role"]}"}';
  bool contains(RecipePart? other) =>
      other != null && (other.key == key || other.key.startsWith('$key.'));
}

/// Mutate a decoded document without rebuilding it from a reduced view model.
/// Unrecognized properties on edited subtrees survive moves and templates.
class Recipe {
  final Json doc;
  final nodes = <RecipePart>[];
  final issues = <String>[];
  final roles = <String>{};
  static const mutableKeys = [
    'length',
    'radius',
    'height',
    'depth',
    'count',
    'pitch',
    'lean',
    'bend',
    'sway',
    'droop',
    'taper',
    'density',
    'at',
    'offset',
  ];
  Recipe(this.doc) {
    for (final item in materials) {
      if (item is! Json ||
          item['role'] is! String ||
          (item['role'] as String).trim().isEmpty ||
          !roles.add(item['role'])) {
        issues.add('Each material needs a unique role.');
      }
    }
    if (roles.isEmpty) issues.add('Add at least one material.');
    for (final key in ['rootRole', 'canopyRole']) {
      if (doc[key] != null && !roles.contains(doc[key])) {
        issues.add('Unknown $key · ${doc[key]}');
      }
    }
    if (doc['variants'] != null &&
        (doc['variants'] is! int ||
            doc['variants'] < 1 ||
            doc['variants'] > 64)) {
      issues.add('Choose 1 to 64 variants.');
    }
    _list(doc['parts'], ['parts'], null, 0);
    if (nodes.isEmpty) issues.add('Add at least one root part.');
  }
  List get materials =>
      doc['materials'] is List ? doc['materials'] as List : const [];
  void _list(dynamic list, List<dynamic> trail, RecipePart? parent, int depth) {
    if (list is! List) return;
    for (final (i, child) in list.indexed) {
      _visit(child, [...trail, i], parent, depth);
    }
  }

  void _visit(
    dynamic child,
    List<dynamic> trail,
    RecipePart? parent,
    int depth,
  ) {
    if (child is! Json || depth > 24) {
      issues.add(
        '${trail.join(".")} · invalid part or nesting beyond 24 levels',
      );
      return;
    }
    final part = RecipePart(child, trail, parent, depth);
    nodes.add(part);
    if (child['role'] != null && !roles.contains(child['role'])) {
      issues.add('${part.key} · unknown role ${child["role"]}');
    }
    if (partKinds.where(child.containsKey).length != 1 ||
        child[part.kind] is! Json) {
      issues.add('${part.key} · set exactly one shape.');
    }
    if (['cluster', 'branches'].contains(part.kind)) {
      _visit(
        part.shape['part'],
        [...trail, part.kind, 'part'],
        part,
        depth + 1,
      );
    }
    _list(child['children'], [...trail, 'children'], part, depth + 1);
  }

  RecipePart byKey(String key) => nodes.firstWhere(
    (node) => node.key == key,
    orElse: () => throw StateError('The selected part has changed.'),
  );
  static Json newPart(String kind) => switch (kind) {
    'stem' => {
      'stem': {'length': 5, 'radius': .5},
    },
    'blob' => {
      'blob': {'radius': 2},
    },
    'branches' => {
      'branches': {
        'count': 4,
        'pitch': 25,
        'along': {'from': .45, 'to': 1},
        'azimuth': 'GOLDEN',
        'part': newPart('stem'),
      },
    },
    'cluster' => {
      'cluster': {'count': 4, 'radius': 3, 'part': newPart('blob')},
    },
    _ => throw const FormatException('Unknown shape'),
  };

  String append(RecipePart? parent, Json data) {
    final owner = parent?.data ?? doc;
    final name = parent == null ? 'parts' : 'children';
    final list = owner.putIfAbsent(name, () => <dynamic>[]) as List;
    list.add(data);
    return Recipe(doc).nodes
        .firstWhere((node) => identical(node.data, data))
        .key;
  }

  void remove(RecipePart part) {
    if (part.isCopy) throw StateError('A group needs its copy.');
    final owner = part.parent?.data ?? doc;
    final key = part.parent == null ? 'parts' : 'children';
    final list = owner[key] as List;
    if (list.length <= 1 && part.parent == null) {
      throw StateError('Keep one root part.');
    }
    list.removeAt(part.trail.last as int);
    if (list.isEmpty) owner.remove(key);
  }

  String move(RecipePart part, RecipePart? parent) {
    if (part.contains(parent)) {
      throw StateError('A part cannot contain itself.');
    }
    remove(part);
    return append(parent, part.data);
  }

  String duplicate(RecipePart part) =>
      append(part.parent, Schemas.copy(part.data));

  static void _replaceRoles(dynamic node, Map<String, String> names) {
    if (node is List) {
      for (final value in node) {
        _replaceRoles(value, names);
      }
    }
    if (node is! Json) return;
    for (final key in ['role', 'rootRole', 'canopyRole']) {
      if (names.containsKey(node[key])) node[key] = names[node[key]];
    }
    if (node['on'] is List) {
      node['on'] = [for (final role in node['on']) names[role] ?? role];
    }
    for (final value in node.values) {
      _replaceRoles(value, names);
    }
  }

  void renameRole(String from, String to) {
    if (to.trim().isEmpty || roles.contains(to)) {
      throw StateError('Use a unique role name.');
    }
    _replaceRoles(doc, {from: to});
  }

  Json template(RecipePart part) => {
    'materials': Schemas.copy(materials),
    'parts': [Schemas.copy(part.data)],
  };
  String graft(RecipePart? parent, Json template) {
    final incoming = Recipe(Schemas.copy(template));
    if (incoming.issues.isNotEmpty) {
      throw FormatException(incoming.issues.first);
    }
    final names = <String, String>{};
    for (final Json material in incoming.materials) {
      final original = material['role'] as String;
      var name = original;
      if (roles.contains(name)) {
        final current = materials.firstWhere((m) => m['role'] == name);
        if (_sameMaterial(current, material)) continue;
        var suffix = 2;
        while (roles.contains('$original-$suffix') ||
            incoming.roles.contains('$original-$suffix')) {
          suffix++;
        }
        name = '$original-$suffix';
        names[original] = name;
        material['role'] = name;
      }
      (doc.putIfAbsent('materials', () => []) as List).add(material);
      roles.add(name);
    }
    _replaceRoles(incoming.doc['parts'], names);
    String last = '';
    for (final Json data in incoming.doc['parts']) {
      last = append(parent, data);
    }
    return last;
  }

  static bool _sameMaterial(Json a, Json b) => a.toString() == b.toString();

  /// Stable mutations leave identities, role bindings and curve times intact.
  /// Locks apply to every occurrence of the selected parameter.
  void vary(int seed, Set<String> locked, {double strength = .2}) {
    final rng = math.Random(seed);
    dynamic scale(dynamic v, double factor, String key) {
      if (v is num) {
        final n = v * factor;
        if (key == 'count') return n.round().clamp(1, 128);
        if (key == 'density' || key == 'at') return n.clamp(0.0, 1.0);
        return double.parse(n.toStringAsFixed(3));
      }
      if (v is List) {
        return [
          for (final p in v)
            if (p is List && p.length == 2)
              [p[0], scale(p[1], factor, key)]
            else
              scale(p, factor, key),
        ];
      }
      if (v is Json) {
        for (final name in ['min', 'max', 'from', 'to', 'x', 'y', 'z']) {
          if (v.containsKey(name)) v[name] = scale(v[name], factor, key);
        }
      }
      return v;
    }

    for (final part in nodes) {
      for (final data in [part.data, part.shape]) {
        for (final name in mutableKeys) {
          if (!data.containsKey(name) ||
              name == 'depth' && part.kind == 'branches') {
            continue;
          }
          final ratio = 1 + strength * (2 * rng.nextDouble() - 1);
          if (!locked.contains(name)) {
            data[name] = scale(data[name], ratio, name);
          }
        }
      }
    }
  }
}

const recipeTemplates = [
  'Branching oak',
  'Tall spruce',
  'Willow',
  'Palm',
  'Mangrove',
  'Jungle giant',
  'Bush',
  'Boulder',
  'Crystal fan',
  'Stalactite',
  'Stone arch',
  'Basalt spires',
  'Giant mushroom',
];
Json recipeTemplate(String name) {
  final draft = Creation(Foundation.overworld);
  if (name == 'Tall spruce') {
    draft.trunk = 'spruce_log';
    draft.foliage = 'spruce_leaves';
    draft.treeHeight = 14;
    draft.branches = 9;
  }
  if (name == 'Willow') {
    draft.trunk = 'dark_oak_log';
    draft.treeHeight = 10;
    draft.branches = 7;
  }
  if (name == 'Mangrove') {
    draft.trunk = 'mangrove_log';
    draft.foliage = 'mangrove_leaves';
    draft.branches = 8;
  }
  if (name == 'Palm' || name == 'Jungle giant') {
    draft.trunk = 'jungle_log';
    draft.foliage = 'jungle_leaves';
    draft.treeHeight = name == 'Palm' ? 11 : 19;
  }
  final tree = Schemas.copy(draft.tree()) as Json;
  final trunk = tree['parts'][0] as Json;
  final branches = trunk['children'][0]['branches'] as Json;
  switch (name) {
    case 'Willow':
      branches['part']['stem']['droop'] = .6;
      tree['decorations'] = [
        {
          'on': ['crown'],
          'at': 'BOTTOM',
          'chance': .3,
          'block': 'minecraft:vine',
          'length': [2, 6],
        },
      ];
    case 'Palm':
      trunk['stem']['bend'] = [10, 24];
      branches['along'] = {'from': 1, 'to': 1};
      branches['part'] = {
        'role': 'crown',
        'stem': {
          'length': [4, 6],
          'droop': .45,
          'radius': .7,
        },
      };
      branches['pitch'] = 20;
    case 'Mangrove':
      trunk['children'].add({
        'role': 'wood',
        'branches': {
          'count': 6,
          'pitch': -45,
          'along': {'from': .2, 'to': .35},
          'part': {
            'stem': {'length': 5, 'radius': .5},
          },
        },
      });
    case 'Jungle giant':
      trunk['stem']['radius'] = 1.8;
      trunk['children'][1]['blob']['radius'] = 5;
    case 'Tall spruce':
      trunk['children'][1]['blob'] = {
        'radius': 4,
        'height': 3,
        'depth': 10,
        'profile': [
          [0, 1],
          [1, 0],
        ],
      };
  }
  Json single(String block, Json part) => {
    'seed': 310,
    'variants': 6,
    'materials': [
      {'role': 'main', 'block': 'minecraft:$block'},
    ],
    'parts': [
      {'role': 'main', ...part},
    ],
  };
  return switch (name) {
    'Bush' => single('azalea_leaves', {
      'blob': {
        'radius': [1.5, 3],
        'height': 2,
        'depth': 1,
        'roughness': .4,
      },
    }),
    'Boulder' => single('andesite', {
      'blob': {
        'radius': [2, 4],
        'height': 2,
        'roughness': .5,
        'stretchZ': .8,
      },
    }),
    'Crystal fan' => single('amethyst_block', {
      'cluster': {
        'count': 6,
        'radius': 2,
        'layout': 'GOLDEN',
        'tilt': [0, 50],
        'part': {
          'stem': {
            'section': 'HEX',
            'length': [4, 9],
            'radius': [.5, 1.2],
            'taper': [
              [0, 1],
              [.8, .95],
              [1, 0],
            ],
          },
        },
      },
    }),
    'Stalactite' => single('dripstone_block', {
      'stem': {
        'pitch': -90,
        'length': [4, 13],
        'radius': [1, 3],
        'taper': [
          [0, 1],
          [1, .05],
        ],
      },
    }),
    'Stone arch' => single('stone', {
      'stem': {
        'pitch': 90,
        'length': [16, 23],
        'radius': 1.5,
        'bend': 180,
        'roughness': .2,
      },
    }),
    'Basalt spires' => single('basalt', {
      'cluster': {
        'count': 7,
        'radius': 3,
        'layout': 'GOLDEN',
        'part': {
          'stem': {
            'length': [3, 10],
            'radius': 1.4,
            'section': 'HEX',
          },
        },
      },
    }),
    'Giant mushroom' => {
      'variants': 6,
      'materials': [
        {'role': 'main', 'block': 'minecraft:mushroom_stem'},
        {'role': 'cap', 'block': 'minecraft:red_mushroom_block'},
      ],
      'parts': [
        {
          'role': 'main',
          'stem': {
            'length': [5, 8],
          },
          'children': [
            {
              'role': 'cap',
              'blob': {
                'radius': 4,
                'height': 3,
                'depth': 0,
                'shell': 1,
                'open': true,
              },
            },
          ],
        },
      ],
    },
    _ => tree,
  };
}
