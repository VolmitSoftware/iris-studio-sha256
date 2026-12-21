import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'atlas.dart';
import 'pack.dart';
import 'resources.dart';

enum ExportKind { validate, package, datapack }

class ExportRequest {
  final ExportKind kind;
  final bool minify, objects;
  final String version, mode, namespace;
  const ExportRequest(
    this.kind, {
    this.minify = true,
    this.objects = true,
    this.version = '26.4.1',
    this.mode = 'overworld',
    this.namespace = 'iris_export',
  });

  List<String> get arguments {
    if (kind == ExportKind.datapack &&
        (!['26.3', '26.4.1'].contains(version) ||
            !['overworld', 'dimension', 'preset'].contains(mode) ||
            !identifier.hasMatch(namespace))) {
      throw const FormatException('Check the datapack target and namespace.');
    }
    return [
      kind.name,
      if (kind == ExportKind.package) '$minify',
      if (kind == ExportKind.datapack) ...[
        version,
        mode,
        namespace,
        '$objects',
      ],
    ];
  }

  String filename(String key) =>
      kind == ExportKind.package ? '$key.iris' : '$key-$version-$mode.zip';
}

class ExportResult {
  final Json report;
  final Uint8List? product;
  ExportResult(this.report, this.product);
  List<String> get errors => List<String>.from(report['errors']);
  List<String> get warnings => List<String>.from(report['warnings']);
  List<Json> get diagnostics => List<Json>.from(report['diagnostics'] ?? []);
}

/// Preserve resources with indirect lookups (including snippets and pack mods).
/// Author notes and editor files remain available in the full ZIP and Git bundle.
Pack distributionFiles(ResourceIndex index) {
  final pack = index.pack;
  final selected = index.dependencies(pack.dimension);
  const always = {
    'blocks',
    'expressions',
    'image-maps',
    'images',
    'mods',
    'snippet',
    'procedural',
    'caves',
  };
  final pending = [
    for (final path in index.files)
      if (always.contains(path.split('/').first)) path,
  ];
  while (pending.isNotEmpty) {
    final file = pending.removeLast();
    if (selected.add(file)) {
      for (final link in index.uses[file] ?? const <Link>[]) {
        pending.add(link.to);
      }
    }
  }
  return Pack(pack.key, {
    for (final e in pack.files.entries)
      if (selected.contains(e.key)) e.key: e.value,
  });
}

class _Folder {
  final directories = <String, _Folder>{};
  final files = <String, Uint8List>{};

  void add(String path, Uint8List bytes) {
    final parts = path.split('/');
    var cursor = this;
    for (final dir in parts.take(parts.length - 1)) {
      if (cursor.files.containsKey(dir)) {
        throw FormatException('File and folder share a path in $path');
      }
      cursor = cursor.directories.putIfAbsent(dir, _Folder.new);
    }
    if (cursor.directories.containsKey(parts.last)) {
      throw FormatException('File and folder share a path in $path');
    }
    cursor.files[parts.last] = bytes;
  }

  Digest write(_GitPack pack) {
    // Git sorts tree entries as raw UTF-8 with a trailing slash on folders.
    final entries =
        <({Uint8List key, String name, Digest id, String mode})>[
          for (final e in directories.entries)
            (
              key: utf8.encode('${e.key}/'),
              name: e.key,
              id: e.value.write(pack),
              mode: '40000',
            ),
          for (final e in files.entries)
            (
              key: utf8.encode(e.key),
              name: e.key,
              id: pack.add(3, 'blob', e.value),
              mode: '100644',
            ),
        ]..sort((a, b) {
          for (int i = 0; i < a.key.length && i < b.key.length; i++) {
            if (a.key[i] != b.key[i]) return a.key[i] - b.key[i];
          }
          return a.key.length - b.key.length;
        });
    final bytes = BytesBuilder(copy: false);
    for (final entry in entries) {
      bytes.add(utf8.encode('${entry.mode} ${entry.name}\x00'));
      bytes.add(entry.id.bytes);
    }
    return pack.add(2, 'tree', bytes.takeBytes());
  }
}

/// A self-contained Git bundle v2 with one root commit and no prerequisites.
/// No remote, author credentials or workspace repository is accessed.
Uint8List gitHandoff(Pack pack, {DateTime? at}) {
  final out = _GitPack();
  final tree = _Folder();
  for (final file in pack.files.entries) {
    tree.add(file.key, file.value);
  }
  final root = tree.write(out);
  final seconds = (at ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final identity = 'Iris Studio <studio@localhost> $seconds +0000';
  final commit = out.add(
    1,
    'commit',
    utf8.encode(
      'tree $root\nauthor $identity\ncommitter $identity\n\nExport ${pack.key}\n',
    ),
  );
  final data = out.bytes.takeBytes();
  ByteData.sublistView(data).setUint32(8, out.ids.length);
  return (BytesBuilder(copy: false)
        ..add(
          utf8.encode(
            '# v2 git bundle\n$commit refs/heads/main\n$commit HEAD\n\n',
          ),
        )
        ..add(data)
        ..add(sha1.convert(data).bytes))
      .takeBytes();
}

class _GitPack {
  final bytes = BytesBuilder()
    ..add(utf8.encode('PACK'))
    ..add([0, 0, 0, 2, 0, 0, 0, 0]);
  final ids = <String>{};
  Digest add(int type, String name, Uint8List content) {
    final header = utf8.encode('$name ${content.length}\x00');
    final id = sha1.convert(
      (BytesBuilder(copy: false)
            ..add(header)
            ..add(content))
          .takeBytes(),
    );
    if (!ids.add(id.toString())) return id;
    int size = content.length;
    int part = (type << 4) | (size & 15);
    size >>= 4;
    while (size > 0) {
      bytes.addByte(part | 128);
      part = size & 127;
      size >>= 7;
    }
    bytes.addByte(part);
    bytes.add(ZLibEncoder().encodeBytes(content));
    return id;
  }
}
