import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'atlas.dart';

class Schemas {
  final Archive zip;
  final _roots = <String, Json>{};
  Schemas(Uint8List data) : zip = ZipDecoder().decodeBytes(data, verify: true);
  List<String> get types =>
      [for (final f in zip) f.name.split('.').first]..sort();
  Json root(String type) => _roots.putIfAbsent(type, () {
    final file = zip.findFile('$type.json');
    return file == null
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(file.content));
  });

  Json resolve(String type, Json node, [dynamic value]) {
    final ref = node[r'$ref'];
    final resolved = <String, dynamic>{...node};
    if (ref is String && ref.startsWith('#/definitions/')) {
      final def = root(type)['definitions']?[ref.split('/').last];
      if (def is Json) resolved.addAll(def);
    }
    final choices = resolved['anyOf'] ?? resolved['oneOf'];
    if (choices is List && choices.isNotEmpty) {
      final options = choices.whereType<Json>().map(
        (o) => resolve(type, o, value),
      );
      final match = value == null
          ? null
          : options.where((e) => e['type'] == kind(value)).firstOrNull;
      resolved.addAll(match ?? options.firstOrNull ?? {});
    }
    return resolved;
  }

  static String kind(dynamic value) => switch (value) {
    Map() => 'object',
    List() => 'array',
    bool() => 'boolean',
    int() => 'integer',
    num() => 'number',
    _ => 'string',
  };

  dynamic initial(String type, Json node, [int depth = 0]) {
    final schema = resolve(type, node);
    if (schema.containsKey('const')) return schema['const'];
    if (schema['default'] != null) return schema['default'];
    if (schema['enum'] case [final first, ...]) return first;
    switch (schema['type']) {
      case 'array':
        return <dynamic>[];
      case 'object':
        return <String, dynamic>{
          if (depth < 3)
            for (final key in schema['required'] ?? [])
              key: initial(
                type,
                schema['properties']?[key] ?? <String, dynamic>{},
                depth + 1,
              ),
        };
      case 'integer':
      case 'number':
        return schema['minimum'] ?? 0;
      case 'boolean':
        return false;
      default:
        return '';
    }
  }

  static dynamic parse(String text, String type, Json schema) {
    final num? n = type == 'integer' ? int.tryParse(text) : num.tryParse(text);
    if (type == 'integer' || type == 'number') {
      if (n == null || !n.isFinite) {
        throw FormatException('Enter a valid $type');
      }
      if (n < (schema['minimum'] ?? -double.infinity) ||
          n > (schema['maximum'] ?? double.infinity)) {
        throw FormatException('Value outside the allowed range');
      }
      return n;
    }
    if (text.length < (schema['minLength'] ?? 0)) {
      throw FormatException('Use at least ${schema['minLength']} characters');
    }
    return text;
  }
}
