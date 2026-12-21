import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'atlas.dart';
import 'pack.dart';
import 'resources.dart';
import 'schema.dart';

class TemplateField {
  final List<dynamic> trail;
  final Object value;
  final Json schema;
  TemplateField(this.trail, this.value, this.schema);
  String get id => jsonEncode(trail);
  String get label => trail.map((s) => s is int ? '#${s + 1}' : s).join(' › ');

  Object parse(String input) {
    if (value is String) return input;
    if (value is bool) return bool.parse(input);
    final num? parsed =
        schema['type'] == 'integer' ||
            (value is int && schema['type'] != 'number')
        ? int.tryParse(input)
        : num.tryParse(input);
    if (parsed == null ||
        !parsed.isFinite ||
        parsed < (schema['minimum'] ?? -double.infinity) ||
        parsed > (schema['maximum'] ?? double.infinity)) {
      throw FormatException('Check the value for $label.');
    }
    return parsed;
  }
}

/// The archive keeps library metadata outside the tree copied into Iris.
class StudioTemplate {
  final String name, root;
  final ResourceIndex index;
  final List<TemplateField> parameters;
  Pack get source => index.pack;
  String get type => Schemas.forPath(root);
  bool get project => type == 'dimensions';
  String get key => root.substring(type.length + 1, root.lastIndexOf('.'));

  StudioTemplate._(this.name, this.root, this.index, this.parameters);

  static List<TemplateField> fields(Pack source, String file, Schemas schemas) {
    if (!file.endsWith('.json')) return [];
    final type = Schemas.forPath(file);
    final doc = source.read(file);
    final result = <TemplateField>[];
    final nested = <TemplateField>[];
    void visit(dynamic v, List<dynamic> trail, Json raw) {
      final schema = schemas.resolve(type, raw, v);
      if (v is Json) {
        for (final e in v.entries) {
          if (e.key != r'$schema') {
            visit(e.value, [...trail, e.key], schemas.property(schema, e.key));
          }
        }
      } else if (v is List) {
        for (final (i, item) in v.indexed) {
          visit(item, [...trail, i], schemas.property(schema, i));
        }
      } else if (v != null &&
          schema['x-target'] == null &&
          schema['x-block'] != true &&
          schema['x-snippet'] == null) {
        final field = TemplateField(trail, v, schema);
        if (trail.length > 1) {
          nested.add(field);
        } else if (field.label == 'name') {
          result.insert(0, field);
        } else {
          result.add(field);
        }
      }
    }

    visit(doc, [], schemas.root(type));
    // Keep the resource's own settings in view even when the document
    // starts with hundreds of nested deposit or placement parameters.
    return result..addAll(nested);
  }

  factory StudioTemplate.capture(
    ResourceIndex index,
    String file,
    String name,
    Schemas schemas, {
    Set<String> editable = const {},
  }) {
    final source = index.pack;
    final project = Schemas.forPath(file) == 'dimensions';
    final paths = project ? source.files.keys : index.dependencies(file);
    final files = <String, Uint8List>{};
    for (final path in paths) {
      final bytes = source.files[path];
      if (bytes == null) throw FormatException('Missing dependency $path');
      files[path] = bytes;
    }
    return StudioTemplate._validate(
      name,
      file,
      Pack(project ? loadKey(file) : source.key, files),
      schemas,
      editable,
    );
  }

  factory StudioTemplate._validate(
    String name,
    String file,
    Pack pack,
    Schemas schemas,
    Set<String> editable,
  ) {
    final type = Schemas.forPath(file);
    if (name.trim().isEmpty ||
        !pack.files.containsKey(file) ||
        !file.startsWith('$type/') ||
        !file.endsWith('.${extensionFor(type)}') ||
        schemas.root(type).isEmpty && !['objects', 'images'].contains(type)) {
      throw const FormatException('Choose a named Iris resource.');
    }
    final index = PackInspector(schemas).index(pack);
    final expected = index.dependencies(file);
    if (type == 'dimensions') {
      if (file != pack.dimension) {
        throw const FormatException('Wrong starting dimension.');
      }
    } else if (pack.files.keys.any((p) => !expected.contains(p))) {
      throw const FormatException('Unlinked file in component template.');
    }
    for (final path in expected) {
      if (!pack.files.containsKey(path)) {
        throw FormatException('Missing dependency $path');
      }
    }
    final options = fields(
      pack,
      file,
      schemas,
    ).where((f) => editable.contains(f.id)).toList();
    if (options.length != editable.length) {
      throw const FormatException('Invalid starting parameter.');
    }
    return StudioTemplate._(name.trim(), file, index, options);
  }

  Uint8List zip() {
    final manifest = encodeDocument({
      'format': 'iris-template-1',
      'name': name,
      'root': root,
      'pack': source.key,
      'parameters': [for (final field in parameters) field.trail],
    });
    final archive = Archive()
      ..add(ArchiveFile.bytes('iris-template.json', manifest));
    for (final e in source.files.entries) {
      archive.add(ArchiveFile.bytes('files/${e.key}', e.value));
    }
    return ZipEncoder().encodeBytes(archive);
  }

  factory StudioTemplate.open(Uint8List bytes, Schemas schemas) {
    final files = Pack.readArchive(bytes);
    final meta = files.remove('iris-template.json');
    if (meta == null || files.keys.any((path) => !path.startsWith('files/'))) {
      throw const FormatException('Choose a Studio template ZIP.');
    }
    final doc = jsonDecode(utf8.decode(meta));
    if (doc is! Json ||
        doc['format'] != 'iris-template-1' ||
        doc['name'] is! String ||
        doc['root'] is! String ||
        doc['pack'] is! String ||
        doc['parameters'] is! List) {
      throw const FormatException('Invalid template manifest.');
    }
    return StudioTemplate._validate(
      doc['name'],
      doc['root'],
      Pack(doc['pack'], {
        for (final e in files.entries) e.key.substring(6): e.value,
      }),
      schemas,
      {for (final path in doc['parameters']) jsonEncode(path)},
    );
  }

  Map<String, String> destinations(Pack? into, String newKey) {
    if (!newKey.split('/').every(identifier.hasMatch) ||
        project && !identifier.hasMatch(newKey)) {
      throw const FormatException(
        'Use lowercase letters, digits, underscores or hyphens for the key.',
      );
    }
    final occupied = <String>{
      if (!project)
        for (final path in into!.files.keys) path.toLowerCase(),
      if (project)
        for (final path in source.files.keys)
          if (path != root) path.toLowerCase(),
    };
    final dest = '$type/$newKey.${extensionFor(type)}';
    if (!occupied.add(dest.toLowerCase())) {
      throw FormatException('$dest already exists. Choose another key.');
    }
    final result = {root: dest};
    final reserved = source.files.keys.map((p) => p.toLowerCase()).toSet();
    for (final path in source.files.keys) {
      if (path == root) continue;
      var next = path;
      if (!project && occupied.contains(path.toLowerCase())) {
        final ext = path.lastIndexOf('.');
        var count = 2;
        do {
          next = '${path.substring(0, ext)}-${count++}${path.substring(ext)}';
        } while (reserved.contains(next.toLowerCase()) ||
            occupied.contains(next.toLowerCase()));
      }
      result[path] = next;
      occupied.add(next.toLowerCase());
    }
    return result;
  }

  Pack instantiate(Pack? into, String newKey, Map<String, String> inputs) {
    final paths = destinations(into, newKey);
    final outputs = <String, Uint8List>{if (!project) ...into!.files};
    for (final e in paths.entries) {
      Json? doc;
      if (e.key == root) {
        for (final field in parameters) {
          final input = inputs[field.id];
          if (input == null || input == field.value.toString()) continue;
          dynamic parent = doc ??= source.read(root);
          for (final step in field.trail.take(field.trail.length - 1)) {
            parent = parent[step];
          }
          parent[field.trail.last] = field.parse(input);
        }
      }
      for (final link in index.uses[e.key] ?? const <Link>[]) {
        final next = paths[link.to];
        if (next != null && next != link.to) {
          link.retarget(doc ??= source.read(e.key), next);
        }
      }
      outputs[e.value] = doc == null
          ? source.files[e.key]!
          : encodeDocument(doc);
    }
    return Pack(project ? newKey : into!.key, outputs);
  }
}
