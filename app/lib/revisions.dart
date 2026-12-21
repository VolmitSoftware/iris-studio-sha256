import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'atlas.dart';
import 'pack.dart';

/// The pack stays exportable as-is. This journal only holds file contents
/// needed to travel away from the currently saved revision.
class RevisionJournal {
  final _hashes = Expando<String>();
  final _encoded = Expando<String>();
  final _dates = Expando<String>();
  final Map<Pack, String> named = {};
  final _changes = Expando<Expando<List<String>>>();

  String date(Pack version) =>
      _dates[version] ??= DateTime.now().toUtc().toIso8601String();
  String timestamp(Pack version) =>
      DateTime.parse(date(version)).toLocal().toString().substring(0, 19);
  String _hash(Uint8List data) =>
      _hashes[data] ??= sha256.convert(data).toString();
  String _fingerprint(Pack source) {
    final paths = source.files.keys.toList()..sort();
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              source.key,
              for (final p in paths) [p, _hash(source.files[p]!)],
            ]),
          ),
        )
        .toString();
  }

  List<String> changed(Pack from, Pack to) {
    if (identical(from, to)) return const [];
    final cached = _changes[from] ??= Expando<List<String>>();
    if (cached[to] case final result?) return result;
    final result = <String>[];
    for (final path in {...from.files.keys, ...to.files.keys}) {
      final a = from.files[path], b = to.files[path];
      if (identical(a, b)) continue;
      if (a == null ||
          b == null ||
          a.length != b.length ||
          _hash(a) != _hash(b)) {
        result.add(path);
      }
    }
    result.sort();
    cached[to] = result;
    return result;
  }

  String encode(History history) {
    final head = history.current;
    final objects = <String, String>{};
    final current = <String, String>{};
    final versions = history.versions;
    String? store(String path, Uint8List? bytes) {
      if (bytes == null) return null;
      final id = _hash(bytes);
      final same = head.files[path];
      if (same != null && _hash(same) == id) {
        current[id] = path;
      } else {
        objects.putIfAbsent(id, () => _encoded[bytes] ??= base64Encode(bytes));
      }
      return id;
    }

    Json entry(Pack version, Pack parent) => {
      'key': version.key,
      'time': date(version),
      'label': ?named[version],
      'files': {
        for (final path in changed(parent, version))
          path: store(path, version.files[path]),
      },
    };
    final separate = named.keys.where((v) => !versions.contains(v));
    return jsonEncode({
      'format': 1,
      'index': history.index,
      if (versions.length > 1 || named.isNotEmpty) 'head': _fingerprint(head),
      'entries': [
        for (final (i, v) in versions.indexed)
          entry(
            v,
            i == history.index
                ? head
                : versions[i < history.index ? i + 1 : i - 1],
          ),
      ],
      'bookmarks': [for (final v in separate) entry(v, head)],
      'objects': objects,
      'current': current,
    });
  }

  /// Reject a stale journal after an interrupted write. Never overwrite a
  /// valid draft with an unrelated historical snapshot.
  History restore(Pack source, String? data) {
    final result = History(source);
    if (data == null || data.isEmpty) {
      date(source);
      return result;
    }
    final doc = jsonDecode(data) as Json;
    final entries = doc['entries'] as List;
    final cursor = doc['index'] as int;
    final saved = doc['bookmarks'] as List;
    if (doc['format'] != 1 ||
        cursor < 0 ||
        cursor >= entries.length ||
        ((entries.length > 1 || saved.isNotEmpty || doc.containsKey('head')) &&
            doc['head'] != _fingerprint(source))) {
      throw const FormatException('Saved revisions do not match this draft.');
    }
    final content = <String, Uint8List>{};
    final labels = <Pack, String>{};
    Uint8List read(String id) => content.putIfAbsent(id, () {
      final path = doc['current'][id];
      final bytes = path == null
          ? base64Decode(doc['objects'][id] as String)
          : source.files[path];
      if (bytes == null || _hash(bytes) != id) {
        throw const FormatException('Invalid revision contents.');
      }
      return bytes;
    });
    Pack rebuild(Json entry, Pack parent, {bool active = false}) {
      final delta = entry['files'] as Json;
      final key = entry['key'] as String;
      if (active && (key != parent.key || delta.isNotEmpty)) {
        throw const FormatException('Invalid active revision.');
      }
      final files = active ? parent.files : Map.of(parent.files);
      for (final e in delta.entries) {
        if (e.value == null) {
          files.remove(e.key);
        } else {
          files[e.key] = read(e.value);
        }
      }
      final value = active ? parent : Pack(key, files);
      if (!value.files.containsKey(value.dimension)) {
        throw const FormatException('Missing revision dimension.');
      }
      _dates[value] = DateTime.parse(entry['time']).toUtc().toIso8601String();
      if (entry['label'] is String) labels[value] = entry['label'];
      return value;
    }

    rebuild(entries[cursor], source, active: true);
    final all = List<Pack>.filled(entries.length, source);
    for (int i = cursor - 1; i >= 0; i--) {
      all[i] = rebuild(entries[i], all[i + 1]);
    }
    for (int i = cursor + 1; i < entries.length; i++) {
      all[i] = rebuild(entries[i], all[i - 1]);
    }
    for (final record in saved) {
      rebuild(record, source);
    }
    result.versions
      ..clear()
      ..addAll(all);
    result.index = cursor;
    named
      ..clear()
      ..addAll(labels);
    return result;
  }
}
