part of 'studio.dart';

/// Bind a specialist inspector to a nested object. The trail is replayed on
/// a fresh revision on commit, so independent fields never replace a sibling.
class _Fields {
  final _Studio app;
  final Json doc;
  final String file;
  final List<dynamic> trail;
  final String prefix;
  _Fields(
    this.app,
    this.doc, {
    this.trail = const [],
    String? file,
    this.prefix = '',
  }) : file = file ?? app.path;
  _Fields child(dynamic key, {String? prefix}) => _Fields(
    app,
    doc,
    file: file,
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

  Widget style(String key, {String? title, String fallback = 'SIMPLEX'}) {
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
              () => app.chooseNoise(id, (value) => linked.set('style', value)),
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
        child(
          key,
          prefix: name(key),
        ).number('zoom', 1, min: .00001, title: '${title ?? words(key)} zoom'),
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
