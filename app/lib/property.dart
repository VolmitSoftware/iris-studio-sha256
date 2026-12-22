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
  _Cursor(this.app, this.document, [List<dynamic>? branch])
    : path = app.path,
      type = app.fileType,
      trail = List.of(branch ?? app.crumbs) {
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
      if (!(owner is Map && owner.containsKey(step) ||
          owner is List && step is int && step >= 0 && step < owner.length)) {
        return;
      }
      owner = owner[step];
    }
    apply(owner);
    app.change(() {
      app.history!.edit(pack.write(path, root));
      app.activateBranch(trail);
      after?.call();
      app.activateBranch(validTrail(root, app.crumbs));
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
          app.activateBranch([...trail, key]);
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

class _SettingRow extends StatefulWidget {
  final Widget child;
  final Color background;
  final String help;
  const _SettingRow(this.background, this.help, this.child, {super.key});
  @override
  State<_SettingRow> createState() => _SettingRowState();
}

class _SettingRowState extends State<_SettingRow> {
  bool hover = false;
  @override
  Widget build(BuildContext context) => OnHover(
    action: (v) {
      if (mounted && v != hover) setState(() => hover = v);
    },
    child: Tooltip(
      message: widget.help,
      child: Container(
        color: hover ? StudioColors(context.isDark).hover : widget.background,
        child: widget.child,
      ),
    ),
  );
}

extension _Properties on _Studio {
  Set<String> get expanded => expandedSettings.putIfAbsent(path, () => {});
  void activateBranch(List<dynamic> trail) {
    crumbs
      ..clear()
      ..addAll(trail);
    for (int i = 1; i <= trail.length; i++) {
      expanded.add(jsonEncode(trail.take(i).toList()));
    }
  }

  void descend(_Cursor c, dynamic key) => setState(() {
    final next = [...c.trail, key];
    if (expanded.remove(jsonEncode(next))) {
      activateBranch(c.trail);
      selectedKey = '$key';
    } else {
      activateBranch(next);
      selectedKey = '';
    }
    filter = '';
  });
  void selectKey(_Cursor c, dynamic key) {
    setState(() {
      activateBranch(c.trail);
      selectedKey = '$key';
    });
    if (!settingsSide) {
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
      final shared = key == 'seam' ? null : index.sharedFluids(c.path);
      final ids = activeFluids(hydro);
      pickValue(
        key == 'seam' ? 'Seam profile' : 'Fluid profile',
        existing is String ? existing : '',
        shared != null ? [for (final id in shared) _Option(id, '')] : [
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
          if (c.get(key) is List || c.get(key) is Map) descend(c, key);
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

  Widget properties(
    double width,
    double h,
    dynamic doc, {
    required bool preview,
  }) {
    activateBranch(validTrail(doc, crumbs));
    final c = _Cursor(this, doc);
    final maxSide = width - 490;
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
    final rows = <(_Cursor, dynamic)>[];
    void append(_Cursor branch) {
      final active = jsonEncode(branch.trail) == jsonEncode(crumbs);
      final entries = active
          ? visible
          : branch.value is Map
          ? (branch.value as Map).keys
          : Iterable.generate(branch.value.length as int);
      for (final key in entries) {
        rows.add((branch, key));
        final value = branch.get(key);
        if (value is! Map && value is! List) continue;
        final next = [...branch.trail, key];
        if (expanded.contains(jsonEncode(next))) {
          append(_Cursor(this, doc, next));
        }
      }
      if (active && (allKeys || q.isNotEmpty) && possible.isNotEmpty) {
        rows.add((branch, null));
        for (final key in possible) {
          rows.add((branch, key));
        }
      }
      if (branch.trail.isNotEmpty &&
          branch.value.isEmpty == true &&
          (!active || possible.isEmpty || !allKeys)) {
        rows.add((branch, null));
      }
    }

    final selected =
        [
          ...visible,
          ...possible,
        ].where((k) => '$k' == selectedKey).firstOrNull ??
        visible.firstOrNull ??
        possible.firstOrNull;
    final details = selected != null && (selectedKey.isNotEmpty || q.isNotEmpty);
    final side = width >= 760 && (preview || details)
        ? paneWidth('Inspector', (width * .29).clamp(260.0, 342.0),250,maxSide) : 0.0;
    settingsSide = side > 0;
    final w = width - side;
    if (c.value is! List && c.value is! Map) {
      return scalarRoot(w, h, doc);
    }
    append(q.isEmpty ? _Cursor(this, doc, []) : c);
    final tall = w < 525;
    if (revealBranch || q.isNotEmpty) {
      final first = rows.indexWhere((r)=>jsonEncode(r.$1.trail)==jsonEncode(crumbs));
      branchOffset = math.max(0,first-2) * (tall ? 68.0 : 36.0);
      revealBranch = false;
    }
    final add = list ? 'Add item' : 'Add property';
    final allowed =
        !list || c.value.length < (c.schema['maxItems'] ?? double.infinity);
    void insert() {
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
    }

    final crumbBar = Row(
      children: [
        if (crumbs.isNotEmpty)
          tool(
            'Up one level',
            () => setState(() {
              expanded.remove(jsonEncode(crumbs));
              selectedKey = '${crumbs.removeLast()}';
              filter = '';
            }),
            icon: ArcaneIcon.arrowUp,
          ),
        if (crumbs.isNotEmpty && w > 400)
          tool(
            'Root',
            () => setState(() {
              crumbs.clear();
              expanded.clear();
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
        tool(
          'Search nested',
          searchNested,
          icon: tall ? ArcaneIcon.search : null,
        ),
        if (tall)
          tool(add, allowed ? insert : null, icon: ArcaneIcon.plus)
        else
          action(add, allowed ? insert : null, primary: true),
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
    final area = math.max(1.0, h - _filterHeight);
    Widget inspector(double width,double height) {
      final previewHeight=paneWidth('Preview height',math.min(details ? height*.5 : height-8,width*.95+76),
          165,math.max(165,height-(details ? 152 : 8)));
      return Container(
      color: paint.panel,
      child:scroll(stack([
        if (preview) ...[
          resourcePreview(previewHeight,small:true),
          if(details && height>317) rowDivider('Preview height',previewHeight,165,height-152),
        ],
        if (details)
          inset(detail(c, selected),x:12,y:10),
      ],gap:0),height,id:'resource-side-$path'),
    );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: stack([
            filterHeader(crumbBar, controls),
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
                key: ValueKey('$path-$q-$allKeys'),
                itemCount: rows.length,
                scrollTop: branchOffset,
                itemExtent: tall ? 68 : 36,
                height: area,
                itemBuilder: (_, i) {
                  final (branch, key) = rows[i];
                  if (key == null) {
                    final pad = math.min(
                      10.0 + branch.trail.length * 14,
                      w * .25,
                    );
                    return Container(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.only(left: pad),
                      child: label(
                        branch.value.isEmpty == true &&
                                (possible.isEmpty ||
                                    !allKeys ||
                                    jsonEncode(branch.trail) !=
                                        jsonEncode(crumbs))
                            ? 'Empty'
                            : 'Available settings   ·   ${possible.length}',
                        size: 12,
                        muted: true,
                      ),
                    );
                  }
                  final focused =
                      selectedKey == '$key' &&
                      jsonEncode(branch.trail) == jsonEncode(crumbs);
                  return propertyRow(branch, key, w, focused, i.isOdd);
                },
              ),
          ], gap: 0),
        ),
        if (side > 0) ...[
          paneDivider('Inspector',side,h,250,maxSide),
          SizedBox(width:side-6,height:h,child:inspector(side-6,h)),
        ],
      ],
    );
  }

  Widget propertyRow(_Cursor c, dynamic key, double w, bool focused, bool odd) {
    final has = c.has(key);
    final schema = has ? c.selected(key) : c.choices(key).first;
    final value = c.get(key);
    final summaryText = summary(value);
    final title = key is int ? 'Item ${key + 1}' : '$key';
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
    final colWidth = (w * .35).clamp(170.0, 310.0);
    final depth = c.trail.length;
    final pointer = settingPointer([...c.trail, key]);
    final open = isComplex && expanded.contains(jsonEncode([...c.trail, key]));
    final description = Schemas.description(schema);
    final help = [
      pointer,
      if (description.isNotEmpty) description,
      [
        if (schema['x-label'] != null) schema['x-label'],
        c.required(key) ? 'Required' : 'Optional',
        if (schema['default'] != null)
          'Default   ${summary(schema['default'])}',
      ].join('   ·   '),
    ].join('\n');
    void control() {
      if (has && isComplex) {
        descend(c, key);
      } else if (has && value is bool && !listed) {
        c.put(key, !value);
      } else if (has && !pick) {
        setState(() {
          activateBranch(c.trail);
          selectedKey = '$key';
        });
      } else {
        chooseProperty(c, key, schema);
      }
    }

    final name = _Press(
      titleKey,
      control,
      fill: true,
      flat: true,
      height: 36,
      padding: 0,
      child: Row(
        spacing: 6,
        children: [
          SizedBox(width: math.min(6, depth) * 14.0 + 4),
          SizedBox(
            width: 14,
            child: isComplex
                ? (open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(
                    size: IconSize.xs,
                  )
                : !has
                ? ArcaneIcon.plus(size: IconSize.xs)
                : null,
          ),
          Expanded(
            child: label(
              title,
              mono: true,
              size: 12,
              muted: !has && !c.required(key),
            ),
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
        flat: true,
        padding: 10,
        height: w < 525 ? 32 : 36,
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
      editor = _switch(
        label: titleKey,
        inline: true,
        value: value,
        onChanged: (v) => c.put(key, v),
      );
    } else if (isComplex || pick || value == null) {
      editor = _Press(
        'Edit $titleKey',
        value == null ? () => changeForm(c, key) : control,
        fill: true,
        flat: true,
        height: w < 525 ? 32 : 36,
        padding: 10,
        child: Row(
          spacing: 6,
          children: [
            if (image != null)
              blockIcon(
                image,
                26,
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
            if (!isComplex) ArcaneIcon.chevronDown(size: IconSize.xs),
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
        focus: control,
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
        if (multi || (!settingsSide && (value is num || schema['default'] is num ||
            key == 'dimensionHeight' || (key is String && !c.available.containsKey(key)))))
          tool(
            'Details $titleKey',
            () => selectKey(c, key),
            icon: ArcaneIcon.slidersHorizontal,
            tip: 'Value controls and formats',
            padding: 4,
          ),
        if (value is String &&
            !pick &&
            (value.length > 60 || value.contains('\n')))
          tool(
            'Edit text',
            () => editText(c, key, value),
            icon: ArcaneIcon.maximize,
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
    final field = !has || isComplex || pick || value == null
        ? editor
        : Row(
            children: [
              const SizedBox(width: 8),
              if (value is bool)
                editor
              else if (value is num)
                SizedBox(width: math.min(150.0, w * .26), child: editor)
              else
                Expanded(child: editor),
              if (value is bool || value is num)
                Expanded(
                  child: _Press(
                    'Select $pointer',
                    control,
                    fill: true,
                    flat: true,
                    height: w < 525 ? 32 : 36,
                    padding: 0,
                    child: const SizedBox.shrink(),
                  ),
                ),
            ],
          );
    return _SettingRow(
      focused ? paint.selected : paint.propertyBackground(depth, odd),
      help,
      Container(
        height: w < 525 ? 68 : 36,
        padding: const EdgeInsets.only(right: 6),
        child: w < 525
            ? stack([
                Row(
                  children: [
                    Expanded(child: name),
                    buttons,
                  ],
                ),
                SizedBox(height: 32, child: field),
              ], gap: 0)
            : Row(
                children: [
                  SizedBox(width: colWidth + 14, child: name),
                  Container(width: 1, height: 36, color: paint.divider),
                  Expanded(child: field),
                  buttons,
                ],
              ),
      ),
      key: ValueKey('$path/$pointer'),
    );
  }

  Widget detail(_Cursor c, dynamic key) {
    final has = c.has(key);
    final value = c.get(key);
    final schema = has ? c.selected(key) : c.choices(key).first;
    final choices = c.choices(key);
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
            advanced: true,
            pack: pack,
          )
        : null;
    final fallback = schema['default'];
    return stack([
      heading(key is int ? 'Item ${key + 1}' : '$key'),
        label(
          settingPointer([...c.trail, key]),
          mono: true,
          size: 12,
          selectable: true,
          wrap: true,
        ),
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
      if (choices.length > 1)
        hint('Formats   ${choices.map((e) => e["x-label"]).join(" / ")}'),
      if (schema['x-registry'] != null)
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
        if (!settingsSide && has && key is int) ...[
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
      ]),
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
            _switch(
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
                constraints: const BoxConstraints(maxWidth: 70),
                child: label(error!, size: 11, color: const Color(0xffe66870)),
              ),
              ArcaneIcon.undo2(size: IconSize.xs),
            ],
          ),
        ),
    ],
  );
}
