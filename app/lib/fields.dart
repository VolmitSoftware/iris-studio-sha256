part of 'studio.dart';

/// Bind a specialist inspector to a nested object. The trail is replayed on
/// a fresh revision on commit, so independent fields never replace a sibling.
class _Fields {
  final _Studio app;
  final Json doc;
  final String file;
  final List<dynamic> trail;
  final String prefix;
  final void Function(Json)? initialize;
  _Fields(
    this.app,
    this.doc, {
    this.trail = const [],
    String? file,
    this.prefix = '',
    this.initialize,
  }) : file = file ?? app.path;
  _Fields child(dynamic key, {String? prefix}) => _Fields(
    app,
    doc,
    file: file,
    initialize: initialize,
    trail: [...trail, key],
    prefix: prefix ?? this.prefix,
  );
  dynamic get object {
    dynamic v = doc;
    for (final key in trail) {
      if (v is Map) {
        v = v[key];
      } else if (v is List && key is int && key >= 0 && key < v.length) {
        v = v[key];
      } else {
        return null;
      }
    }
    return v;
  }

  dynamic get(String field, [dynamic fallback]) {
    final v = object;
    return v is Map ? v[field] ?? fallback : fallback;
  }

  String name(String field) => prefix.isEmpty ? field : '$prefix $field';
  void update(void Function(Json) write) {
    app.mutate((d) {
      initialize?.call(d);
      dynamic v = d;
      for (final key in trail) {
        if (v is Json) {
          v = v.putIfAbsent(key, () => <String, dynamic>{});
        } else if (v is List && key is int && key >= 0 && key < v.length) {
          v = v[key];
        } else {
          throw FormatException('Open $file in Settings to edit this value.');
        }
      }
      if (v is! Json) {
        throw FormatException('Open the linked value in Settings.');
      }
      write(v);
    }, resource: file);
  }

  void set(String field, dynamic value) => update((d) {
    if (value == null) {
      d.remove(field);
    } else {
      d[field] = value;
    }
  });
  void open([dynamic field]) =>
      app.openResource(file, trail: [...trail, ?field]);
  void append(String field, Object value) => update((d) {
    final list = d.putIfAbsent(field, () => <dynamic>[]);
    if (list is! List) throw FormatException('Expected a list at $field');
    list.add(value);
  });
  void removeAt(String field, int i) => update((d) {
    final list = d[field] as List;
    list.removeAt(i);
    if (list.isEmpty) d.remove(field);
  });
  Widget number(
    String key,
    num fallback, {
    String? title,
    num? min,
    num? max,
    bool decimal = true,
    double width = 120,
  }) => app.inspectorField(
    name(key),
    get(key, fallback),
    (v) => set(key, v),
    title: title ?? words(key),
    decimal: decimal,
    min: min,
    max: max,
    width: width,
  );
  Widget text(
    String key, {
    String? title,
    String fallback = '',
    bool inline = false,
  }) => app.inspectorField(
    name(key),
    get(key, fallback),
    (v) => set(key, v),
    title: title ?? words(key),
    inline: inline,
  );
  Widget toggle(String key, [bool fallback = false, String? title]) => Checkbox(
    label: title ?? words(key),
    value: get(key, fallback) == true,
    onChanged: (v) => set(key, v),
  );
  Widget choice(
    String key,
    String fallback,
    Iterable<String> values, {
    String? title,
  }) => app.enumRow(
    name(key),
    '${get(key, fallback)}',
    values,
    (s) => set(key, s),
    title: title ?? words(key),
  );
  Widget reference(
    String key,
    String type, {
    String? title,
    bool optional = true,
  }) {
    final value = '${get(key, '')}';
    final path = targetPath(type, value);
    return Row(
      spacing: 2,
      children: [
        Expanded(
          child: app.rowItem(
            'Choose ${name(key)}',
            () => app.pickValue(
              title ?? words(key),
              value,
              [
                for (final f in app.index.targets(type))
                  _Option(referenceKey(type, f), f, f),
              ],
              (s) => set(key, s),
              custom: true,
              type: type,
              create: () => app.newResource(
                type: type,
                linked: (next, keyValue) {
                  dynamic root = next.read(file);
                  initialize?.call(root);
                  dynamic holder = root;
                  for (final k in trail) {
                    if (holder is Json) {
                      holder.putIfAbsent(k, () => <String, dynamic>{});
                    }
                    holder = holder[k];
                  }
                  holder[key] = keyValue;
                  app.change(() => app.history!.edit(next.write(file, root)));
                },
              ),
            ),
            text: title ?? words(key),
            trailing: Container(
              constraints: const BoxConstraints(maxWidth: 140),
              child: label(
                value.isEmpty ? 'Choose' : value,
                color: app.paint.link,
                size: 12,
              ),
            ),
          ),
        ),
        if (path != null && app.pack.files.containsKey(path))
          tool(
            'Open $value',
            () => app.openResource(path),
            icon: ArcaneIcon.externalLink,
          ),
        if (optional && value.isNotEmpty)
          tool('Clear ${name(key)}', () => set(key, null), icon: ArcaneIcon.x),
      ],
    );
  }

  Widget style(
    String key, {
    String? title,
    String fallback = 'SIMPLEX',
    num zoom = 1,
  }) {
    final raw = get(key);
    if (raw is String) {
      return app.rowItem(raw, () => app.openResource('$raw.json'), text: raw);
    }
    final linked = child(key);
    final id = '${linked.get('style', fallback)}';
    return stack([
      Row(
        spacing: 3,
        children: [
          Expanded(
            child: app.rowItem(
              'Choose ${name(key)}',
              () => app.chooseNoise(
                id,
                (value) => linked.update((d) {
                  d['style'] = value;
                  if (raw == null && zoom != 1) d['zoom'] = zoom;
                }),
              ),
              text: id,
              height: 39,
              tip: title ?? words(key),
              leading: app.noiseAtlas.archive.findFile(id) != null
                  ? Image.memory(
                      app.noiseAtlas.icon(id),
                      width: 33,
                      height: 33,
                      alt: '$id sample',
                    )
                  : null,
              trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
            ),
          ),
          if (raw is Json)
            tool('Edit ${name(key)}', () => open(key), icon: ArcaneIcon.pencil),
          if (raw != null)
            tool(
              'Clear ${name(key)}',
              () => set(key, null),
              icon: ArcaneIcon.x,
            ),
        ],
      ),
      if (raw is Json)
        child(key, prefix: name(key)).number(
          'zoom',
          zoom,
          min: .00001,
          title: '${title ?? words(key)} zoom',
        ),
    ], gap: 4);
  }

  Widget block(
    String key,
    String fallback, {
    String? title,
    bool data = false,
  }) {
    final id = '${get(key, fallback)}';
    final props = data && get('data') is Json
        ? {for (final e in (get('data') as Json).entries) e.key: '${e.value}'}
        : app.inlineStates(id);
    return app.rowItem(
      'Choose ${name(key)}',
      () => app.browse(
        (raw) {
          final block =
              raw.contains(':') ||
                  app.index.byType['blocks']?.contains('blocks/$raw.json') ==
                      true
              ? raw
              : 'minecraft:$raw';
          update((d) {
            d[key] = data ? block : '$block${app.stateSuffix(app.state)}';
            if (data) {
              if (app.state.isEmpty) {
                d.remove('data');
              } else {
                d['data'] = Map.of(app.state);
              }
            }
          });
        },
        id,
        props,
      ),
      text: title ?? id.split(':').last,
      leading: app.blockIcon(id, 32, props),
      height: 40,
      tip: id,
      trailing: ArcaneIcon.pencil(size: IconSize.xs),
    );
  }
}

extension _FieldGroups on _Fields {
  Json schema(String field) {
    final s = app.widget.schemas;
    final type = Schemas.forPath(file);
    Json node = s.root(type);
    dynamic current = doc;
    for (final step in [...trail, field]) {
      node = s.property(s.resolve(type, node, current), step);
      current = current is Map
          ? current[step]
          : current is List && step is int && step >= 0 && step < current.length
          ? current[step]
          : null;
    }
    return s.resolve(type, node, current);
  }

  Widget numeric(
    String key,
    num fallback, {
    String? title,
    double width = 125,
  }) {
    final spec = schema(key);
    return number(
      key,
      fallback,
      title: title,
      min: spec['minimum'],
      max: spec['maximum'],
      decimal: spec['type'] != 'integer',
      width: width,
    );
  }

  Widget pair(
    String key,
    List<num> fallback, {
    num? min,
    num? max,
    bool decimal = false,
    String? title,
  }) {
    final raw = get(key);
    final value = raw is List && raw.length == 2 && raw.every((v) => v is num)
        ? raw
        : fallback;
    Widget half(int i) => app.inspectorField(
      name('$key ${i == 0 ? "min" : "max"}'),
      value[i],
      (v) => update((d) {
        final old = d[key];
        final next = <dynamic>[
          ...(old is List && old.length == 2 ? old : fallback),
        ];
        next[i] = v;
        d[key] = next;
      }),
      min: min,
      max: max,
      decimal: decimal,
      title: i == 0 ? 'Min' : 'Max',
      width: 31,
    );
    return stack([
      label(title ?? words(key), size: 12, muted: true),
      Row(
        spacing: 7,
        children: [
          Expanded(child: half(0)),
          Expanded(child: half(1)),
        ],
      ),
      if (value[0] > value[1]) hint('Minimum exceeds maximum.'),
    ], gap: 3);
  }

  /// Add an item from an existing registry or create it alongside its owner.
  void addReference(
    String key,
    String type, {
    String? title,
    bool unique = true,
    Object Function(String)? wrap,
  }) {
    void add(Json d, String s) {
      final list = d.putIfAbsent(key, () => <dynamic>[]);
      if (list is! List) throw FormatException('Expected a list at $key.');
      if (!unique || !list.contains(s)) list.add(wrap?.call(s) ?? s);
    }

    app.pickValue(
      title ?? words(key),
      '',
      [
        for (final path in app.index.targets(type))
          _Option(referenceKey(type, path), path, path),
      ],
      (s) => update((d) => add(d, s)),
      type: type,
      custom: true,
      create: () => app.newResource(
        type: type,
        linked: (next, s) {
          final root = next.read(file);
          initialize?.call(root);
          dynamic target = root;
          for (final step in trail) {
            if (target is Json) {
              target.putIfAbsent(step, () => <String, dynamic>{});
            }
            target = target[step];
          }
          add(target, s);
          app.change(() => app.history!.edit(next.write(file, root)));
        },
      ),
    );
  }

  Widget references(
    String key,
    String type, {
    String? title,
    bool allowEmpty = false,
    String? single,
  }) {
    final values = get(key);
    return stack([
      Row(
        children: [
          Expanded(child: app.group(title ?? words(key))),
          tool(
            'Add ${name(key)}',
            () => addReference(key, type, title: title),
            icon: ArcaneIcon.plus,
          ),
          if (allowEmpty)
            tool(
              'Clear ${name(key)}',
              () => set(key, <String>[]),
              icon: ArcaneIcon.x,
            ),
        ],
      ),
      if (values is List)
        for (final (i, v) in values.indexed)
          Row(
            children: [
              Expanded(
                child: app.rowItem(
                  'Edit ${name(key)} ${i + 1}',
                  () => open(key),
                  text: '$v',
                ),
              ),
              if (v is String &&
                  targetPath(type, v) != null &&
                  app.pack.files.containsKey(targetPath(type, v)))
                tool(
                  'Open $v',
                  () => app.openResource(targetPath(type, v)!),
                  icon: ArcaneIcon.externalLink,
                ),
              tool(
                'Remove ${name(key)} ${i + 1}',
                () => allowEmpty && values.length == 1
                    ? set(key, <String>[])
                    : removeAt(key, i),
                icon: ArcaneIcon.x,
              ),
            ],
          ),
      if (values is! List || values.isEmpty)
        bar([
          action(
            'Choose ${single ?? words(key)}',
            () => addReference(key, type, title: title),
          ),
        ]),
      if (allowEmpty && values is List && values.isEmpty)
        hint('This empty list overrides the inherited selection.'),
    ], gap: 3);
  }

  Widget blocks({
    String key = 'palette',
    String? title,
    bool required = false,
  }) {
    final entries = get(key);
    void add() => app.pickMaterialBlock(null, (data) => append(key, data));
    return stack([
      Row(
        children: [
          Expanded(child: app.group(title ?? words(key))),
          tool('Add ${name(key)} block', add, icon: ArcaneIcon.plus),
          if (entries is List && entries.isNotEmpty)
            tool('Edit ${name(key)}', () => open(key), icon: ArcaneIcon.pencil),
        ],
      ),
      if (entries is List)
        for (final (i, v) in entries.indexed)
          Row(
            children: [
              Expanded(
                child: v is Json
                    ? child(key)
                          .child(i, prefix: '${name(key)} ${i + 1}')
                          .block('block', 'minecraft:stone', data: true)
                    : app.rowItem('$v', () => open(key)),
              ),
              if (!required || entries.length > 1)
                tool(
                  'Remove ${name(key)} block ${i + 1}',
                  () => removeAt(key, i),
                  icon: ArcaneIcon.x,
                ),
            ],
          ),
      if (entries is! List || entries.isEmpty)
        bar([action('Choose ${title ?? words(key)} block', add)]),
    ], gap: 3);
  }
}

extension _RegisteredChoices on _Fields {
  Widget options(String key, String fallback, {String? title}) {
    final spec = schema(key);
    final values = spec['enum'];
    final choices = values is List
        ? values.whereType<String>().toList()
        : app.widget.schemas.registryValues(spec);
    if (choices.isEmpty) return text(key, title: title, fallback: fallback);
    return choice(key, fallback, choices, title: title);
  }
}
