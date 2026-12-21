import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'atlas.dart';

final identifier = RegExp(r'^[a-z0-9_-]{1,64}$');
Uint8List encodeDocument(Object data) =>
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(data)}\n');

void checkPath(String path) {
  if (path.contains(RegExp(r'[\\:\x00-\x1f]')) ||
      path
          .split('/')
          .any(
            (s) =>
                s.isEmpty ||
                s == '.' ||
                s == '..' ||
                s.toLowerCase() == '.git' ||
                s.toLowerCase() == 'service-account.json' ||
                s.endsWith('.') ||
                s.endsWith(' '),
          )) {
    throw FormatException('Unsafe pack path: $path');
  }
}

/// Snapshots share unmodified bytes. Decode only the resource being edited.
class Pack {
  final String key;
  final Map<String, Uint8List> files;
  Pack(this.key, Map<String, Uint8List> source)
    : files = Map.unmodifiable(source) {
    if (!identifier.hasMatch(key)) {
      throw const FormatException('Invalid pack identifier');
    }
    final names = <String>{};
    for (final name in files.keys) {
      checkPath(name);
      if (!names.add(name.toLowerCase())) {
        throw FormatException('Duplicate path: $name');
      }
    }
  }
  factory Pack.open(Map<String, Uint8List> input) {
    final roots = <String>{};
    final dimensions = <String>[];
    final pattern = RegExp(r'^(.*?)(?:dimensions/)([a-z0-9_-]{1,64})\.json$');
    for (final name in input.keys) {
      checkPath(name);
      final m = pattern.firstMatch(name);
      if (m != null && (m[1]!.isEmpty || m[1]!.endsWith('/'))) {
        roots.add(m[1]!);
        dimensions.add(m[2]!);
      }
    }
    if (roots.length != 1) {
      throw const FormatException(
        'Select one pack containing dimensions/<key>.json',
      );
    }
    final prefix = roots.single;
    final folder = prefix.split('/').reversed.skip(1).firstOrNull;
    return Pack(dimensions.contains(folder) ? folder! : dimensions.first, {
      for (final e in input.entries)
        if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
    });
  }
  factory Pack.unzip(Uint8List bytes, {String? filename}) {
    final pack = Pack.open(readArchive(bytes));
    if (filename != null && filename.toLowerCase().endsWith('.iris')) {
      final id = filename.substring(0, filename.length - 5);
      if (identifier.hasMatch(id) &&
          pack.files.containsKey('dimensions/$id.json')) {
        return Pack(id, pack.files);
      }
    }
    return pack;
  }

  static Map<String, Uint8List> readArchive(Uint8List bytes) {
    final entries = <String, Uint8List>{};
    var total = 0;
    ZipDecoder().decodeBytes(
      bytes,
      verify: true,
      callback: (file) {
        if (file.isSymbolicLink || file.mode & 0xf000 == 0xa000) {
          throw const FormatException('Links are not supported');
        }
        if (file.isDirectory) return;
        checkPath(file.name);
        total += file.size;
        if (total > 512 * 1024 * 1024 || file.size < 0) {
          throw const FormatException('Expanded pack exceeds 512 MiB');
        }
        if (entries.containsKey(file.name)) {
          throw FormatException('Duplicate file: ${file.name}');
        }
        entries[file.name] = file.content;
      },
    );
    return entries;
  }

  String get dimension => 'dimensions/$key.json';
  Json read(String path) {
    final data = jsonDecode(utf8.decode(files[path]!));
    if (data is! Json) throw FormatException('Expected an object in $path');
    return data;
  }

  Pack write(String path, Object data) => Pack(key, {
    ...files,
    path: data is Uint8List ? data : encodeDocument(data),
  });
  Pack remove(String path) => Pack(key, {...files}..remove(path));
  String asDraft() => base64Encode(zip());
  factory Pack.fromDraft(String value) => Pack.unzip(base64Decode(value));

  Uint8List zip() {
    final result = Archive();
    for (final e in files.entries) {
      result.add(ArchiveFile.bytes('$key/${e.key}', e.value));
    }
    return ZipEncoder().encodeBytes(result);
  }

  late final health = Health(this);
}

class History {
  final List<Pack> versions;
  int index = 0;
  History(Pack pack) : versions = [pack];
  Pack get current => versions[index];
  bool get canUndo => index > 0;
  bool get canRedo => index + 1 < versions.length;
  void edit(Pack next) {
    versions.removeRange(++index, versions.length);
    versions.add(next);
  }

  void undo() {
    if (canUndo) index--;
  }

  void redo() {
    if (canRedo) index++;
  }
}

class Health {
  final errors = <String>[], notes = <String>[];
  // These checks do not depend on inferred references. The editor uses its
  // schema index for link checks, including snippets and weighted entries.
  final configurationErrors = <String>[], designNotes = <String>[];
  final links = <String, Set<String>>{};
  final counts = <String, int>{};
  static const refs = {
    'regions': 'regions',
    'landBiomes': 'biomes',
    'seaBiomes': 'biomes',
    'shoreBiomes': 'biomes',
    'caveBiomes': 'biomes',
    'generator': 'generators',
    'entitySpawners': 'spawners',
    'entity': 'entities',
    'caves': 'caves',
    'structures': 'structures',
    'startPool': 'jigsaw-pools',
    'piece': 'jigsaw-pieces',
    'object': 'objects',
    'place': 'objects',
    'tables': 'loot',
  };

  Health(Pack pack) {
    for (final path in pack.files.keys) {
      final folder = path.split('/').first;
      if (!path.contains('/') || folder.startsWith('.')) continue;
      counts[folder] = (counts[folder] ?? 0) + 1;
      if (!path.endsWith('.json')) continue;
      try {
        final data = pack.read(path);
        if (folder == 'dimensions') {
          if (data['regions'] is! List || data['regions'].isEmpty) {
            errors.add('$path needs a region');
          }
          final height = data['dimensionHeight'];
          if (height is Json) {
            final min = height['min'] ?? -64, max = height['max'] ?? 320;
            final logical = data['logicalHeight'];
            if (min is! int ||
                max is! int ||
                min % 16 != 0 ||
                max % 16 != 0 ||
                min >= max ||
                max - min > 4064 ||
                (logical != null &&
                    (logical is! int || logical < 1 || logical > max - min))) {
              errors.add('$path has invalid build limits');
            }
          }
        }
        if (folder == 'regions' &&
            (data['landBiomes'] is! List || data['landBiomes'].isEmpty)) {
          errors.add('$path needs land biomes');
        }
        if (folder == 'biomes' &&
            !data.containsKey('objects') &&
            !data.containsKey('proceduralObjects') &&
            !data.containsKey('decorators')) {
          notes.add('$path has no vegetation');
        }
        _scan(data, links[path] = {});
      } on FormatException {
        if (refs.values.contains(folder) ||
            ['dimensions', 'procedural'].contains(folder)) {
          errors.add('Cannot read $path');
        }
      }
    }
    configurationErrors.addAll(errors);
    designNotes.addAll(notes);
    final reachable = <String>{};
    void walk(String path) {
      if (!reachable.add(path)) return;
      for (final target in links[path] ?? <String>{}) {
        if (!pack.files.containsKey(target)) {
          errors.add('$path needs $target');
        } else {
          walk(target);
        }
      }
    }

    for (final path in pack.files.keys.where(
      (p) => p.startsWith('dimensions/'),
    )) {
      walk(path);
    }
    for (final path in links.keys.where(
      (p) => p.startsWith('generators/') || p.startsWith('caves/'),
    )) {
      if (!reachable.contains(path)) notes.add('No direct link to $path');
    }
  }

  void _scan(dynamic value, Set<String> out, [String? field]) {
    if (value is Json) {
      for (final e in value.entries) {
        _scan(
          e.value,
          out,
          e.key == 'biome' && refs[field] == 'biomes'
              ? field
              : e.key == 'region' && field == 'regions'
              ? 'regions'
              : e.key,
        );
      }
    } else if (value is List) {
      for (final child in value) {
        _scan(child, out, field);
      }
    } else if (value is String && value.isNotEmpty && !value.contains(':')) {
      final kind = refs[field];
      if (kind == null) return;
      if (kind == 'objects' && value.startsWith('procedural/')) {
        out.add('${value.split('#').first}.json');
      } else {
        out.add('$kind/$value.${kind == 'objects' ? 'iob' : 'json'}');
      }
    }
  }
}
