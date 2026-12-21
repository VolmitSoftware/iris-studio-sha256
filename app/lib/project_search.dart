import 'dart:convert';
import 'dart:typed_data';

import 'pack.dart';

/// Index existing settings separately from optional schema properties.
/// Each immutable file can reuse its entries across draft revisions.
class ProjectSearch {
  final _cache = Expando<List<SettingHit>>();
  static final _separator = RegExp(r'[\s._/\-›:#]+');
  static String normalize(String text) {
    final trimmed = text.trim();
    if (trimmed.startsWith('-') && num.tryParse(trimmed) != null) {
      return trimmed;
    }
    return trimmed.toLowerCase().replaceAll(_separator, '');
  }

  static int rank(String field, String query) {
    final key = normalize(field);
    if (key == query) return 0;
    if (key.startsWith(query)) return 1;
    return key.contains(query) ? 2 : -1;
  }

  List<SettingHit> _settings(Uint8List bytes) {
    final cached = _cache[bytes];
    if (cached != null) return cached;
    final hits = <SettingHit>[];
    final trail = <dynamic>[];
    void visit(dynamic node) {
      if (trail.isNotEmpty) {
        final value = node is Map || node is List ? '' : '$node';
        hits.add(SettingHit(List.of(trail), value));
      }
      if (node is Map) {
        for (final entry in node.entries) {
          trail.add(entry.key);
          visit(entry.value);
          trail.removeLast();
        }
      } else if (node is List) {
        for (final (i, value) in node.indexed) {
          trail.add(i);
          visit(value);
          trail.removeLast();
        }
      }
    }

    try {
      visit(jsonDecode(utf8.decode(bytes)));
    } on FormatException {
      // An unreadable document is still a file result.
    }
    return _cache[bytes] = hits;
  }

  Iterable<({String file, SettingHit hit, int rank})> find(
    Pack source,
    Iterable<String> files,
    String text,
  ) sync* {
    final query = normalize(text);
    if (query.isEmpty) return;
    for (final file in files) {
      if (!file.endsWith('.json')) continue;
      final bytes = source.files[file];
      if (bytes == null) continue;
      for (final hit in _settings(bytes)) {
        final score = hit.score(query);
        if (score >= 0) yield (file: file, hit: hit, rank: score);
      }
    }
  }
}

class SettingHit {
  final List<dynamic> steps;
  final String value;
  SettingHit(this.steps, this.value);
  late final String label = steps
      .map((v) => v is int ? '#${v + 1}' : v)
      .join(' › ');
  late final String _key = ProjectSearch.normalize(
    steps.last is int ? '#${steps.last + 1}' : '${steps.last}',
  );
  late final String _value = ProjectSearch.normalize(value);
  late final String _path = ProjectSearch.normalize(label);
  int score(String query) {
    if (_key == query) return 0;
    if (_value == query) return 1;
    if (_key.startsWith(query)) return 2;
    if (_key.contains(query) || _value.contains(query)) return 3;
    return _key.isNotEmpty && query.endsWith(_key) && _path.endsWith(query)
        ? 4
        : -1;
  }
}
