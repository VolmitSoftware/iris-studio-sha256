import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'pack.dart';

/// Offline selection of IrisDimensions habitats. Only the files reached from
/// the selected regions are copied. The exported pack has no catalog dependency.
class LandscapeCatalog {
  final Map<String, Uint8List> _files;
  final _editions = <String, Json>{};
  final regions = <String, Habitat>{};
  final landmarks = <String, Landmark>{};
  LandscapeCatalog(Uint8List archive) : _files = Pack.readArchive(archive) {
    for (final source in ['overworld', 'underworld']) {
      final manifest = _editions[source] = _read('$source/catalog.json');
      for (final entry in (manifest['landmarks'] as Json).entries) {
        final id = entry.key;
        landmarks[id] = Landmark(id, source, entry.value['name'], [
          for (final path in entry.value['models']) _files['$source/$path']!,
        ]);
      }
      for (final path in (manifest['graph'] as Json).keys.where(
        (p) => p.startsWith('regions/wild/'),
      )) {
        final data = _read('$source/$path');
        final id = path.split('/').last.split('.').first;
        regions[id] = Habitat(id, source, data, manifest['names']);
      }
    }
  }
  Json _read(String path) => jsonDecode(utf8.decode(_files[path]!));

  Pack components(String source, {Habitat? only}) {
    final files = <String, Uint8List>{};
    // Component templates can be added to worlds with different fluid names.
    include(
      files,
      [
        for (final r in regions.values)
          if (r.source == source && (only == null || r == only)) r.id,
      ],
      caves: true,
      decoration: true,
      rivers: false,
      loot: true,
      population: true,
      extraBiomes: [
        for (final feature in _editions[source]!['features'])
          if (feature['childBiome'] != null &&
              (only == null ||
                  only._doc['caveBiomes'].contains(feature['biome'])))
            feature['childBiome'] as String,
      ],
      assignments: const {},
    );
    if (only == null) {
      addLandmarks(
        files,
        landmarks.values.where((m) => m.source == source).map((m) => m.id),
      );
    }
    return Pack(source, files);
  }

  /// Copy selected structures and their complete pool, piece and model graphs.
  void addLandmarks(Map<String, Uint8List> files, Iterable<String> ids) {
    for (final id in ids) {
      final source = landmarks[id]!.source;
      final graph = _editions[source]!['graph'] as Json;
      void copy(String path) {
        final bytes = _files['$source/$path']!;
        if (files.containsKey(path)) {
          if (!identical(files[path], bytes)) {
            throw FormatException('Landmark conflicts with $path.');
          }
          return;
        }
        files[path] = bytes;
        final edges = graph[path] as Json?;
        if (edges == null) return;
        for (final targets in edges.values) {
          for (final target in targets) {
            copy(target);
          }
        }
      }

      copy('structures/$id.json');
    }
  }

  Json fallbacks(String edition) => _editions[edition]!['fallbacks'];
  Json loot(String edition) => _editions[edition]!['loot'];

  /// Deposit heights count up from the floor. Scale the source distributions
  /// as a whole, including triangular tails that extend beyond the world.
  Map<String, List<Json>> minerals(String edition, int height) {
    final data = _editions[edition]!;
    final bounds = data['height'];
    final factor = height / (bounds['max'] - bounds['min']);
    final groups = <String, List<Json>>{};
    for (final band in (data['deposits'] as Json).values.cast<Json>()) {
      final block = band['palette'][0]['block'] as String;
      (groups[block] ??= []).add({
        ...band,
        'minHeight': (factor * band['minHeight']).floor(),
        'maxHeight': (factor * band['maxHeight']).ceil(),
      });
    }
    return groups;
  }

  /// Feature bands use absolute Y. Fit the original rooms beneath sea level,
  /// keeping the space Iris needs for their seals, basin and chimney.
  Iterable<Json> formations(
    String edition,
    Iterable<Habitat> selected,
    int floor,
    int sea,
  ) sync* {
    for (final feature
        in (_editions[edition]!['features'] as List).cast<Json>()) {
      final owners = [
        for (final r in selected)
          if (r._doc['caveBiomes'].contains(feature['biome'])) r.key,
      ];
      if (owners.isEmpty) continue;
      final family = feature['family'];
      final depth =
          family == 'TECTONIC_FAULT' ||
              family == 'GALLERY' ||
              feature['fluidDepth'] == 0
          ? 0
          : (math.min(24, feature['radius'] * .45) *
                    (feature['shapeWarp'] ?? 0))
                .ceil();
      final chimney = family == 'LAVA_TUBE'
          ? feature['chimneyHeight'] ?? 16
          : 0;
      final required = feature['height'] + 6 + depth + chimney;
      final low = floor + 4, high = sea - 8;
      if (high - low < required) continue;
      final band = feature['worldYRange'];
      final span = ((band['max'] - band['min']) as int).clamp(
        required,
        high - low,
      );
      final bottom = (band['min'] as int).clamp(low, high - span);
      yield {
        ...feature,
        'allowedRegions': owners,
        'worldYRange': {'min': bottom, 'max': bottom + span},
      };
    }
  }

  void include(
    Map<String, Uint8List> files,
    Iterable<String> selected, {
    required bool caves,
    required bool decoration,
    required bool rivers,
    required Map<String, Set<String>> assignments,
    Json? floating,
    bool population = false,
    bool loot = false,
    Iterable<String> extraBiomes = const [],
  }) {
    final sources = selected.map((id) => regions[id]?.source).toSet();
    if (sources.length > 1 || sources.contains(null)) {
      throw const FormatException(
        'Choose regions from a single dimension pack.',
      );
    }
    final added = <String>{};
    void copy(String source, String path) {
      if (!added.add(path)) return;
      if (files.containsKey(path)) {
        throw FormatException('Template file already exists: $path');
      }
      final bytes = _files['$source/$path']!;
      final links = _editions[source]!['graph'][path] as Json?;
      final id = path.startsWith('regions/wild/')
          ? path.split('/').last.split('.').first
          : null;
      final region = regions[id];
      final chosen = region == null ? null : assignments[region.key];
      final pool = chosen == null
          ? null
          : region!.keys.where(chosen.contains).toList();
      if (pool != null && pool.isEmpty) {
        throw FormatException('Choose a land biome for ${region!.name}.');
      }
      final skip = <String>{
        if (!caves) ...['caveBiomes', 'caves'],
        if (!decoration && path.startsWith('biomes/')) ...[
          'objects',
          'proceduralObjects',
          'decorators',
        ],
        if (!rivers) 'hydrologyPolicy',
        if (!population) 'entitySpawners',
      };
      final island =
          floating != null &&
          path.startsWith('biomes/') &&
          !path.startsWith('biomes/carving/');
      if ((path.startsWith('biomes/') || path.startsWith('regions/')) &&
          (skip.isNotEmpty || island || pool != null)) {
        final doc = _read('$source/$path');
        for (final key in skip) {
          doc.remove(key);
        }
        if (pool != null) doc['landBiomes'] = pool;
        if (island && (doc['generators'] as List?)?.isNotEmpty == true) {
          final id = path.substring('biomes/'.length, path.length - 5);
          final ranges = doc['generators'] as List;
          if (ranges.every((r) => r is Json && (r['min'] ?? 0) >= 0)) {
            doc['floatingChildBiomes'] = [
              {...floating, 'biome': id},
            ];
          }
        }
        files[path] = encodeDocument(doc);
      } else {
        files[path] = bytes;
      }
      if (links != null) {
        for (final entry in links.entries) {
          if (skip.contains(entry.key)) continue;
          for (final target in entry.value) {
            if (entry.key == 'landBiomes' &&
                pool != null &&
                !pool.any((k) => target == 'biomes/$k.json')) {
              continue;
            }
            copy(source, target);
          }
        }
      }
    }

    if (sources.isEmpty) return;
    if (loot) copy(sources.single!, 'loot/global-clutter.json');
    if (caves) {
      for (final key in extraBiomes) {
        copy(sources.single!, 'biomes/$key.json');
      }
    }
    for (final id in selected) {
      final region = regions[id]!;
      copy(region.source, 'regions/${region.key}.json');
    }
  }
}

class Habitat {
  final String id, source;
  final Json _doc, _names;
  Habitat(this.id, this.source, this._doc, this._names);
  String get key => 'wild/$id';
  String get name => _doc['name'];
  List<String> labels(String field) => [
    for (final key in _doc[field]) _names[key] as String,
  ];
  List<String> get keys => List<String>.from(_doc['landBiomes']);
  String title(String key) => _names[key];
  List<String> get land => labels('landBiomes');
  List<String> get coast => [...labels('seaBiomes'), ...labels('shoreBiomes')];
  bool matches(String query) => [
    name,
    ...land,
    ...coast,
    ...caves,
    ...keys,
  ].any((s) => s.toLowerCase().contains(query.toLowerCase().trim()));
  List<String> get caves => labels('caveBiomes');
  int get color =>
      int.tryParse('${_doc["color"]}'.replaceAll('#', ''), radix: 16) ??
      0x778899;
}

class Landmark {
  final String id, source, name;
  final List<Uint8List> variants;
  const Landmark(this.id, this.source, this.name, this.variants);
}
