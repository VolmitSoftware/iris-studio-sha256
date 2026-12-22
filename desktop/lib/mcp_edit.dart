part of 'mcp_workspace.dart';

List<String> _pointer(String pointer) {
  if (pointer.isEmpty) return [];
  if (!pointer.startsWith('/') || RegExp(r'~(?![01])').hasMatch(pointer)) {
    throw const FormatException('Use a JSON Pointer beginning with /.');
  }
  return pointer
      .substring(1)
      .split('/')
      .map((s) => s.replaceAll('~1', '/').replaceAll('~0', '~'))
      .toList();
}

String _encodePointer(List<dynamic> path) => path
    .map((s) => '/${s.toString().replaceAll('~', '~0').replaceAll('/', '~1')}')
    .join();

int _slot(List list, String field, {bool add = false}) {
  if (add && field == '-') return list.length;
  final i = int.tryParse(field);
  if (i == null || '$i' != field || i < 0 || i >= list.length + (add ? 1 : 0)) {
    throw FormatException('Invalid list index $field.');
  }
  return i;
}

({dynamic value, List<dynamic> trail}) _walk(
  dynamic value,
  List<String> parts,
) {
  final trail = <dynamic>[];
  for (final field in parts) {
    if (value is List) {
      final i = _slot(value, field);
      trail.add(i);
      value = value[i];
    } else if (value is Json && value.containsKey(field)) {
      trail.add(field);
      value = value[field];
    } else {
      throw FormatException('Missing field $field.');
    }
  }
  return (value: value, trail: trail);
}

Iterable<Json> _diagnostics(ResourceIndex index) sync* {
  for (final error in [true, false]) {
    for (final message in error ? index.exportErrors : index.warnings) {
      final broken = index.broken[message], loc = index.locations[message];
      final path =
          broken?.from ?? loc?.file ?? index.pack.health.heightIssues[message];
      yield {
        'severity': error ? 'error' : 'warning',
        'message': message,
        'path': ?path,
        'pointer': _encodePointer(broken?.trail ?? loc?.trail ?? []),
      };
    }
  }
}

extension _Edits on McpWorkspace {
  String _target(String file) {
    checkPath(file);
    if (!allowed(file) || !RegExp(r'^[a-z0-9_./-]+$').hasMatch(file)) {
      throw const FormatException('Choose a valid Iris resource path.');
    }
    return file;
  }

  Pack _stage(Pack pack, List changes) {
    if (changes.isEmpty || changes.length > 256) {
      throw const FormatException('Send 1 to 256 changes in one edit.');
    }
    for (final change in changes.cast<Json>()) {
      final file = _target(change['path']), op = change['op'];
      final exists = pack.files.containsKey(file);
      if ((op == 'create') == exists) {
        throw FormatException(
          exists ? 'Resource already exists.' : 'Missing resource $file.',
        );
      }
      switch (op) {
        case 'rename':
        case 'duplicate':
          if (file == pack.dimension && op == 'rename') {
            throw const FormatException('Keep the main dimension.');
          }
          final dest = _target(change['to']);
          pack = inspector
              .index(pack)
              .rename(file, dest, duplicate: op == 'duplicate');
        case 'delete':
          if (file == pack.dimension) {
            throw const FormatException('Keep the main dimension.');
          }
          pack = pack.remove(file);
        case 'create':
        case 'write':
          final value = change['value'];
          if (file.endsWith('.json')) {
            if (value is! Json) {
              throw const FormatException('JSON resources must be objects.');
            }
            pack = pack.write(file, value);
          } else if (file.endsWith('.iob') && value is Json) {
            if (value['size'] case [final int w, final int h, final int d]
                when value['voxels'] is List) {
              if (exists && FixedObject.read(pack.files[file]!).tiles != 0) {
                throw const FormatException(
                  'Writing voxels would discard tile data. Supply complete IOB bytes.',
                );
              }
              final cells = (value['voxels'] as List).map((v) {
                if (v
                    case [
                      final int x,
                      final int y,
                      final int z,
                      final String block,
                    ]
                    when block.isNotEmpty) {
                  return (x: x, y: y, z: z, block: block);
                }
                throw const FormatException('Use [x,y,z,block] per voxel.');
              });
              pack = pack.write(file, encodeFixedObject(w, h, d, cells));
            } else {
              throw const FormatException(
                'Supply size and voxels, or complete IOB bytes.',
              );
            }
          } else {
            if (value is! String) {
              throw const FormatException('Supply base64 bytes.');
            }
            final data = base64Decode(value);
            if (file.endsWith('.png')) {
              PngSource(data);
            } else {
              FixedObject.read(data);
            }
            pack = pack.write(file, data);
          }
        case 'add':
        case 'replace':
        case 'remove':
          if (!file.endsWith('.json')) {
            throw const FormatException('Patches require JSON.');
          }
          final parts = _pointer(change['pointer']);
          if (parts.isEmpty) {
            throw const FormatException('Use write for the whole document.');
          }
          final field = parts.removeLast();
          final doc = pack.read(file);
          final parent = _walk(doc, parts).value;
          final value = change['value'];
          if (op != 'remove' && !change.containsKey('value')) {
            throw const FormatException('Missing value.');
          }
          if (parent is List) {
            final i = _slot(parent, field, add: op == 'add');
            if (op == 'remove') {
              parent.removeAt(i);
            } else if (op == 'add') {
              parent.insert(i, value);
            } else {
              parent[i] = value;
            }
          } else if (parent is Json) {
            if (op != 'add' && !parent.containsKey(field)) {
              throw FormatException('Missing key $field.');
            }
            if (op == 'remove') {
              parent.remove(field);
            } else {
              parent[field] = value;
            }
          } else {
            throw const FormatException('Choose a key in an object or list.');
          }
          pack = pack.write(file, doc);
        default:
          throw const FormatException('Unknown edit operation.');
      }
    }
    return pack;
  }

  Future<Json> _edit(String name, Json args, Pack pack) async {
    final apply = draft.edit;
    final dry = args['dryRun'] == true;
    if (!dry && apply == null) {
      throw const FormatException('Read-only session. Edit draft is disabled.');
    }
    if (args['revision'] != revision(pack)) {
      throw const FormatException('Send the current project revision.');
    }
    final next = switch (name) {
      'iris_edit' => _stage(pack, args['changes']),
      'iris_undo' when _undo?.$2 == pack => _undo!.$1,
      'iris_redo' when _redo?.$1 == pack => _redo!.$2,
      _ => throw const FormatException(
        'No matching agent edit for this revision.',
      ),
    };
    final diagnostics = inspector.index(next);
    final newErrors = diagnostics.exportErrors.difference(
      draft.index().exportErrors,
    );
    final changes = [
      for (final path in {...pack.files.keys, ...next.files.keys})
        if (!identical(next.files[path], pack.files[path])) path,
    ];
    final result = <String, dynamic>{
      'changed': changes,
      'newErrors': newErrors.take(50).toList(),
      'errors': diagnostics.exportErrors.length,
      'warnings': diagnostics.warnings.length,
    };
    if (dry) return {...result, 'revision': revision(pack), 'applied': false};
    if (name == 'iris_edit' && newErrors.isNotEmpty) {
      throw FormatException('Draft unchanged. ${newErrors.take(5).join("\n")}');
    }
    final failure = await apply!(pack, next);
    if (name == 'iris_undo') {
      _redo = _undo;
      _undo = null;
    } else {
      _undo = (pack, next);
      _redo = null;
    }
    return {
      ...result,
      'revision': revision(next),
      'applied': true,
      if (failure != null)
        'saveWarning': 'In memory only. Use Unsaved in Studio to retry.',
    };
  }
}
