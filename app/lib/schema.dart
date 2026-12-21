import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'atlas.dart';

/// The schema generator uses local references even for registries. Their
/// enumerations are intentionally empty in schemas generated from a blank pack.
class Schemas {
  final Archive zip;
  final Json registry;
  final _roots = <String, Json>{};
  late final List<String> types = [for (final f in zip) f.name.split('.').first]
    ..sort();
  late final Map<String, Json> snippets = _snippets();

  Schemas(Uint8List data, [Uint8List? catalog])
    : zip = ZipDecoder().decodeBytes(data, verify: true),
      registry = catalog == null
          ? {}
          : jsonDecode(
              utf8.decode(
                ZipDecoder()
                    .decodeBytes(catalog, verify: true)
                    .findFile('registry.json')!
                    .content,
              ),
            );

  Json root(String type) => _roots.putIfAbsent(type, () {
    if (type.startsWith('snippet/')) return snippets[type] ?? {};
    final file = zip.findFile('$type.json');
    return file == null
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(file.content));
  });

  static String forPath(String path) => path.startsWith('snippet/')
      ? path.split('/').take(2).join('/')
      : path.split('/').first;

  Map<String, Json> _snippets() {
    final result = <String, Json>{};
    for (final type in types) {
      final document = root(type);
      final defs = document['definitions'] as Json;
      void visit(Json node) {
        final union = node['anyOf'];
        if (union is List &&
            union.length == 2 &&
            union[0]['type'] == 'object') {
          final ref = union[1][r'$ref'];
          const prefix = '#/definitions/enum-snippet-';
          if (ref is String && ref.startsWith(prefix)) {
            final name = 'snippet/${ref.substring(prefix.length)}';
            final inline = union[0] as Json;
            // Definitions contain the full object. A field can point back
            // to it via a local reference, including recursive definitions.
            if (inline['properties'] is Json || !result.containsKey(name)) {
              result[name] = {...inline, 'definitions': defs};
            }
          }
        }
        for (final key in ['anyOf', 'oneOf', 'allOf']) {
          for (final sub in node[key] ?? const []) {
            if (sub is Json) visit(sub);
          }
        }
        for (final sub in (node['properties'] as Json? ?? {}).values) {
          visit(sub);
        }
        if (node['items'] case final Json items) visit(items);
      }

      visit(document);
      for (final definition in defs.values) {
        visit(definition);
      }
    }
    return result;
  }

  static String kind(dynamic value) => switch (value) {
    Map() => 'object',
    List() => 'array',
    bool() => 'boolean',
    int() => 'integer',
    num() => 'number',
    null => 'null',
    _ => 'string',
  };

  static String description(Json node) {
    final text = node['description'] as String? ?? '';
    final lines = text.split('\n');
    return lines.length > 1
        ? lines.skip(1).takeWhile((v) => v.trim().isNotEmpty).join(' ').trim()
        : text;
  }

  static String _fancy(Json node) {
    final d = node['description'] as String? ?? '';
    return d.split('\n\n').last.split('\n').first.trim();
  }

  static String _key(Json node) =>
      (node['description'] as String? ?? '').split('\n').first;

  static const _registries = {
    'Biome Type': 'worldgen/biome',
    'Item Type': 'item',
    'Entity Type': 'entity_type',
    'Enchantment Type': 'enchantment',
    'Potion Effect Type': 'mob_effect',
    'Vanilla Structure': 'worldgen/structure',
    'Vanilla Structure Set': 'worldgen/structure_set',
    'Native Jigsaw Pool': 'worldgen/template_pool',
    'Structure': 'worldgen/structure',
  };

  static const _byRef = {
    'enum-block-filter': 'tags/block',
    'component-flag': 'component',
    'enum-iris-structure-placement': 'worldgen/structure',
    'loot-table-key': 'loot_table',
    'enum-vanilla-structure-or-prefix': 'worldgen/structure',
  };

  Json _decorate(Json node) {
    final field = _key(node), fancy = _fancy(node);
    final result = <String, dynamic>{...node};
    final tag = node['x-target'];
    if (node['type'] == 'string') {
      if (['fluid', 'deepFluid', 'seam'].contains(field) &&
          description(node).contains('fluid profile')) {
        result['x-fluid-profile'] = true;
      } else if (fancy == 'Block Type' ||
          field == 'block' ||
          field == 'finalState' ||
          ([
                'fluid',
                'deepFluid',
                'fluidBlock',
                'solid',
                'accent',
              ].contains(field) &&
              fancy == 'Text')) {
        result['x-block'] = true;
      }
      if (_registries.containsKey(fancy)) {
        result['x-registry'] = _registries[fancy];
      }
      if (field == 'attribute') result['x-registry'] = 'attribute';
      if (field == 'particle' || field == 'particleEffect') {
        result['x-registry'] = 'particle_type';
      }
      if (field == 'sound') result['x-registry'] = 'sound_event';
      if (field == 'forDimension') result['x-target'] = 'dimensions';
      if (field == 'map' && fancy == 'Text' && tag == null) {
        result['x-mask-binding'] = true;
      }
      if (field == 'color' || field.endsWith('Color') && field != 'dyeColor') {
        result['x-color'] = true;
      }
    } else if (node['type'] == 'array' &&
        node['items'] == null &&
        node['x-free'] != true) {
      final itemType = fancy == 'List of Integers'
          ? 'integer'
          : fancy == 'List of Numbers'
          ? 'number'
          : 'string';
      final itemName = fancy
          .replaceFirst(RegExp(r'^List( of |<)'), '')
          .replaceFirst(RegExp(r'[s>]$'), '');
      result['items'] = <String, dynamic>{
        'type': itemType,
        if (_registries.containsKey(itemName))
          'x-registry': _registries[itemName],
        if (fancy == 'List of Block Types' ||
            field.endsWith('ReplaceableBlocks') ||
            field == 'replaceableBlocks')
          'x-block': true,
      };
    } else if (node['type'] == 'object') {
      final properties = <String, dynamic>{...?node['properties'] as Json?};
      for (final extra in node['allOf'] ?? const []) {
        properties.addAll(extra['properties'] as Json? ?? {});
        if (_key(extra) == 'data') {
          properties['data'] = <String, dynamic>{
            'description': extra['description'],
            'type': 'object',
            'x-states': true,
            'additionalProperties': true,
          };
        }
      }
      if (properties.isNotEmpty) result['properties'] = properties;
      if (['blockFallbacks', 'remap', 'settings', 'colors'].contains(field)) {
        result['additionalProperties'] = <String, dynamic>{
          'type': 'string',
          if (field == 'blockFallbacks' || field == 'remap') 'x-block': true,
        };
        if (field == 'blockFallbacks' || field == 'remap') {
          result['x-block-keys'] = true;
        }
      }
    }
    if (!result.containsKey('default')) {
      final match = RegExp(r'\* Default Value is ([^\n]*)')
          .firstMatch(node['description'] ?? '');
      final text = match?[1]?.trim();
      if (text != null &&
          !text.startsWith('a default object') &&
          !text.startsWith('an empty list')) {
        final dynamic value = switch (node['type']) {
          'integer' => int.tryParse(text),
          'number' => num.tryParse(text),
          'boolean' => bool.tryParse(text),
          'string' when node['x-snippet'] == null => text,
          _ => null,
        };
        if (value != null && (value is! num || value.isFinite)) {
          result['default'] = value;
        }
      }
    }
    return result;
  }

  static const _number = <String, dynamic>{'type': 'number'};
  static const _curve = <Json>[
    {'type': 'number', 'x-label': 'Constant'},
    {
      'type': 'array',
      'x-label': 'Range',
      'items': _number,
      'minItems': 2,
      'maxItems': 2,
      'default': [0, 1],
    },
    {
      'type': 'array',
      'x-label': 'Keyframes',
      'items': {
        'type': 'array',
        'items': _number,
        'minItems': 2,
        'maxItems': 2,
        'default': [1, 1],
      },
      'default': [
        [0, 0],
        [1, 1],
      ],
    },
    {
      'type': 'object',
      'x-label': 'Min and max',
      'properties': {'min': _number, 'max': _number},
      'default': {'min': 0, 'max': 1},
    },
    {
      'type': 'object',
      'x-label': 'Curve',
      'properties': {
        'shape': {
          'type': 'string',
          'enum': [
            'linear',
            'smooth',
            'power',
            'sigmoid',
            'bell',
            'periodic',
            'sine',
          ],
        },
        'from': _number,
        'to': _number,
        'exponent': _number,
        'steepness': _number,
        'mid': _number,
        'width': _number,
        'periods': _number,
        'sharpness': _number,
      },
      'default': {'shape': 'linear', 'from': 0, 'to': 1},
    },
  ];
  static const freeTypes = [
    'string',
    'number',
    'boolean',
    'object',
    'array',
    'null',
  ];

  /// Flatten only the alternatives of this property. Children remain lazy,
  /// so recursive recipes and nested generators have no depth limit in the UI.
  List<Json> alternatives(String type, Json node) {
    final visited = <String>{};
    final rows = <Json>[];
    void add(Json raw) {
      final s = <String, dynamic>{...raw};
      final ref = s.remove(r'$ref') as String?;
      if (ref != null && ref.startsWith('#/definitions/')) {
        final name = ref.substring('#/definitions/'.length);
        if (name.startsWith('erz')) {
          s['x-target'] = name.substring(3);
          s['type'] = 'string';
        } else if (name.startsWith('enum-snippet-')) {
          s['x-target'] = 'snippet/${name.substring(13)}';
          s['x-snippet'] = true;
          s['type'] = 'string';
        } else if (_byRef.containsKey(name)) {
          s['type'] = 'string';
          s['x-registry'] = _byRef[name];
          if (name == 'enum-block-filter') s['x-block'] = true;
          if (name == 'enum-iris-structure-placement') {
            s['x-target'] = 'structures';
          }
        } else if (visited.add(name)) {
          final refNode = root(type)['definitions']?[name] as Json? ?? {};
          add({...refNode, ...s, 'x-definition': name});
          visited.remove(name);
          return;
        }
      }
      final options = s.remove('anyOf') ?? s.remove('oneOf');
      if (options is List && options.isNotEmpty) {
        if (options.every((o) => o.containsKey('const'))) {
          s['enum'] = [for (final o in options) o['const']];
          s['x-descriptions'] = <String, String>{
            for (final o in options) '${o['const']}': o['description'] ?? '',
          };
          s['type'] ??= kind(options.first['const']);
        } else {
          for (final alt in options.whereType<Json>()) {
            add({
              ...s,
              ...alt,
              if (s['description'] != null) 'description': s['description'],
            });
          }
          return;
        }
      }
      if (s['type'] case final List variants) {
        if (variants.join(',') == 'number,array,object') {
          for (final choice in _curve) {
            add({...s, ...choice});
          }
        } else {
          for (final kind in variants) {
            add({...s, 'type': kind});
          }
        }
        return;
      }
      if (s.containsKey('const')) s['type'] ??= kind(s['const']);
      if (s['enum'] case [final first, ...]) s['type'] ??= kind(first);
      if (s['type'] == null && s.containsKey('properties')) {
        s['type'] = 'object';
      }
      if (s['type'] == null) {
        for (final kind in freeTypes) {
          add({...s, 'type': kind, 'x-free': true});
        }
        return;
      }
      final decorated = _decorate(s);
      decorated['x-label'] ??= decorated['x-snippet'] == true
          ? 'Snippet'
          : decorated['x-target'] != null
          ? 'Reference'
          : decorated['type'] == 'object' &&
                decorated['properties']?['weight'] != null
          ? 'Weighted entry'
          : {
              'object': 'Object',
              'string': 'Text',
              'integer': 'Integer',
              'number': 'Number',
              'array': 'List',
              'boolean': 'Boolean',
              'null': 'Null',
            }[decorated['type']];
      if (!rows.any(
        (r) =>
            r['type'] == decorated['type'] &&
            r['x-label'] == decorated['x-label'] &&
            r['x-target'] == decorated['x-target'],
      )) {
        rows.add(decorated);
      }
    }

    add(node);
    return rows;
  }

  Json resolve(String type, Json node, [dynamic value]) {
    final options = choices(type, node);
    if (value != null || options.any((o) => o['x-free'] == true)) {
      final which = kind(value);
      for (final option in options) {
        final t = option['type'];
        if (t != which && !(which == 'integer' && t == 'number')) continue;
        if (option['x-label'] == 'Range' &&
            value is List &&
            value.firstOrNull is List) {
          continue;
        }
        if (option['x-label'] == 'Min and max' &&
            value is Map &&
            value.containsKey('shape')) {
          continue;
        }
        return option;
      }
    }
    return options.firstOrNull ?? <String, dynamic>{};
  }

  final _memo = Expando<List<Json>>();
  List<Json> choices(String type, Json node) =>
      _memo[node] ??= alternatives(type, node);

  Json property(Json parent, dynamic key) {
    final node = key is int
        ? parent['items']
        : parent['properties']?[key] ?? parent['additionalProperties'];
    return node is Json ? node : <String, dynamic>{};
  }

  Json at(String type, dynamic doc, List<dynamic> keys) {
    var schema = root(type);
    dynamic value = doc;
    for (final key in keys) {
      schema = property(resolve(type, schema, value), key);
      value = value[key];
    }
    return schema;
  }

  static dynamic copy(dynamic value) => jsonDecode(jsonEncode(value));

  dynamic initial(
    String type,
    Json node, {
    String? Function(String)? reference,
    Set<String> ancestors = const {},
  }) {
    final schema = node.containsKey('x-label')
        ? node
        : choices(type, node).first;
    if (schema.containsKey('const')) return schema['const'];
    if (schema['x-target'] case final String target) {
      final value = reference?.call(target);
      if (value != null) return value;
    }
    final options = schema['enum'] as List?;
    if (schema.containsKey('default') &&
        (options == null || options.contains(schema['default']))) {
      return copy(schema['default']);
    }
    if (options != null && options.isNotEmpty) return options.first;
    final name = schema['x-definition'] as String?;
    final cycle = name != null && ancestors.contains(name);
    final next = name == null ? ancestors : {...ancestors, name};
    dynamic child(Json s) =>
        initial(type, s, reference: reference, ancestors: next);
    switch (schema['type']) {
      case 'array':
        return <dynamic>[
          if (!cycle)
            for (var i = 0; i < (schema['minItems'] ?? 0); i++)
              child(property(schema, i)),
        ];
      case 'object':
        return <String, dynamic>{
          if (!cycle)
            for (final key in schema['required'] ?? const [])
              key: child(property(schema, key)),
        };
      case 'integer':
      case 'number':
        return 0.clamp(
          schema['minimum'] ?? -double.infinity,
          schema['maximum'] ?? double.infinity,
        );
      case 'boolean':
        return false;
      case 'null':
        return null;
      default:
        return schema['x-block'] == true ? 'minecraft:stone' : '';
    }
  }

  static dynamic parse(String text, String type, Json schema) {
    if (type == 'integer' || type == 'number') {
      final num? n = type == 'integer'
          ? int.tryParse(text)
          : num.tryParse(text);
      if (n == null || !n.isFinite) {
        throw FormatException('Enter a valid $type');
      }
      if (n < (schema['minimum'] ?? -double.infinity)) {
        throw FormatException('Minimum ${schema['minimum']}');
      }
      if (n > (schema['maximum'] ?? double.infinity)) {
        throw FormatException('Maximum ${schema['maximum']}');
      }
      return n;
    }
    if (text.length < (schema['minLength'] ?? 0)) {
      throw FormatException('Use at least ${schema['minLength']} characters');
    }
    if (text.length > (schema['maxLength'] ?? double.infinity)) {
      throw FormatException('Use at most ${schema['maxLength']} characters');
    }
    return text;
  }

  List<String> registryValues(Json node) {
    final name = node['x-registry'];
    if (name == 'component') {
      // @ComponentFlag declarations from Iris's mantle components.
      return const [
        'CARVED',
        'FLOATING_OBJECT',
        'JIGSAW',
        'OBJECT',
        'RIVER_HYDROLOGY',
      ];
    }
    return [
      for (final value in registry[name] ?? const [])
        if (name == 'tags/block') '#$value' else value,
    ];
  }

  Map<String, Set<String>> states(String block, Atlas atlas) {
    final name = block.split('[').first.replaceFirst(RegExp('^minecraft:'), '');
    final properties = registry['blocks']?[name] as Json?;
    if (properties == null) {
      return atlas.blocks.contains(name) ? atlas.properties(name) : {};
    }
    return {
      for (final e in properties.entries) e.key: Set<String>.from(e.value),
    };
  }
}
