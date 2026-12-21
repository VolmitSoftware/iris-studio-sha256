part of 'studio.dart';

extension _Editor on _Studio {
  void openResource(String file) {
    setState(() {
      path = file;
      placementQuery = '';
      newKey = '';
      tab = 'Resources';
      query = '';
      crumbs.clear();
      message = '';
    });
  }

  Widget workspace(double width) {
    final h = history!;
    final health = pack.health;
    return stack([
      bar([
        action(
          'Projects',
          busy
              ? null
              : () => setState(() {
                  history = null;
                  message = '';
                }),
        ),
        title(pack.key),
        action(
          'Undo',
          h.canUndo
              ? () => change(() {
                  h.undo();
                  crumbs.clear();
                })
              : null,
        ),
        action(
          'Redo',
          h.canRedo
              ? () => change(() {
                  h.redo();
                  crumbs.clear();
                })
              : null,
        ),
        action(
          advanced ? 'Advanced' : 'Guided',
          () => setState(() => advanced = !advanced),
        ),
        action(
          'Export dimension',
          () => setState(() => tab = 'Export'),
          primary: true,
        ),
      ]),
      bar([
        for (final name in [
          'Overview',
          'Resources',
          'History',
          'Preview',
          'Export',
        ])
          action(
            name,
            () => setState(() {
              tab = name;
              message = '';
              query = '';
              if (name == 'Resources') path = '';
            }),
            quiet: tab != name,
            primary: tab == name,
          ),
      ]),
      switch (tab) {
        'Resources' => pack.files.containsKey(path) ? editor() : resources(),
        'History' => versions(),
        'Preview' => generation(),
        'Export' => stack([
          heading('Export ${pack.key}.zip'),
          hint(
            'The ZIP contains the entire pack under ${pack.key}/. Extract it into an unused Iris packs directory.',
          ),
          diagnostics(health),
          bar([
            action(
              'Save ZIP',
              health.errors.isEmpty ? () => saveZip() : null,
              primary: true,
            ),
            if (host.canExportFolder)
              action(
                'Export pack folder',
                health.errors.isEmpty
                    ? () => run(() async {
                        final source = pack;
                        if (await host.exportFolder(source)) {
                          message =
                              'Exported ${source.key}/ for Iris or a Git handoff.';
                        }
                      })
                    : null,
              ),
            action('Save as template', () => saveZip(template: true)),
            if (picture != null)
              action(
                'Save screenshot',
                () => run(() async {
                  await host.save('${pack.key}.png', picture!);
                }),
              ),
          ]),
          hint(
            'A template is a complete copy. Open its ZIP to edit an independent draft.',
          ),
        ]),
        _ => stack([
          heading('Dimension overview'),
          bar([
            for (final count in health.counts.entries)
              action(
                '${count.value} ${count.key}',
                () => setState(() {
                  tab = 'Resources';
                  path = '';
                  query = '${count.key}/';
                }),
              ),
          ]),
          bar([
            action(
              'World settings',
              () => openResource(pack.dimension),
              primary: true,
            ),
            action(
              'New resource',
              () => setState(() {
                tab = 'Resources';
                path = '';
                query = '';
              }),
            ),
          ]),
          diagnostics(health),
        ]),
      },
    ], gap: 22);
  }

  void saveZip({bool template = false}) => run(() async {
    final name = '${pack.key}${template ? "-template" : ""}.zip';
    if (await host.save(name, pack.zip())) message = 'Exported $name';
  });

  Widget diagnostics(Health health) => stack([
    heading('Project health'),
    if (health.errors.isEmpty)
      const Text('Local reference checks passed.', color: TextColor.success),
    for (final error in health.errors.take(24))
      Text(error, color: TextColor.error),
    if (health.notes.isNotEmpty) heading('Design observations · optional'),
    for (final note in health.notes.take(16)) hint(note),
    hint(
      'Local checks cover build limits and common references. Verify generation with Iris before distributing the pack.',
    ),
  ], gap: 8);

  Widget versions() {
    final h = history!;
    return stack([
      heading('Session history'),
      for (final (i, snapshot) in h.versions.indexed.toList().reversed)
        bar([
          action(
            'Revision ${i + 1}',
            () => change(() {
              h.index = i;
              crumbs.clear();
            }),
            primary: i == h.index,
          ),
          if (i == 0)
            hint('Opened project')
          else
            hint(
              {...snapshot.files.keys, ...h.versions[i - 1].files.keys}
                  .where((p) => snapshot.files[p] != h.versions[i - 1].files[p])
                  .join(', '),
            ),
        ]),
    ]);
  }

  Widget generation() {
    if (!host.hasEngine) {
      return stack([
        heading('Iris generation'),
        hint(
          'Export a ZIP and open it in Iris Studio desktop with the generation engine installed.',
        ),
        action('Export dimension ZIP', () => saveZip()),
      ]);
    }
    return stack([
      heading('Iris chunk preview'),
      hint('Generation uses a temporary copy of this draft.'),
      bar([
        number('World seed', seed, (v) => seed = v.toInt()),
        number('Chunk X', cx, (v) => cx = v.toInt()),
        number('Chunk Z', cz, (v) => cz = v.toInt()),
      ]),
      bar([
        action(
          'Generate chunk',
          busy || pack.health.errors.isNotEmpty || invalid.isNotEmpty
              ? null
              : () => run(() async {
                  final source = pack;
                  final result = await host.generate(source, seed, cx, cz);
                  if (history?.current != source) return;
                  chunk = result;
                  cut = null;
                  picture = landscape.surface(result);
                }),
          primary: true,
        ),
      ]),
      if (chunk case final result?) ...[
        bar([
          action(
            'Surface',
            () => setState(() {
              cut = null;
              picture = landscape.surface(result);
            }),
          ),
          for (final y in [64, 32, 0, -32])
            if (y >= result.minY && y < result.minY + result.height)
              action(
                'Y $y',
                () => setState(() {
                  cut = y;
                  picture = landscape.surface(result, cut: y);
                }),
                primary: y == cut,
              ),
        ]),
        Image.memory(picture!, alt: 'Generated chunk', height: 360),
        hint('Generated palette · ${result.palette.join(', ')}'),
        action(
          'Save screenshot',
          () => run(() async {
            await host.save('${pack.key}.png', picture!);
          }),
        ),
      ],
    ]);
  }

  Widget resources() {
    final files =
        pack.files.keys
            .where((p) => p.toLowerCase().contains(query.toLowerCase()))
            .toList()
          ..sort();
    final next = '$resourceType/$newKey.json';
    return stack([
      heading('Resources'),
      TextInput(
        label: 'Filter by path',
        value: query,
        onChanged: (s) => setState(() => query = s),
      ),
      bar([
        for (final name in files.take(60))
          action(name, () => openResource(name)),
      ]),
      if (files.length > 60)
        hint('Showing 60 of ${files.length}. Narrow the search to see more.'),
      heading('New resource'),
      bar([
        for (final type in widget.schemas.types)
          action(
            type,
            () => setState(() => resourceType = type),
            primary: type == resourceType,
            quiet: type != resourceType,
          ),
      ]),
      TextInput(
        label: 'Resource key',
        value: newKey,
        onChanged: (s) => setState(() => newKey = s),
      ),
      bar([
        action(
          'Create $resourceType',
          newKey.split('/').every(identifier.hasMatch) &&
                  !pack.files.containsKey(next)
              ? () {
                  final value = widget.schemas.initial(
                    resourceType,
                    widget.schemas.root(resourceType),
                  );
                  change(() => history!.edit(pack.write(next, value)));
                  newKey = '';
                  openResource(next);
                }
              : null,
          primary: true,
        ),
        for (final ext in ['iob', 'png'])
          action(
            'Import .$ext',
            identifier.hasMatch(newKey)
                ? () => run(() async {
                    final dest =
                        '${ext == "png" ? "images" : "objects"}/$newKey.$ext';
                    if (pack.files.containsKey(dest)) {
                      throw StateError('Choose a new key');
                    }
                    final data = await host.pick(ext);
                    if (data != null) {
                      change(() => history!.edit(pack.write(dest, data)));
                      newKey = '';
                      openResource(dest);
                    }
                  })
                : null,
          ),
      ]),
    ]);
  }

  Widget editor() {
    final back = action(
      'All resources',
      () => setState(() {
        path = '';
        query = '';
      }),
    );
    final file = pack.files[path]!;
    Json? root;
    if (path.endsWith('.json')) {
      try {
        root = pack.read(path);
      } on FormatException {
        root = null;
      }
    }
    if (root == null) {
      return stack([
        back,
        heading(path),
        if (path.startsWith('objects/') && path.endsWith('.iob')) lab(),
        hint('${file.length} bytes'),
        if (path.endsWith('.png')) Image.memory(file, alt: path, height: 320),
        action(
          'Save file',
          () => run(() async {
            await host.save(path.split('/').last, file);
          }),
        ),
      ]);
    }
    final doc = root;
    final type = path.split('/').first, schemas = widget.schemas;
    Json schema = schemas.root(type);
    dynamic value = doc;
    for (final key in crumbs) {
      value = value[key];
      schema = schemas.resolve(
        type,
        (key is int ? schema['items'] : schema['properties']?[key]) ??
            <String, dynamic>{},
        value,
      );
    }
    void commit(void Function() update) {
      change(() {
        update();
        history!.edit(pack.write(path, doc));
      });
    }

    void enter(dynamic key) => setState(() {
      crumbs.add(key);
      query = '';
    });
    String label(dynamic key) => key is int
        ? 'Item ${key + 1}'
        : advanced
        ? '$key'
        : '$key'.replaceAllMapped(
            RegExp('[A-Z]'),
            (m) => ' ${m[0]!.toLowerCase()}',
          );
    final available = <String, dynamic>{...?(schema['properties'] as Json?)};
    final keys = value is List
        ? List.generate(value.length, (i) => i)
        : (value as Map).keys.toList();
    return stack([
      bar([
        back,
        action(path, () => openResource(path), primary: crumbs.isEmpty),
        for (final (i, key) in crumbs.indexed)
          action(
            label(key),
            () => setState(() {
              crumbs.length = i + 1;
              query = '';
            }),
            primary: i == crumbs.length - 1,
          ),
      ]),
      if (!advanced && crumbs.isEmpty && ['regions', 'biomes'].contains(type))
        assistant(type),
      if (crumbs.isEmpty && type == 'procedural') lab(recipe: doc),
      if (crumbs.isEmpty && (pack.health.links[path]?.isNotEmpty ?? false))
        bar([
          hint('Uses'),
          for (final target in pack.health.links[path]!)
            action(
              target,
              pack.files.containsKey(target)
                  ? () => openResource(target)
                  : null,
              quiet: true,
            ),
        ]),
      if (keys.length + available.length > 10)
        TextInput(
          label: 'Find a setting',
          value: query,
          onChanged: (s) => setState(() => query = s),
        ),
      for (final key in keys.where(
        (k) => '$k'.toLowerCase().contains(query.toLowerCase()),
      ))
        field(
          label(key),
          key,
          value[key],
          schemas.resolve(
            type,
            (key is int ? schema['items'] : available[key]) ??
                <String, dynamic>{},
            value[key],
          ),
          () => enter(key),
          (v) => commit(() {
            value[key] = v;
            if (key == 'block' && available.containsKey('data')) {
              if (state.isEmpty) {
                value.remove('data');
              } else {
                value['data'] = Map<String, String>.of(state);
              }
            }
          }),
          key == 'block' && available.containsKey('data')
              ? {
                  if (value['data'] is Map)
                    for (final e in (value['data'] as Map).entries)
                      '${e.key}': '${e.value}',
                }
              : null,
          () => commit(() {
            if (key is int) {
              value.removeAt(key);
            } else {
              value.remove(key);
            }
          }),
        ),
      if (value is List)
        bar([
          action(
            'Add item',
            () => commit(
              () => value.add(
                schemas.initial(type, schema['items'] ?? <String, dynamic>{}),
              ),
            ),
            primary: true,
          ),
          if (value.isNotEmpty)
            action(
              'Duplicate last',
              () => commit(() => value.add(jsonDecode(jsonEncode(value.last)))),
            ),
        ]),
      if (value is Json && available.isNotEmpty) ...[
        heading('Add setting'),
        bar([
          for (final entry in available.entries.where(
            (e) =>
                !value.containsKey(e.key) &&
                e.key.toLowerCase().contains(query.toLowerCase()),
          ))
            action(
              label(entry.key),
              () => commit(() {
                value[entry.key] = schemas.initial(type, entry.value);
                query = '';
              }),
            ),
        ]),
      ],
    ]);
  }

  Widget field(
    String label,
    dynamic key,
    dynamic value,
    Json schema,
    void Function() enter,
    void Function(dynamic) write,
    Map<String, String>? data,
    void Function() remove,
  ) {
    final complex = value is Map || value is List;
    final options = [
      ...?schema['enum'] as List?,
      for (final o in schema['oneOf'] ?? [])
        if (o['const'] != null) o['const'],
    ];
    final description = (schema['description'] as String?)
        ?.split('\n')
        .elementAtOrNull(1);
    final id = '$path/$crumbs/$key';
    return Card(
      fillWidth: true,
      padding: const EdgeInsets.all(14),
      child: stack([
        bar([
          if (complex)
            action('$label  ·  ${value.length}', enter)
          else if (value is bool)
            Checkbox(label: label, value: value, onChanged: write)
          else if (key == 'block' && value is String)
            action(
              '$label  ·  $value',
              () => browse((s) => write('minecraft:$s'), value, data),
            )
          else if (options.isNotEmpty && options.length <= 12) ...[
            Text(label),
            for (final o in options)
              action('$o', () => write(o), primary: o == value),
          ] else
            _Input(
              key: ValueKey('$id=$value'),
              label: label,
              value: value,
              schema: schema,
              write: write,
            ),
          action('Remove', remove, quiet: true),
        ]),
        if (!advanced && description != null && description.isNotEmpty)
          hint(description),
      ], gap: 6),
    );
  }
}

class _Input extends StatefulWidget {
  final String label;
  final dynamic value;
  final Json schema;
  final void Function(dynamic) write;
  const _Input({
    super.key,
    required this.label,
    required this.value,
    required this.schema,
    required this.write,
  });
  @override
  State<_Input> createState() => _InputState();
}

class _InputState extends State<_Input> {
  String? text, error;
  void save() {
    try {
      final value = Schemas.parse(
        text ?? '',
        widget.schema['type'] ?? Schemas.kind(widget.value),
        widget.schema,
      );
      widget.write(value);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => bar([
    SizedBox(
      width: 248,
      child: TextInput(
        label: widget.label,
        value: text ?? '${widget.value}',
        error: error,
        onChanged: (v) => setState(() {
          text = v;
          error = null;
        }),
        onSubmitted: (_) => save(),
      ),
    ),
    if (text != null) action('Set', save, primary: true),
  ]);
}
