import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'pack.dart';
import 'materials.dart' show blockStates;
import 'population.dart';
import 'schema.dart';
import 'image_map.dart';
import 'water_config.dart';

/// Iris load keys omit the folder and extension. A procedural object or a
/// snippet keeps its prefix. The optional permutation suffix is not a file.
String extensionFor(String type) => switch (type) {
  'objects' => 'iob',
  'images' => 'png',
  _ => 'json',
};

String loadKey(String file) {
  final type = Schemas.forPath(file);
  final end = file.lastIndexOf('.');
  final prefix = type.startsWith('snippet/') || !file.contains('/')
      ? 0
      : type.length + 1;
  return file.substring(prefix, end <= prefix ? file.length : end);
}

String? targetPath(String type, String value) {
  if (value.trim().isEmpty || value.startsWith('#')) return null;
  final key = value.split('#').first;
  if (type.startsWith('snippet/')) {
    return snippetFile(type, key);
  }
  if (type == 'objects' && key.startsWith('procedural/')) return '$key.json';
  if (type == 'blocks') {
    final block = key.split('[').first;
    if (block.contains(':')) return null;
    return 'blocks/$block.json';
  }
  if (value.contains(':')) return null;
  return '$type/$key.${extensionFor(type)}';
}

String referenceKey(String type, String file) {
  final name = loadKey(file);
  return type == 'objects' && file.startsWith('procedural/')
      ? 'procedural/$name'
      : name;
}

class Link {
  final String from, to, type, key;
  final List<dynamic> trail;
  const Link(this.from, this.to, this.type, this.key, this.trail);

  void retarget(dynamic root, String newFile) {
    dynamic parent = root;
    for (final step in trail.take(trail.length - 1)) {
      parent = parent[step];
    }
    // A snippet always uses its load key, including when fixing a reference
    // that already has an erroneous .json suffix.
    if (type.startsWith('snippet/')) {
      parent[trail.last] = referenceKey(type, newFile);
      return;
    }
    final extra = key.contains('#')
        ? key.substring(key.indexOf('#'))
        : key.endsWith('.json')
        ? '.json'
        : key.contains('[')
        ? key.substring(key.indexOf('['))
        : '';
    parent[trail.last] = '${referenceKey(type, newFile)}$extra';
  }
}

typedef SettingLocation = ({String file, List<dynamic> trail});

class ResourceFacts {
  Json? waterPolicy;
  Set<String>? fillingFluids;
  final locations = <String, SettingLocation>{};
  final links = <Link>[];
  final issues = <String>[];
  final observations = <String>[];
  final compatibility = <String>[];
  final blocks = <String>{};
  final unrecognized = <String>{};
}

/// Keeps the index incremental even for a pack containing thousands of files.
/// An edit assigns new bytes to the changed document alone.
class PackInspector {
  final Schemas schemas;
  final _facts = Expando<Map<String, ResourceFacts>>();
  Pack? _last;
  ResourceIndex? _index;
  PackInspector(this.schemas);

  ResourceIndex index(Pack pack) {
    if (!identical(pack, _last)) {
      _index = ResourceIndex(pack, this);
      _last = pack;
    }
    return _index!;
  }

  ResourceFacts inspect(String path, Uint8List bytes) {
    final cached = _facts[bytes] ??= {};
    if (cached.containsKey(path)) return cached[path]!;
    final facts = ResourceFacts();
    final type = Schemas.forPath(path);
    final schema = schemas.root(type);
    final trace = <dynamic>[];
    String location() => '$path  /  ${trace.join(" › ")}';
    void scan(dynamic value, Json raw) {
      if (raw.isEmpty) {
        if (value is Map) {
          for (final entry in value.entries) {
            trace.add(entry.key);
            scan(entry.value, const {});
            trace.removeLast();
          }
        } else if (value is List) {
          for (final (i, item) in value.indexed) {
            trace.add(i);
            scan(item, const {});
            trace.removeLast();
          }
        }
        return;
      }
      final node = schemas.resolve(type, raw, value);
      final target = node['x-target'] as String?;
      // PackDimensionValidator rejects intermediate sampling intervals,
      // even when they fall inside the numeric range.
      if (type == 'dimensions' &&
          trace.length == 1 &&
          const {
            'terrainSamplingStep',
            'biomeBoundsSamplingStep',
            'caveDensitySamplingStep',
          }.contains(trace.first) &&
          node['enum'] is List) {
        final options = node['enum'] as List;
        if (!options.contains(value)) {
          final issue = '${location()} must be one of ${options.join(", ")}';
          facts.issues.add(issue);
          facts.locations[issue] = (file: path, trail: List.of(trace));
          return;
        }
      }
      if (value is Json) {
        final block = value['block'], catalog = schemas.registry['blocks'];
        if (block is String &&
            catalog is Json &&
            block.startsWith('minecraft:')) {
          void warn(String text, List<dynamic> steps) {
            final detail = '${location()}   $text';
            facts.compatibility.add(detail);
            facts.locations[detail] = (file: path, trail: [...trace, ...steps]);
          }

          final id = block.split('[').first.substring(10);
          final states = catalog[id];
          if (states is! Json) {
            warn('$block is outside the block catalog', ['block']);
          } else {
            final data = value['data'];
            final properties = blockStates(block, data);
            for (final e in properties.entries) {
              final valid = states[e.key];
              if (valid is! List || !valid.contains(e.value)) {
                warn(
                  '$id has no listed state ${e.key}=${e.value}',
                  data is Json && data.containsKey(e.key)
                      ? ['data', e.key]
                      : ['block'],
                );
              }
            }
          }
        }
        for (final entry in value.entries) {
          trace.add(entry.key);
          final child = schemas.property(node, entry.key);
          if (child.isEmpty &&
              node['properties'] != null &&
              entry.key != r'$schema') {
            facts.unrecognized.add(
              '${node["x-definition"]?.split("-").last}/${entry.key}',
            );
          }
          scan(entry.value, child);
          trace.removeLast();
        }
      } else if (value is List) {
        final item = schemas.property(node, 0);
        for (final (i, entry) in value.indexed) {
          trace.add(i);
          scan(entry, item);
          trace.removeLast();
        }
      } else if (value is String) {
        if (node['x-block'] == true) {
          facts.blocks.add(value);
          final file = targetPath('blocks', value);
          if (file != null && trace.isNotEmpty) {
            facts.links.add(Link(path, file, 'blocks', value, List.of(trace)));
          }
        }
        if (target != null) {
          final file = targetPath(target, value);
          if (file != null && trace.isNotEmpty) {
            facts.links.add(Link(path, file, target, value, List.of(trace)));
          }
        }
        if (node['enum'] case final List options
            when options.isNotEmpty && !options.contains(value)) {
          final issue = '${location()} has an unlisted value “$value”';
          facts.observations.add(issue);
          facts.locations[issue] = (file: path, trail: List.of(trace));
        }
      } else if (value is num &&
          (value < (node['minimum'] ?? -double.infinity) ||
              value > (node['maximum'] ?? double.infinity))) {
        final issue = '${location()} is outside the suggested range';
        facts.observations.add(issue);
        facts.locations[issue] = (file: path, trail: List.of(trace));
      }
    }

    try {
      final doc = jsonDecode(utf8.decode(bytes));
      if (doc is! Json && schema.isNotEmpty) {
        facts.issues.add('$path must contain a JSON object');
      }
      if (doc is Json && (type == 'loot' || type == 'spawners')) {
        facts.issues.addAll(
          populationErrors(type, doc).map((s) => '$path   /   $s'),
        );
      }
      if (doc is Json && const {'dimensions', 'regions', 'biomes'}.contains(type)) {
        if (doc['hydrologyPolicy'] case final Json policy) {
          facts.waterPolicy = policy;
        }
      }
      if (doc is Json && type == 'dimensions') {
        final hydro = objectOrEmpty(doc['hydrology']);
        if (doc.containsKey('hydrology') && doc['hydrology'] is! Json) {
          final issue = '$path  /  hydrology must be an object.';
          facts.issues.add(issue);
          facts.locations[issue] = (file: path, trail: ['hydrology']);
        }
        if (hydro['enabled'] == true) {
          facts.fillingFluids = activeFluids(hydro);
          for (final issue in waterProblems(hydro, objectOrEmpty(doc['hydrologyPolicy']))) {
            final detail = '$path  /  ${issue.trail.join(" › ")}   ${issue.message}';
            facts.issues.add(detail);
            // Default settings can refer to a tier or group that the draft
            // has never written. Stop at the first editable parent.
            dynamic cursor = doc;
            final trail = <dynamic>[];
            for (final key in issue.trail) {
              if (cursor is Json && key is String) {
                cursor = cursor[key];
              } else if (cursor is List && key is int && key < cursor.length) {
                cursor = cursor[key];
              } else {
                break;
              }
              trail.add(key);
            }
            facts.locations[detail] = (file: path, trail: trail);
          }
        }
      }
      scan(doc, schema);
    } on FormatException catch (error) {
      facts.issues.add('$path  •  ${error.message}');
    }
    cached[path] = facts;
    return facts;
  }
}

class ResourceIndex {
  final Pack pack;
  final Map<String, List<String>> byType = {};
  final Map<String, List<Link>> uses = {}, usedBy = {};
  final Map<String, Set<String>> blocks = {};
  final List<String> errors = [], notes = [], compatibility = [];
  final Map<String, Link> broken = {};
  final locations = <String, SettingLocation>{};
  late final exportErrors = {...pack.health.configurationErrors, ...errors};
  late final warnings = <String>{
    ...compatibility, ...notes, ...pack.health.designNotes,
    for (final entry in unrecognized.entries)
      '${entry.key}   Unlisted keys: ${entry.value.map((s) => s.split("/").last).toSet().join(", ")}',
  }..removeAll(exportErrors);
  final reachable = <String>{};
  final _waterOwners = <String, Set<String>>{};
  final _waterMaps = <String, Set<(String, String)>>{};
  final _dimensionFluids = <String, Set<String>>{};
  final unrecognized = <String, Set<String>>{};
  final List<String> files;
  // Navigation is a view of the pack. Preserve metadata bytes on export.
  late final visibleFiles = files.where((path) {
    final parts = path.toLowerCase().split('/');
    if (parts.any((part)=>part.startsWith('.') || part=='__macosx')) return false;
    final name = parts.last;
    if (name.endsWith('.code-workspace') || name.endsWith('.iml')) return false;
    if (parts.length > 1) return true;
    return !name.endsWith('.md') && name!='schema.json' &&
        !{'license','license.txt','readme','readme.txt','thumbs.db','desktop.ini'}.contains(name);
  }).toList(growable:false);
  late final Map<String, List<String>> children = _tree();
  Map<String, List<String>> _tree() {
    final tree = <String, Set<String>>{};
    for (final path in visibleFiles) {
      var parent = '';
      for (final name in path.split('/')) {
        final child = parent.isEmpty ? name : '$parent/$name';
        tree.putIfAbsent(parent, () => {}).add(child);
        parent = child;
      }
    }
    return {
      for (final e in tree.entries)
        e.key: e.value.toList()
          ..sort((a, b) {
            final aFolder = tree.containsKey(a), bFolder = tree.containsKey(b);
            if (a.startsWith('.') != b.startsWith('.')) {
              return a.startsWith('.') ? 1 : -1;
            }
            return aFolder == bFolder
                ? a.compareTo(b)
                : aFolder
                ? -1
                : 1;
          }),
    };
  }

  ResourceIndex(this.pack, PackInspector inspector)
    : files = pack.files.keys.toList()..sort() {
    final policies = <String, Json>{};
    for (final path in files) {
      final type = Schemas.forPath(path);
      if (!path.contains('/') ||
          path.startsWith('.') ||
          !path.endsWith('.${extensionFor(type)}')) {
        continue;
      }
      byType.putIfAbsent(type, () => []).add(path);
      if (!path.endsWith('.json') || inspector.schemas.root(type).isEmpty) {
        continue;
      }
      final facts = inspector.inspect(path, pack.files[path]!);
      if (facts.waterPolicy case final policy?) policies[path] = policy;
      if (facts.fillingFluids case final names?) _dimensionFluids[path] = names;
      errors.addAll(facts.issues);
      notes.addAll(facts.observations);
      compatibility.addAll(facts.compatibility);
      locations.addAll(facts.locations);
      if (facts.unrecognized.isNotEmpty) {
        unrecognized[path] = facts.unrecognized;
      }
      for (final block in facts.blocks) {
        blocks.putIfAbsent(block, () => {}).add(path);
      }
      for (final link in facts.links) {
        if (link.type == 'blocks' && !pack.files.containsKey(link.to)) continue;
        uses.putIfAbsent(path, () => []).add(link);
        usedBy.putIfAbsent(link.to, () => []).add(link);
      }
    }
    final visiting = <String>{};
    void visit(String path) {
      if (!reachable.add(path)) return;
      visiting.add(path);
      for (final link in uses[path] ?? const <Link>[]) {
        if (link.type == 'blocks' && visiting.contains(link.to)) {
          final detail =
              '$path  /  ${link.trail.join(" › ")} creates a circular block reference to ${link.to}';
          errors.add(detail);
          locations[detail] = (file: path, trail: link.trail);
        } else if (!pack.files.containsKey(link.to)) {
          final message =
              '$path  /  ${link.trail.join(" › ")} needs ${link.to}';
          broken[message] = link;
          errors.add(message);
        } else {
          visit(link.to);
        }
      }
      visiting.remove(path);
    }

    _imageBindings();
    _checkWaterPolicies(policies);
    for (final path in byType['dimensions'] ?? const <String>[]) {
      visit(path);
    }
    for (final path in usedBy.keys.where((p) => !pack.files.containsKey(p))) {
      if (usedBy[path]!.every((e) => !reachable.contains(e.from))) {
        final issue = 'Unused resources refer to $path';
        notes.add(issue);
        final source = usedBy[path]!.first;
        locations[issue] = (file: source.from, trail: source.trail);
      }
    }
  }

  /// Only offer fluid names that work in every enabled dimension using
  /// this policy. A disconnected draft can still use its primary dimension.
  Set<String>? sharedFluids(String path) {
    final owners = _waterOwners[path];
    if (owners == null) return null;
    final allowed = {..._dimensionFluids[owners.first]!};
    for (final dimension in owners.skip(1)) {
      allowed.retainAll(_dimensionFluids[dimension]!);
    }
    return allowed;
  }

  // Reachability and available profiles change when a different file is
  // edited. Keep those decisions out of the per-document fact cache.
  void _checkWaterPolicies(Map<String, Json> policies) {
    for (final dimension in _dimensionFluids.keys) {
      final doc = pack.read(dimension);
      // A positive width and a biome list can come from different levels.
      // Only follow an inherited list when a surface biome can place it.
      final pending = <(String, bool, String?)>[(dimension, false, null)];
      final seen = <(String, bool, String?)>{};
      final maps = _waterMaps[dimension] ?? const <(String, String)>{};
      final base = policies[dimension];
      for (final (source, type) in maps) {
        for (final link in uses[source] ?? const <Link>[]) {
          if (link.type == type) {
            pending.add((
              link.to,
              numberOr(base?['shoreBiomeWidth'], 0) > 0,
              base?['shoreBiomes'] is List ? dimension : null,
            ));
          }
        }
      }
      while (pending.isNotEmpty) {
        final state = pending.removeLast();
        final (path, inheritedWidth, inheritedList) = state;
        if (!seen.add(state) || !pack.files.containsKey(path)) continue;
        final biome = path.startsWith('biomes/');
        if (biome || path.startsWith('regions/')) {
          _waterOwners.putIfAbsent(path, () => {}).add(dimension);
        }
        final policy = policies[path];
        final width = policy?['shoreBiomeWidth'];
        final wide = width is num ? width > 0 : inheritedWidth;
        final source = policy?['shoreBiomes'] is List ? path : inheritedList;
        if (biome && wide && source != null) {
          for (final link in uses[source] ?? const <Link>[]) {
            if (link.type == 'biomes' && link.trail.first == 'hydrologyPolicy') {
              pending.add((link.to, false, null));
            }
          }
        }
        for (final link in uses[path] ?? const <Link>[]) {
          final key = link.trail.first;
          final follows = switch (link.type) {
            'regions' => key == 'regions' || key == 'focusRegion',
            'caves' => true,
            'biomes' => path.startsWith('caves/') || const {
              'focus', 'landBiomes', 'seaBiomes', 'shoreBiomes', 'caveBiomes',
              'children', 'floatingChildBiomes', 'carvingBiome', 'carving',
              'subterrainFeatures', 'caves',
            }.contains(key),
            _ => false,
          };
          if (!follows) continue;
          if (path == dimension && (key == 'carving' || key == 'subterrainFeatures') &&
              link.trail.length > 1 && link.trail[1] is int &&
              objectOrEmpty(doc[key][link.trail[1]])['enabled'] == false) {
            continue;
          }
          final surface = link.type == 'regions' || const {
            'focus', 'landBiomes', 'seaBiomes', 'children',
          }.contains(key);
          pending.add((link.to, surface && wide, surface ? source : null));
        }
      }
    }
    for (final entry in policies.entries) {
      final path = entry.key;
      final fluids = sharedFluids(path);
      if (fluids == null) continue;
      for (final issue in waterPolicyProblems(entry.value, fluids)) {
        final missing = issue.trail.last == 'fluid'
            ? _waterOwners[path]!.where((owner) =>
                !_dimensionFluids[owner]!.contains(entry.value['fluid'])).map(loadKey)
            : const <String>[];
        final context = missing.isEmpty ? '' : ' Check ${missing.join(", ")}.';
        final detail = '$path  /  ${issue.trail.join(" › ")}   ${issue.message}$context';
        errors.add(detail);
        locations[detail] = (file: path, trail: issue.trail);
      }
    }
  }

  void _imageBindings() {
    final linked = <String>{};
    for (final path in byType['dimensions'] ?? const <String>[]) {
      try {
        final entries = MapBindings(pack.read(path));
        errors.addAll(entries.errors(pack).map((error) => '$path  /  $error'));
        for (final item in entries.items) {
          final type = switch (item['application']) {
            'REGION' => 'regions',
            'BIOME' => 'biomes',
            'SURFACE_BLOCK' => 'blocks',
            _ => null,
          };
          if (type == null) continue;
          final source = 'image-maps/${item['map']}.json';
          if (type != 'blocks' && _dimensionFluids.containsKey(path)) {
            _waterMaps.putIfAbsent(path, () => {}).add((source, type));
          }
          if (!pack.files.containsKey(source) || !linked.add('$source $type')) {
            continue;
          }
          final doc = pack.read(source);
          void track(dynamic value, List<dynamic> trail) {
            if (value is! String || value.isEmpty) return;
            final dest = targetPath(type, value);
            if (dest == null ||
                type == 'blocks' && !pack.files.containsKey(dest)) {
              return;
            }
            final link = Link(source, dest, type, value, trail);
            uses.putIfAbsent(source, () => []).add(link);
            usedBy.putIfAbsent(dest, () => []).add(link);
          }

          if (doc['colors'] is Json) {
            for (final e in (doc['colors'] as Json).entries) {
              track(e.value, ['colors', e.key]);
            }
          }
          track(doc['fallbackTarget'], ['fallbackTarget']);
        }
      } on FormatException {
        /* Reported by the document inspector. */
      }
    }
  }

  Iterable<String> targets(String type) sync* {
    yield* byType[type] ?? const [];
    if (type == 'objects') yield* byType['procedural'] ?? const [];
  }

  String? firstKey(String type) {
    final file = targets(type).firstOrNull;
    return file == null ? null : referenceKey(type, file);
  }

  Set<String> dependencies(String path) {
    final paths = <String>{};
    void add(String file) {
      if (!paths.add(file)) return;
      for (final link in uses[file] ?? const <Link>[]) {
        add(link.to);
      }
    }

    add(path);
    return paths;
  }

  // Only repair references reached by an active dimension. Detached templates
  // can intentionally point at keys in a different project.
  List<Link> matchingIssues(Link source) => [
    for (final link in broken.values)
      if (link.to == source.to && link.type == source.type) link,
  ];

  Pack repair(Link source, String dest, {bool all = false}) {
    if (!broken.containsValue(source) || !targets(source.type).contains(dest)) {
      throw StateError('Choose an existing ${source.type} resource.');
    }
    final changes = <String, Json>{};
    for (final link in all ? matchingIssues(source) : [source]) {
      final document = changes.putIfAbsent(
        link.from,
        () => pack.read(link.from),
      );
      link.retarget(document, dest);
    }
    return Pack(pack.key, {
      ...pack.files,
      for (final e in changes.entries) e.key: encodeDocument(e.value),
    });
  }

  Pack rename(String path, String dest, {bool duplicate = false}) {
    if (!pack.files.containsKey(path) || pack.files.containsKey(dest)) {
      throw StateError('Choose an unused resource key.');
    }
    if (path.contains('/') != dest.contains('/') ||
        path.contains('/') && Schemas.forPath(path) != Schemas.forPath(dest)) {
      throw StateError('Keep the resource type.');
    }
    checkPath(dest);
    final changes = <String, Json>{};
    if (!duplicate) {
      for (final link in usedBy[path] ?? const <Link>[]) {
        final document = changes.putIfAbsent(
          link.from,
          () => pack.read(link.from),
        );
        link.retarget(document, dest);
      }
    }
    final next = <String, Uint8List>{
      ...pack.files,
      for (final edit in changes.entries) edit.key: encodeDocument(edit.value),
    };
    next[dest] = next[path]!;
    if (!duplicate) next.remove(path);
    return Pack(
      !duplicate && path == pack.dimension ? loadKey(dest) : pack.key,
      next,
    );
  }
}
