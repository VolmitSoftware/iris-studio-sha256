part of 'studio.dart';

/// A cursor is short lived. Each transaction starts from the current draft,
/// even when a text field loses focus as another control is pressed.
class _Cursor {
  final _Studio app;
  final String path, type;
  final List<dynamic> trail;
  final dynamic document;
  late final dynamic value;
  late final Json schema;
  late final Json available;
  _Cursor(this.app, this.document)
    : path = app.path,
      type = app.fileType,
      trail = List.of(app.crumbs) {
    final schemas = app.widget.schemas;
    dynamic target = document;
    var node = schemas.root(type);
    dynamic parent;
    for (final step in trail) {
      node = schemas.property(schemas.resolve(type, node, target), step);
      parent = target;
      target = target[step];
    }
    value = target;
    schema = schemas.resolve(type, node, value);
    available = {...?schema['properties'] as Json?};
    if (schema['x-states'] == true &&
        parent is Json &&
        parent['block'] is String) {
      for (final state
          in schemas
              .states(app.appearance(parent['block']).id, app.widget.atlas)
              .entries) {
        available[state.key] = <String, dynamic>{
          'type': 'string',
          'enum': state.value.toList(),
          'description': '${state.key}\n${parent["block"]} block state',
        };
      }
    }
  }
  Json raw(dynamic key) =>
      available[key] ?? app.widget.schemas.property(schema, key);
  bool has(dynamic key) => value is List
      ? key is int && key >= 0 && key < value.length
      : value is Map && value.containsKey(key);
  dynamic get(dynamic key) => has(key) ? value[key] : null;
  bool required(dynamic key) =>
      (schema['required'] as List? ?? []).contains(key);
  List<Json> choices(dynamic key) => app.widget.schemas.choices(type, raw(key));
  Json selected(dynamic key) =>
      app.widget.schemas.resolve(type, raw(key), get(key));

  void commit(
    void Function(dynamic owner) apply, {
    Pack? withResources,
    void Function()? after,
  }) {
    if (app.history == null ||
        app.path != path ||
        !app.pack.files.containsKey(path)) {
      return;
    }
    final pack = withResources ?? app.pack;
    final root = jsonDecode(utf8.decode(pack.files[path]!));
    dynamic owner = root;
    for (final step in trail) {
      owner = owner[step];
    }
    apply(owner);
    app.change(() {
      app.history!.edit(pack.write(path, root));
      after?.call();
    });
  }

  void put(
    dynamic key,
    dynamic next, {
    Pack? withResources,
    bool enter = false,
    Map<String, String>? states,
  }) {
    commit(
      (owner) {
        if (owner is List && owner.length == key) {
          owner.add(next);
        } else {
          owner[key] = next;
        }
        if (states != null && owner is Map) {
          if (states.isEmpty) {
            owner.remove('data');
          } else {
            final old = owner['data'];
            owner['data'] = {
              for (final pair in states.entries)
                pair.key:
                    old is Map &&
                        old.containsKey(pair.key) &&
                        '${old[pair.key]}' == pair.value
                    ? old[pair.key]
                    : pair.value,
            };
          }
        }
      },
      withResources: withResources,
      after: () {
        app.selectedKey = '$key';
        if (!has(key) && app.filter.isNotEmpty) app.filter = '$key';
        if (enter) {
          app.crumbs.add(key);
          app.filter = app.selectedKey = '';
          app.allKeys = true;
        }
      },
    );
  }

  void remove(dynamic key) => commit(
    (owner) {
      if (owner is List) {
        owner.removeAt(key);
      } else {
        owner.remove(key);
      }
    },
    after: () {
      app.selectedKey = '';
    },
  );
  void reorder(int from, int to) => commit(
    (owner) => owner.insert(to, owner.removeAt(from)),
    after: () {
      app.selectedKey = '$to';
    },
  );
  void duplicate(int i) => commit(
    (owner) => owner.insert(i + 1, Schemas.copy(owner[i])),
    after: () {
      app.selectedKey = '${i + 1}';
    },
  );
}

extension _Properties on _Studio {
  void descend(dynamic key) => setState(() {
    crumbs.add(key);
    filter = selectedKey = '';
    allKeys = true;
  });
  void selectKey(_Cursor c, dynamic key) {
    setState(() => selectedKey = '$key');
    if (winWidth - (showSide && !narrow ? panelWidth : 0) < 820) {
      panel('Setting details', (w, h) => scroll(detail(c, key), h));
    }
  }

  void setBlock(_Cursor c, dynamic key) {
    final data = c.value is Map ? c.value['data'] : null;
    final current = c.get(key);
    final separate = key == 'block' && c.available.containsKey('data');
    final id = current is String && current.isNotEmpty
        ? current
        : 'minecraft:stone';
    browse(
      (next) {
        final block =
            next.contains(':') ||
                index.byType['blocks']?.contains('blocks/$next.json') == true
            ? next
            : 'minecraft:$next';
        c.put(
          key,
          separate ? block : '$block${stateSuffix(state)}',
          states: separate ? Map.of(state) : null,
        );
      },
      id,
      {
        ...inlineStates(id),
        if (separate && data is Map)
          for (final e in data.entries) '${e.key}': '${e.value}',
      },
    );
  }

  void chooseProperty(_Cursor c, dynamic key, Json schema) {
    final existing = c.get(key);
    final caption = key is int ? 'Item ${key + 1}' : words('$key');
    final type = schema['x-target'] as String?;
    final options = schema['enum'] as List? ?? [];
    if (schema['x-fluid-profile'] == true) {
      final dimension = c.type == 'dimensions'
          ? c.document
          : pack.read(pack.dimension);
      final hydro = objectOrEmpty(dimension['hydrology']);
      final ids = activeFluids(hydro);
      pickValue(
        key == 'seam' ? 'Seam profile' : 'Fluid profile',
        existing is String ? existing : '',
        [
          for (final item in waterRows(hydro, 'fluids'))
            if (item['name'] is String &&
                (key == 'seam'
                    ? item['seam'] == null &&
                          (c.value is! Json || item['name'] != c.value['name'])
                    : ids.contains(item['name'])))
              _Option(
                item['name'],
                item['seam'] == null ? '' : 'Seam · ${item["seam"]}',
              ),
        ],
        (s) => c.put(key, s),
        custom: true,
      );
      return;
    }
    if (schema['x-mask-binding'] == true) {
      pickValue(
        'Mask binding',
        existing is String ? existing : '',
        [
          for (final m in MapBindings(c.document).items)
            if (m['application'] == 'MASK' && m['key'] is String)
              _Option(m['key'], 'image-maps/${m['map']}.json'),
        ],
        (name) => c.put(key, name),
        custom: true,
      );
      return;
    }
    final registry = widget.schemas.registryValues(schema);
    final isBlock = schema['x-block'] == true;
    if (schema['x-color'] == true) {
      pickColor(
        caption,
        existing is String ? existing : '',
        (color) => c.put(key, color),
      );
      return;
    }
    if (isBlock && schema['x-registry'] != 'tags/block') {
      setBlock(c, key);
      return;
    }
    final roles =
        c.type == 'procedural' &&
            ['role', 'rootRole', 'canopyRole'].contains(key) &&
            c.trail.firstOrNull != 'materials' &&
            c.document['materials'] is List
        ? [
            for (final item in c.document['materials'])
              if (item is Map && item['role'] is String) item['role'] as String,
          ]
        : <String>[];
    if (type != null ||
        options.isNotEmpty ||
        schema['x-registry'] != null ||
        roles.isNotEmpty) {
      final entries = <_Option>[
        if (type != null)
          for (final file in index.targets(type))
            _Option(referenceKey(type, file), file, file),
        for (final o in options)
          _Option('$o', schema['x-descriptions']?['$o'] ?? ''),
        for (final id in registry) _Option(id),
        for (final role in roles) _Option(role, 'Material role'),
      ];
      final initial = existing is Map && type != null
          ? existing[type == 'regions' ? 'region' : 'biome']
          : existing;
      pickValue(
        type == null ? caption : 'Choose $type',
        initial is String ? initial : '${initial ?? ""}',
        entries,
        (s) =>
            c.put(key, options.firstWhere((v) => '$v' == s, orElse: () => s)),
        custom: options.isEmpty,
        type: type,
        create: type == null
            ? (isBlock ? () => setBlock(c, key) : null)
            : () {
                newResource(
                  type: type,
                  initial: type.startsWith('snippet/') && existing is Json
                      ? existing
                      : null,
                  linked: (pack, name) => c.put(key, name, withResources: pack),
                );
              },
      );
      return;
    }
    if (existing is String &&
        schema['type'] == 'object' &&
        c.selected(key)['x-snippet'] == true) {
      final file = targetPath(c.selected(key)['x-target'], existing);
      if (file != null && pack.files.containsKey(file)) {
        try {
          c.put(key, pack.read(file), enter: true);
          return;
        } on FormatException catch (e) {
          setState(() => message = 'Could not read $file. ${e.message}');
          return;
        }
      }
    }
    dynamic next = widget.schemas.initial(
      c.type,
      schema,
      reference: index.firstKey,
    );
    if (next is Json && schema['x-label'] == 'Weighted entry') {
      next.putIfAbsent('weight', () => 1);
    }
    if (next is Json &&
        existing is String &&
        schema['x-label'] == 'Weighted entry') {
      next[next.containsKey('region') || schema['properties']?['region'] != null
              ? 'region'
              : 'biome'] =
          existing;
    }
    c.put(key, next, enter: next is List || next is Map);
  }

  void changeForm(_Cursor c, dynamic key, {bool adding = false}) {
    final options = c.choices(key);
    final current = c.selected(key);
    if (options.length == 1) {
      chooseProperty(c, key, options.first);
      return;
    }
    pickValue(
      adding ? 'Add item' : 'Value format',
      adding ? '' : current['x-label'],
      [
        for (final schema in options)
          _Option(
            schema['x-label'],
            schema['x-target'] ?? Schemas.description(schema),
          ),
      ],
      (value) {
        final schema = options.firstWhere((o) => o['x-label'] == value);
        if (!adding && current['x-label'] == schema['x-label'] && c.has(key)) {
          if (c.get(key) is List || c.get(key) is Map) descend(key);
          return;
        }
        chooseProperty(c, key, schema);
      },
    );
  }

  void addKey(_Cursor c, {String? rename, String? preset}) {
    var key = preset ?? rename ?? '';
    var format = 'string';
    panel(rename == null ? 'Add property' : 'Rename property', (w, h) {
      final raw = c.raw(key);
      final fixed = raw.isNotEmpty;
      final valid = key.isNotEmpty && !c.has(key);
      return scroll(
        stack([
          TextInput(
            label: 'Property name',
            autofocus: true,
            value: key,
            onChanged: (v) => setState(() => key = v),
          ),
          if (c.schema['x-block-keys'] == true)
            bar([
              action(
                'Choose source block',
                () => browse(
                  (id) => addKey(
                    c,
                    rename: rename,
                    preset: id.contains(':') ? id : 'minecraft:$id',
                  ),
                ),
              ),
            ]),
          if (rename == null && !fixed) ...[
            heading('Value type'),
            bar([
              for (final kind in Schemas.freeTypes)
                tool(
                  words(kind),
                  () => setState(() => format = kind),
                  active: format == kind,
                ),
            ]),
            hint(
              'Custom properties stay in the exported file. Iris may ignore keys it does not recognize.',
            ),
          ],
          if (!valid && key.isNotEmpty) hint('This property is already set.'),
          bar([
            action(
              rename == null ? 'Add property' : 'Rename',
              valid
                  ? () {
                      closePanel();
                      if (rename != null) {
                        c.commit((owner) {
                          owner[key] = owner.remove(rename);
                        });
                      } else if (fixed) {
                        chooseProperty(c, key, c.choices(key).first);
                      } else {
                        final value = widget.schemas.initial(c.type, {
                          'type': format,
                        });
                        c.put(key, value, enter: value is Map || value is List);
                      }
                    }
                  : null,
              primary: true,
            ),
          ]),
          if (rename == null && c.available.isNotEmpty)
            group('Available settings'),
          if (rename == null)
            for (final entry in c.available.keys.where(
              (k) => !c.has(k) && k.toLowerCase().contains(key.toLowerCase()),
            ))
              rowItem(entry, () {
                closePanel();
                chooseProperty(c, entry, c.choices(entry).first);
              }, leading: ArcaneIcon.plus(size: IconSize.sm)),
        ], gap: 5),
        h,
      );
    });
  }

  Widget properties(double width, double h, dynamic doc) {
    final c = _Cursor(this, doc);
    final side = width >= 820 ? (width * .29).clamp(250.0, 342.0) : 0.0;
    final w = width - side;
    final list = c.value is List;
    final keys = <dynamic>[
      if (list)
        for (int i = 0; i < c.value.length; i++) i,
      if (c.value is Map) ...c.value.keys,
    ];
    final absent = c.available.keys.where((k) => !c.has(k)).toList()
      ..sort(
        (a, b) => c.required(a) == c.required(b)
            ? 0
            : c.required(a)
            ? -1
            : 1,
      );
    final q = filter.toLowerCase();
    bool matches(dynamic key) =>
        q.isEmpty ||
        '$key ${words('$key')} ${summary(c.get(key))} ${Schemas.description(c.raw(key))}'
            .toLowerCase()
            .contains(q);
    final visible = keys.where(matches).toList();
    final possible = absent.where(matches).toList();
    final rows = <dynamic>[
      ...visible,
      if ((allKeys || q.isNotEmpty) && possible.isNotEmpty) ...[
        null,
        ...possible,
      ],
    ];
    final selected =
        [
          ...visible,
          ...possible,
        ].where((k) => '$k' == selectedKey).firstOrNull ??
        visible.firstOrNull ??
        possible.firstOrNull;
    if (c.value is! List && c.value is! Map) {
      return scalarRoot(w, h, doc);
    }
    final tall = w < 525;
    final barHeight = tall ? 128.0 : 91.0;
    final add = list ? 'Add item' : 'Add property';
    final allowed =
        !list || c.value.length < (c.schema['maxItems'] ?? double.infinity);
    final addButton = action(
      add,
      !allowed
          ? null
          : () {
              if (list) {
                final key = c.value.length;
                final kinds = c.choices(key);
                if (kinds.length == 1 ||
                    (kinds.length == 2 && kinds.last['x-snippet'] == true)) {
                  chooseProperty(c, key, kinds.first);
                } else {
                  changeForm(c, key, adding: true);
                }
              } else {
                addKey(c);
              }
            },
      primary: true,
    );
    final crumbBar = Row(
      children: [
        if (crumbs.isNotEmpty)
          tool('Up one level', up, icon: ArcaneIcon.arrowUp),
        if (crumbs.isNotEmpty && w > 400)
          tool(
            'Root',
            () => setState(() {
              crumbs.clear();
              filter = selectedKey = '';
            }),
          ),

        Expanded(
          child: label(
            crumbs.isEmpty
                ? words(fileType)
                : crumbs.map((k) => k is int ? '#${k + 1}' : '$k').join(' › '),
            bold: true,
          ),
        ),
        if (!tall) ...[tool('Search nested', searchNested), addButton],
      ],
    );
    final controls = Row(
      spacing: 6,
      children: [
        Expanded(
          child: searchBox(
            'Find a setting',
            filter,
            (s) => setState(() => filter = s),
          ),
        ),
        if (!list && absent.isNotEmpty) ...[
          tool(
            'All ${keys.length + absent.length}',
            () => setState(() => allKeys = true),
            active: allKeys,
            padding: 6,
          ),
          tool(
            'Set ${keys.length}',
            () => setState(() => allKeys = false),
            active: !allKeys,
            padding: 6,
          ),
        ] else
          label(
            '${keys.length} ${keys.length == 1 ? "entry" : "entries"}',
            size: 12,
            muted: true,
          ),
      ],
    );
    final area = math.max(1.0, h - barHeight);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: stack([
            Container(
              height: barHeight - 1,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: stack([
                crumbBar,
                if (tall) bar([addButton, tool('Search nested', searchNested)]),
                controls,
              ], gap: 5),
            ),
            rule(),
            if (rows.isEmpty)
              inset(
                stack([
                  hint(
                    q.isEmpty
                        ? 'No entries. Use $add to begin.'
                        : 'No matching settings at this level.',
                  ),
                  if (q.isNotEmpty)
                    bar([action('Search inside this branch', searchNested)]),
                ]),
                y: 18,
              )
            else
              ListView.builder(
                key: ValueKey('$path-${jsonEncode(crumbs)}-$q-$allKeys'),
                itemCount: rows.length,
                itemExtent: tall ? 82 : 46,
                height: area,
                itemBuilder: (_, i) {
                  final key = rows[i];
                  if (key == null) {
                    return inset(
                      group('Available settings   ·   ${possible.length}'),
                    );
                  }
                  return propertyRow(c, key, w, selected == key);
                },
              ),
          ], gap: 0),
        ),
        if (side > 0)
          SizedBox(
            width: side,
            height: h,
            child: Container(
              color: paint.panel,
              child: scroll(
                inset(
                  selected == null
                      ? hint('Select a setting to view its details.')
                      : detail(c, selected),
                  x: 14,
                  y: 14,
                ),
                h,
                id: 'detail-$path-$crumbs-$selected',
              ),
            ),
          ),
      ],
    );
  }

  Widget propertyRow(_Cursor c, dynamic key, double w, bool focused) {
    final has = c.has(key);
    final schema = has ? c.selected(key) : c.choices(key).first;
    final value = c.get(key);
    final summaryText = summary(value);
    final title = key is int
        ? 'Item ${key + 1}'
        : advanced
        ? '$key'
        : words('$key');
    final titleKey = key is int ? '#${key + 1}' : '$key';
    final listed = (schema['enum'] as List? ?? []).isNotEmpty;
    final isComplex = !listed && (value is Map || value is List);
    final block = schema['x-block'] == true;
    final image = block && value is String
        ? value
        : value is Map && value['block'] is String
        ? value['block'] as String
        : null;
    final target = schema['x-target'] as String?;
    final dest = target != null && value is String
        ? targetPath(target, value)
        : null;
    final pick =
        block ||
        schema['x-mask-binding'] == true ||
        schema['x-fluid-profile'] == true ||
        schema['x-color'] == true ||
        (c.type == 'procedural' &&
            ['role', 'rootRole', 'canopyRole'].contains(key) &&
            c.trail.firstOrNull != 'materials' &&
            c.document['materials'] is List &&
            (c.document['materials'] as List).any(
              (item) => item is Map && item['role'] is String,
            )) ||
        (schema['enum'] as List? ?? []).isNotEmpty ||
        target != null ||
        schema['x-registry'] != null;
    final multi = c.choices(key).length > 1;
    final colWidth = (w * .29).clamp(126.0, 285.0);
    void control() {
      if (has && isComplex) {
        descend(key);
      } else if (has && !pick) {
        selectKey(c, key);
      } else {
        chooseProperty(c, key, schema);
      }
    }

    final name = _Press(
      titleKey,
      control,
      fill: true,
      height: 40,
      padding: 5,
      child: Row(
        spacing: 6,
        children: [
          if (isComplex) ArcaneIcon.chevronRight(size: IconSize.xs),
          if (!has) ArcaneIcon.plus(size: IconSize.xs),
          Expanded(
            child: stack([
              label(
                title,
                mono: advanced,
                size: advanced ? 12 : 13,
                muted: !has && !c.required(key),
              ),
              if (!advanced && titleKey != title && key is! int)
                label(titleKey, mono: true, muted: true, size: 10),
            ], gap: 1),
          ),
        ],
      ),
    );
    final Widget editor;
    if (!has) {
      editor = _Press(
        'Add $titleKey',
        control,
        fill: true,
        padding: 4,
        height: 36,
        child: Row(
          spacing: 6,
          children: [
            if (block && schema['default'] != null)
              blockIcon(schema['default'], 25),
            Expanded(
              child: label(
                schema['default'] != null
                    ? 'Default   ${schema["default"]}'
                    : c.required(key)
                    ? 'Required'
                    : '${schema["x-label"]}   ·   optional',
                size: 12,
                muted: true,
              ),
            ),
            label('Add', size: 12, color: paint.link),
          ],
        ),
      );
    } else if (value is bool && !listed) {
      editor = Row(
        children: [
          tool('On', () => c.put(key, true), active: value, height: 25),
          tool('Off', () => c.put(key, false), active: !value, height: 25),
        ],
      );
    } else if (isComplex || pick || value == null) {
      editor = _Press(
        'Edit $titleKey',
        value == null ? () => changeForm(c, key) : control,
        fill: true,
        height: 36,
        padding: 5,
        child: Row(
          spacing: 6,
          children: [
            if (image != null)
              blockIcon(
                image,
                30,
                value is Json && value['data'] is Map
                    ? {
                        for (final e in value['data'].entries)
                          '${e.key}': '${e.value}',
                      }
                    : null,
              ),
            if (schema['x-color'] == true && colorCode(value) != null)
              swatch(colorCode(value)!, 20),
            if (dest != null) fileIcon(dest),
            Expanded(
              child: label(
                summaryText.isEmpty ? 'Choose…' : summaryText,
                size: 12,
                mono: !isComplex,
                color: dest != null && !pack.files.containsKey(dest)
                    ? const Color(0xffef636f)
                    : paint.link,
              ),
            ),
            if (isComplex)
              ArcaneIcon.chevronRight(size: IconSize.xs)
            else
              ArcaneIcon.chevronDown(size: IconSize.xs),
          ],
        ),
      );
    } else {
      editor = _Scalar(
        key: ValueKey('$path/${c.trail}/$titleKey'),
        name: titleKey,
        value: value,
        schema: schema,
        write: (v) => c.put(key, v),
        focus: () => setState(() => selectedKey = '$key'),
      );
    }
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dest != null && pack.files.containsKey(dest))
          tool(
            'Open $dest',
            () => openResource(dest),
            icon: ArcaneIcon.externalLink,
          ),
        if (multi)
          tool(
            'Format $titleKey',
            () => changeForm(c, key),
            icon: ArcaneIcon.repeat,
            padding: 4,
          ),
        if (has && key is int && w > 430) ...[
          tool(
            'Move $titleKey up',
            key == 0 ? null : () => c.reorder(key, key - 1),
            icon: ArcaneIcon.arrowUp,
            padding: 3,
          ),
          tool(
            'Move $titleKey down',
            key + 1 >= c.value.length ? null : () => c.reorder(key, key + 1),
            icon: ArcaneIcon.arrowDown,
            padding: 3,
          ),
          if (c.value.length < (c.schema['maxItems'] ?? double.infinity))
            tool(
              'Duplicate $titleKey',
              () => c.duplicate(key),
              icon: ArcaneIcon.copy,
              padding: 3,
            ),
        ],
        tool(
          'Details $titleKey',
          () => selectKey(c, key),
          icon: ArcaneIcon.info,
          padding: 4,
        ),
        if (has)
          tool(
            'Remove $titleKey',
            () => c.remove(key),
            icon: ArcaneIcon.x,
            padding: 4,
          ),
      ],
    );
    return Container(
      color: focused ? paint.selected : paint.editor,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: w < 525
          ? stack([
              Row(
                children: [
                  Expanded(child: name),
                  buttons,
                ],
              ),
              SizedBox(height: 38, child: editor),
            ], gap: 0)
          : Row(
              spacing: 5,
              children: [
                SizedBox(width: colWidth, child: name),
                Expanded(child: editor),
                buttons,
              ],
            ),
    );
  }

  Widget detail(_Cursor c, dynamic key) {
    final has = c.has(key);
    final value = c.get(key);
    final schema = has ? c.selected(key) : c.choices(key).first;
    final explanation = Schemas.description(schema);
    final choices = c.choices(key);
    final object = value is Map || value is List;
    final target = schema['x-target'] as String?;
    final dest = target != null && value is String
        ? targetPath(target, value)
        : null;
    final snippet = choices.where((e) => e['x-snippet'] == true).firstOrNull;
    final block = value is Map
        ? value['block']
        : schema['x-block'] == true
        ? value
        : null;
    final numeric = schema['type'] == 'integer' || schema['type'] == 'number';
    final options = schema['enum'];
    final candidate = has ? value : schema['default'];
    final issue = has ? numericIssue(schema, value) : null;
    final scale = candidate is num && candidate.isFinite && c.document is Json
        ? SettingScale.forField(
            c.type,
            c.trail,
            key,
            schema,
            c.document,
            advanced: advanced,
            pack: pack,
          )
        : null;
    final fallback = schema['default'];
    final properties = [
      schema['x-label'],
      c.required(key) ? "Required" : "Optional",
      if (advanced) has ? "Set" : "Unset",
    ];
    return stack([
      heading(
        key is int
            ? 'Item ${key + 1}'
            : advanced
            ? '$key'
            : words('$key'),
      ),
      label(
        advanced
            ? settingPointer([...c.trail, key])
            : key is int
            ? crumbs.join(' / ')
            : '$key',
        mono: true,
        size: 12,
        selectable: true,
        wrap: true,
      ),
      if (explanation.isNotEmpty) label(explanation, wrap: true, size: 12),
      rule(),
      label(properties.join('   ·   '), muted: true, size: 12),
      if (c.type == 'dimensions' &&
          c.trail.isEmpty &&
          const {
            'dimensionHeight',
            'logicalHeight',
            'fluidHeight',
          }.contains(key))
        bar([action('Edit build limits', () => editBuildLimits(c.path))]),
      if (choices.any((choice) => choice['x-label'] == 'Keyframes'))
        bar([
          action(
            'Edit curve',
            () => curveEditor(
              '$key',
              value ??
                  fallback ??
                  [
                    [0, 0],
                    [1, 1],
                  ],
              (v) => c.put(key, v),
            ),
          ),
        ]),
      if (advanced && choices.length > 1)
        hint('Formats   ${choices.map((e) => e["x-label"]).join(" / ")}'),
      if (advanced && schema['x-registry'] != null)
        label(
          'Registry   ${schema["x-registry"]}',
          mono: true,
          size: 11,
          wrap: true,
        ),
      if (schema.containsKey('default'))
        bar([
          hint('Default   ${summary(fallback)}'),
          if (has &&
              value != fallback &&
              (numeric &&
                      fallback is num &&
                      numericIssue(schema, fallback) == null ||
                  fallback is bool && schema['type'] == 'boolean'))
            tool(
              'Use default',
              () {
                closePanel();
                c.put(key, fallback);
              },
              height: 23,
              padding: 4,
            ),
        ]),
      if (issue != null)
        label(issue, size: 12, wrap: true, color: const Color(0xffed6565)),
      if (numeric && options is List && options.isNotEmpty)
        bar([
          for (final n in options)
            _Press(
              'Set $key to $n',
              () {
                closePanel();
                c.put(key, n);
              },
              active: has && value == n,
              outlined: true,
              child: label('$n', mono: true),
            ),
        ])
      else if (scale != null)
        _SettingPreview(
          c,
          key,
          scale,
          candidate,
          seed,
          pack,
          key: ValueKey('${c.path}-${settingPointer([...c.trail, key])}'),
        )
      else if (schema['minimum'] != null || schema['maximum'] != null)
        hint(
          'Range   ${schema['minimum'] ?? "−∞"} to ${schema['maximum'] ?? "∞"}',
        ),
      if (schema['minItems'] != null)
        hint('Minimum entries   ${schema['minItems']}'),
      if (schema['x-descriptions']?['$value'] case final String info)
        hint(info),
      if (block is String) ...[
        Center(
          child: blockIcon(
            block,
            100,
            value is Map && value['data'] is Map
                ? {
                    for (final e in value['data'].entries)
                      '${e.key}': '${e.value}',
                  }
                : null,
          ),
        ),
        label(block, mono: true, size: 11, wrap: true),
      ],
      if (target != null) ...[
        label('Source   $target', wrap: true, size: 12),
        if (dest != null && pack.files.containsKey(dest))
          bar([action('Open resource', () => openResource(dest))]),
      ],
      bar([
        if (object)
          action('Open', () {
            closePanel();
            descend(key);
          }, primary: true),
        if (!has &&
            scale == null &&
            !(numeric && options is List && options.isNotEmpty))
          action('Add setting', () {
            closePanel();
            chooseProperty(c, key, schema);
          }, primary: true),
        if (snippet != null && value is Json)
          action('Extract snippet', () {
            newResource(
              type: snippet['x-target'],
              initial: value,
              linked: (pack, name) => c.put(key, name, withResources: pack),
            );
          }),
        if (schema['x-snippet'] == true &&
            dest != null &&
            pack.files.containsKey(dest))
          action('Inline copy', () {
            closePanel();
            chooseProperty(
              c,
              key,
              choices.firstWhere((e) => e['type'] == 'object'),
            );
          }),
        if (target == 'objects' &&
            dest != null &&
            dest.startsWith('procedural/') &&
            pack.files.containsKey(dest))
          action('Select variant', () {
            final variants = pack.read(dest)['variants'] ?? 6;
            final root = (value as String).split('#').first;
            pickValue(
              'Select variant',
              value,
              [
                _Option(root, 'Choose from all generated variants'),
                if (variants is int)
                  for (var i = 0; i < variants.clamp(0, 64); i++)
                    _Option('$root#$i', 'Only variant $i'),
              ],
              (s) => c.put(key, s),
              custom: true,
            );
          }),
        if (value is String &&
            target == null &&
            schema['enum'] == null &&
            schema['x-block'] != true &&
            schema['x-registry'] == null)
          action('Edit text', () => editText(c, key, value)),
        if (choices.length > 1)
          action('Value format', () => changeForm(c, key)),
        if (has && key is int) ...[
          if (key > 0)
            tool('Move up', () {
              closePanel();
              c.reorder(key, key - 1);
            }),
          if (key + 1 < c.value.length)
            tool('Move down', () {
              closePanel();
              c.reorder(key, key + 1);
            }),
          if (c.value.length < (c.schema['maxItems'] ?? double.infinity))
            tool('Duplicate', () {
              closePanel();
              c.duplicate(key);
            }),
        ],
        if (has && key is String && !c.available.containsKey(key))
          action('Rename key', () => addKey(c, rename: key)),
        if (has)
          action('Remove', () {
            closePanel();
            c.remove(key);
          }, quiet: true),
      ]),
      if (object && value.isNotEmpty) ...[
        group('Contents'),
        for (final child
            in (value is Map
                    ? value.keys
                    : List.generate(value.length, (i) => i))
                .take(16))
          rowItem(
            '$child',
            () {
              closePanel();
              setState(() {
                crumbs.add(key);
                filter = '';
                selectedKey = '$child';
                if (value[child] is Map || value[child] is List) {
                  crumbs.add(child);
                  selectedKey = '';
                }
              });
            },
            text: child is int ? summary(value[child]) : words('$child'),
            leading: value[child] is Map && value[child]['block'] is String
                ? blockIcon(value[child]['block'], 24)
                : null,
          ),
      ],
    ], gap: 10);
  }

  void editText(_Cursor c, dynamic key, String original) {
    var text = original;
    panel(
      'Edit text',
      (w, h) => scroll(
        stack([
          TextArea(
            label: '$key',
            rows: 9,
            value: text,
            autofocus: true,
            onChanged: (s) => text = s,
          ),
          bar([
            action('Set text', () {
              try {
                final value = Schemas.parse(text, 'string', c.selected(key));
                closePanel();
                c.put(key, value);
              } on FormatException catch (e) {
                setState(() => message = e.message);
              }
            }, primary: true),
            action('Cancel', closePanel, quiet: true),
          ]),
        ]),
        h,
      ),
    );
  }

  Widget scalarRoot(double w, double h, dynamic value) {
    return scroll(
      inset(
        stack([
          heading(path),
          if (value is bool)
            Checkbox(
              label: 'Value',
              value: value,
              onChanged: (v) =>
                  change(() => history!.edit(pack.write(path, v))),
            )
          else if (value != null)
            _Scalar(
              name: 'Value',
              value: value,
              schema: {'type': Schemas.kind(value)},
              write: (v) => change(() => history!.edit(pack.write(path, v))),
            ),
          bar([
            for (final kind in Schemas.freeTypes)
              tool(
                words(kind),
                () => change(() {
                  final next = widget.schemas.initial(fileType, {'type': kind});
                  history!.edit(
                    pack.write(path, utf8.encode(jsonEncode(next))),
                  );
                }),
                active: kind == Schemas.kind(value),
              ),
          ]),
        ]),
      ),
      h,
    );
  }
}

class _Scalar extends StatefulWidget {
  final String name;
  final dynamic value;
  final Json schema;
  final void Function(dynamic) write;
  final void Function()? focus;
  const _Scalar({
    super.key,
    required this.name,
    required this.value,
    required this.schema,
    required this.write,
    this.focus,
  });
  @override
  State<_Scalar> createState() => _ScalarState();
}

class _ScalarState extends State<_Scalar> {
  bool focused = false;
  String? text, error;
  @override
  void didUpdateWidget(_Scalar oldWidget) {
    if (oldWidget.name != widget.name || oldWidget.value != widget.value) {
      text = error = null;
    }
  }

  void save() {
    if (text == null) return;
    try {
      final parsed = Schemas.parse(
        text!,
        widget.schema['type'] ?? Schemas.kind(widget.value),
        widget.schema,
      );
      text = null;
      error = null;
      if (parsed != widget.value) widget.write(parsed);
      if (mounted) setState(() {});
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    spacing: 4,
    children: [
      Expanded(
        child: _FieldFrame(
          TextInput(
            borderless: true,
            name: widget.name,
            placeholder: widget.name,
            type: TextInputType.text,
            size: ComponentSize.sm,
            fullWidth: true,
            value: text ?? '${widget.value}',
            onChanged: (s) => setState(() {
              text = s;
              error = null;
            }),
            onSubmitted: (_) => save(),
            onFocus: () {
              if (mounted) setState(() => focused = true);
              widget.focus?.call();
            },
            onBlur: () {
              if (!mounted) return;
              setState(() => focused = false);
              save();
            },
          ),
          focused: focused,
        ),
      ),
      if (text != null && error == null) tool('Set', save, active: true),
      if (error != null)
        _Press(
          'Reset',
          () => setState(() {
            text = error = null;
          }),
          tip: 'Reset to ${widget.value}',
          padding: 3,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Container(
                constraints: const BoxConstraints(maxWidth: 112),
                child: label(error!, size: 11, color: const Color(0xffe66870)),
              ),
              ArcaneIcon.undo2(size: IconSize.xs),
            ],
          ),
        ),
    ],
  );
}
