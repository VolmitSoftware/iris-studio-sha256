import 'dart:collection';

import 'atlas.dart';
import 'schema.dart';

/// A literal path through the current JSON document. An absent list uses
/// its first slot. Existing lists keep every actual slot, including repeats.
class SettingPath {
  final List<dynamic> steps;
  final Json schema;
  final bool exists;
  final int firstMissing;
  final dynamic value;
  const SettingPath(
    this.steps,
    this.schema,
    this.exists,
    this.firstMissing,
    this.value,
  );

  String get key => '${steps.last}';
  String get label => steps.map((s) => s is int ? '#${s + 1}' : s).join(' › ');
  bool get buildsParents => firstMissing < steps.length - 1;
  static String _flat(String query) =>
      query.toLowerCase().replaceAll(RegExp(r'[\s._/\-›]+'), '');

  int score(String text) {
    final q = _flat(text);
    final name = _flat(key);
    if (name == q) return 0;
    if (name.startsWith(q)) return 1;
    if (name.contains(q)) return 2;
    if (_flat(label).contains(q)) return 3;
    if (exists &&
        value is! Map &&
        value is! List &&
        '$value'.toLowerCase().contains(text.toLowerCase())) {
      return 4;
    }
    return Schemas.description(schema)
            .toLowerCase()
            .contains(text.toLowerCase())
        ? 5
        : -1;
  }

  static List<SettingPath> search(
    List<SettingPath> all,
    String query, {
    bool setOnly = false,
  }) {
    final buckets = List.generate(6, (i) => <SettingPath>[]);
    for (final path in all) {
      if (setOnly && !path.exists) continue;
      final i = query.isEmpty ? 0 : path.score(query);
      if (i >= 0) buckets[i].add(path);
    }
    return buckets.expand((b) => b).toList();
  }

  /// Browse existing values without a depth limit. For omitted branches, a
  /// shared (or recursive) definition needs only one shortest route in each
  /// top-level group. Opening a subobject makes that object the search root.
  static List<SettingPath> discover(
    Schemas schemas,
    String type,
    dynamic document, {
    List<dynamic> from = const [],
  }) {
    final queue =
        Queue<({List<dynamic> path, Json raw, dynamic value, int missing})>();
    final paths = <SettingPath>[];
    final definitions = <String>{};
    dynamic start = document;
    for (final step in from) {
      start = start[step];
    }
    queue.add((
      path: from,
      raw: schemas.at(type, document, from),
      value: start,
      missing: -1,
    ));
    while (queue.isNotEmpty) {
      final node = queue.removeFirst();
      final schema = node.missing < 0
          ? schemas.resolve(type, node.raw, node.value)
          : schemas.choices(type, node.raw).first;
      final label = schema['x-definition'];
      if (node.missing >= 0 &&
          label != null &&
          !definitions.add('${node.path[from.length]}/$label')) {
        continue;
      }
      final available = schema['properties'] as Json? ?? {};
      final v = node.value;
      final list = v is List || node.missing >= 0 && schema['type'] == 'array';
      final children = <dynamic>[
        if (list && v is List)
          for (int i = 0; i < v.length; i++) i,
        if (list && (v is! List || v.isEmpty) && schema['items'] != null) 0,
        if (!list && v is Map) ...v.keys,
        if (!list)
          for (final key in available.keys)
            if (v is! Map || !v.containsKey(key)) key,
      ];
      for (final step in children) {
        final path = [...node.path, step];
        final child = schemas.property(schema, step);
        final has =
            v is Map && v.containsKey(step) ||
            v is List && step is int && step < v.length;
        final first = node.missing >= 0
            ? node.missing
            : has
            ? -1
            : node.path.length;
        final value = has ? v[step] : null;
        final resolved = has
            ? schemas.resolve(type, child, value)
            : schemas.choices(type, child).first;
        if (step is String || has && value is! Map && value is! List) {
          paths.add(
            SettingPath(
              path,
              resolved,
              has,
              first < 0 ? path.length : first,
              value,
            ),
          );
        }
        if (value is Map ||
            value is List ||
            !has &&
                (resolved['type'] == 'object' || resolved['type'] == 'array')) {
          queue.add((path: path, raw: child, value: value, missing: first));
        }
      }
    }
    return paths;
  }

  /// Create the necessary ancestors without converting an existing reference
  /// or replacing a sibling. Each missing container uses the Iris schema.
  dynamic create(
    Schemas schemas,
    String type,
    dynamic document,
    String? Function(String) reference,
  ) {
    final root = Schemas.copy(document);
    dynamic owner = root;
    Json raw = schemas.root(type);
    for (final step in steps) {
      final parent = schemas.resolve(type, raw, owner);
      raw = schemas.property(parent, step);
      if (owner is List && step is int && step == owner.length) {
        owner.add(schemas.initial(type, raw, reference: reference));
      } else if (owner is Json && !owner.containsKey(step)) {
        owner[step] = schemas.initial(type, raw, reference: reference);
      } else if (owner is! Json && owner is! List) {
        throw const FormatException(
          'This path crosses a value or reference. Open that value first.',
        );
      }
      owner = owner[step];
    }
    return root;
  }
}

/// Resolve a UI trail after undo, a move or a change of value format.
List<dynamic> validTrail(dynamic document, Iterable<dynamic> trail) {
  final valid = <dynamic>[];
  dynamic current = document;
  for (final key in trail) {
    if (!(current is Map && current.containsKey(key) ||
        current is List && key is int && key >= 0 && key < current.length)) {
      break;
    }
    current = current[key];
    if (current is! Map && current is! List) break;
    valid.add(key);
  }
  return valid;
}
