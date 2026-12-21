part of 'studio.dart';

typedef _LinkTemplate = void Function(Pack next, String key);

extension _Templates on _Studio {
  Future<Json> templateList() async {
    final stored = await host.read('templates');
    return stored == null ? {} : jsonDecode(stored) as Json;
  }

  Uint8List? templatePreview(StudioTemplate item) {
    final source = item.source;
    if (item.project || item.type == 'regions') {
      return sketch(
        source,
        MapRequest(
          'BIOME',
          region: item.project ? null : item.key,
          size: 96,
          scale: 12,
        ),
        seed,
      ).image;
    }
    final object = item.index
        .targets('objects')
        .where((s) => s.endsWith('.iob'))
        .firstOrNull;
    if (object != null) {
      return objectUI.icon(source.files[object]!, widget.atlas);
    }
    final png = item.index.targets('images').firstOrNull;
    if (png != null) {
      final image = im.decodePng(source.files[png]!);
      if (image != null) {
        return im.encodePng(im.copyResize(image, width: 80, height: 80));
      }
    }
    final blocks = item.index.blocks.keys
        .map(normalizeBlock)
        .where(widget.atlas.blocks.contains)
        .toSet()
        .take(3)
        .toList();
    if (blocks.isEmpty) return null;
    final image = im.Image(width: 96, height: 96, numChannels: 4);
    for (final (i, block) in blocks.reversed.indexed) {
      final tile = im.copyResize(
        widget.atlas.render(block),
        width: 62,
        height: 62,
      );
      final offset = blocks.length == 1 ? 17 : i * 34 ~/ (blocks.length - 1);
      im.compositeImage(image, tile, dstX: offset, dstY: offset);
    }
    return im.encodePng(image);
  }

  Future<void> addTemplate(
    StudioTemplate item,
    String collection,
    bool favorite,
  ) async {
    final library = await templateList();
    final id = 'template-${DateTime.now().microsecondsSinceEpoch}';
    Uint8List? preview;
    try {
      preview = templatePreview(item);
    } on Exception {
      // The original files remain available even without a thumbnail.
    }
    library[id] = {
      'name': item.name,
      'collection': collection.trim(),
      'favorite': favorite,
      'root': item.root,
      'count': item.source.files.length,
      if (preview != null) 'preview': base64Encode(preview),
    };
    await host.write(id, base64Encode(item.zip()));
    await host.write('templates', jsonEncode(library));
  }

  void saveTemplate(String file) {
    final project = file.startsWith('dimensions/');
    final paths = project
        ? pack.files.keys.toList()
        : index.dependencies(file).toList();
    final missing = paths.where((p) => !pack.files.containsKey(p)).toList();
    final selected = <String>{};
    String name = words(loadKey(file).split('/').last),
        collection = '',
        filter = '';
    bool favorite = false;
    late final List<TemplateField> fields;
    try {
      fields = StudioTemplate.fields(pack, file, widget.schemas);
    } catch (e) {
      setState(() => message = 'Cannot read $file. $e');
      return;
    }
    panel('Save as template', (w, h) {
      final choices = fields
          .where((f) => f.label.toLowerCase().contains(filter.toLowerCase()))
          .toList();
      return scroll(
        stack([
          label(file, bold: true, wrap: true),
          hint(
            project
                ? 'Includes the whole project (${paths.length} files).'
                : 'Includes ${paths.length - 1} linked files. Each use creates a separate copy.',
          ),
          if (missing.isNotEmpty)
            Text('Missing ${missing.join(", ")}', color: TextColor.error),
          TextInput(
            label: 'Template name',
            value: name,
            onChanged: (s) => setState(() => name = s),
          ),
          TextInput(
            label: 'Collection',
            value: collection,
            onChanged: (s) => setState(() => collection = s),
          ),
          Checkbox(
            label: 'Favorite',
            value: favorite,
            onChanged: (v) => setState(() => favorite = v),
          ),
          if (fields.isNotEmpty) ...[
            group('Starting parameters   ·   ${selected.length} selected'),
            hint(
              'Select the settings to ask for each time you use this template.',
            ),
            searchBox(
              'Filter parameters',
              filter,
              (s) => setState(() => filter = s),
            ),
            if (choices.isNotEmpty)
              ListView.builder(
                key: ValueKey('template-fields-$filter'),
                itemCount: choices.length,
                itemExtent: 32,
                height: math.min(160, choices.length * 32.0),
                itemBuilder: (_, i) {
                  final f = choices[i];
                  return rowItem(
                    'Parameter ${f.label}',
                    () => setState(() {
                      if (!selected.add(f.id)) selected.remove(f.id);
                    }),
                    text: f.label,
                    active: selected.contains(f.id),
                    leading: selected.contains(f.id)
                        ? ArcaneIcon.check(size: IconSize.sm)
                        : const SizedBox(width: 16),
                    trailing: Container(
                      constraints: BoxConstraints(maxWidth: w * .32),
                      child: label('${f.value}', muted: true, size: 12),
                    ),
                  );
                },
              ),
          ],
          bar([
            action(
              'Save template',
              busy || name.trim().isEmpty || missing.isNotEmpty
                  ? null
                  : () => run(() async {
                      final item = StudioTemplate.capture(
                        index,
                        file,
                        name,
                        widget.schemas,
                        editable: selected,
                      );
                      await addTemplate(item, collection, favorite);
                      if (mounted) {
                        closePanel();
                        message = 'Saved ${item.name} in My templates.';
                      }
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
        id: 'save-template',
      );
    });
  }

  void templateLibrary({String? type, _LinkTemplate? linked}) => run(() async {
    final library = await templateList();
    String term = '';
    bool favorites = false;
    if (!mounted) return;
    void organizeTemplate(String id, void Function() show) {
      final meta = library[id] as Json;
      final name = meta['name'];
      String group = meta['collection'];
      bool remove = false;
      panel(
        'Organize $name',
        (w, h) => scroll(
          stack([
            TextInput(
              label: 'Collection',
              value: group,
              onChanged: (s) => setState(() => group = s),
            ),
            if (remove)
              hint(
                'Remove the saved template from this device? Drafts keep their own files.',
              ),
            bar([
              if (!remove)
                action(
                  'Save collection',
                  busy
                      ? null
                      : () => run(() async {
                          final next = {
                            ...library,
                            id: {...meta, 'collection': group.trim()},
                          };
                          await host.write('templates', jsonEncode(next));
                          library.addAll(next);
                          show();
                        }),
                  primary: true,
                ),
              action(
                remove ? 'Confirm removal' : 'Remove template',
                busy
                    ? null
                    : () => run(() async {
                        if (!remove) {
                          remove = true;
                          return;
                        }
                        final next = {...library}..remove(id);
                        await host.write('templates', jsonEncode(next));
                        library.remove(id);
                        await host.write(id, '');
                        show();
                      }),
              ),
              action('Back', show),
            ]),
          ]),
          h,
        ),
      );
    }

    void open(String id, void Function() show) => run(() async {
      if (!RegExp(r'^template-[0-9]+$').hasMatch(id)) {
        throw const FormatException('Invalid template ID.');
      }
      final encoded = await host.read(id);
      if (encoded == null) {
        throw const FormatException('Missing template archive.');
      }
      final item = StudioTemplate.open(base64Decode(encoded), widget.schemas);
      if (mounted) {
        useTemplate(
          item,
          show,
          type: type,
          linked: linked,
          organize: () => organizeTemplate(id, show),
        );
      }
    });

    void show() {
      panel('My templates', (w, h) {
        final list = library.keys
            .where((id) {
              final meta = library[id];
              final kind = Schemas.forPath(meta['root']);
              return (type == null ||
                      type == kind ||
                      type == 'objects' && kind == 'procedural') &&
                  (!favorites || meta['favorite'] == true) &&
                  '${meta["name"]} ${meta["collection"]} ${meta["root"]}'
                      .toLowerCase()
                      .contains(term.toLowerCase());
            })
            .toList()
            .reversed
            .toList();
        return scroll(
          stack([
            bar([
              if (widget.catalog != null &&
                  (type == null || _builtInTypes.contains(type)))
                action(
                  'Browse Iris templates',
                  () => builtIns(show, type: type, linked: linked),
                ),
              action(
                'Import template ZIP',
                busy
                    ? null
                    : () => run(() async {
                        final bytes = await host.pick('zip');
                        if (bytes == null) return;
                        final item = StudioTemplate.open(bytes, widget.schemas);
                        await addTemplate(item, 'Imported', false);
                        library.addAll(await templateList());
                        favorites = false;
                        term = '';
                        message = 'Imported ${item.name}.';
                      }),
              ),
              tool(
                'Favorites',
                () => setState(() => favorites = !favorites),
                active: favorites,
              ),
            ]),
            searchBox(
              'Search templates and collections',
              term,
              (s) => setState(() => term = s),
            ),
            if (type != null) hint('Showing $type templates.'),
            if (list.isEmpty)
              hint(
                library.isEmpty
                    ? 'Use Manage resource or Export dimension to save your first template.'
                    : 'No templates match this selection.',
              ),
            if (list.isNotEmpty)
              ListView.builder(
                key: ValueKey('templates-$term-$favorites'),
                itemExtent: 66,
                itemCount: list.length,
                height: math.min(math.max(132, h - 155), list.length * 66.0),
                itemBuilder: (_, i) {
                  final id = list[i];
                  final meta = library[id] as Json;
                  final name = meta['name'], fav = meta['favorite'] == true;
                  return Row(
                    children: [
                      Expanded(
                        child: _Press(
                          'Open template $name',
                          busy ? null : () => open(id, show),
                          fill: true,
                          height: 62,
                          child: Row(
                            spacing: 10,
                            children: [
                              if (meta['preview'] != null)
                                Image.memory(
                                  base64Decode(meta['preview']),
                                  width: 48,
                                  height: 48,
                                  alt: name,
                                )
                              else
                                fileIcon(meta['root']),
                              Expanded(
                                child: stack([
                                  label(name, bold: true),
                                  label(
                                    '${meta["root"]}   ·   ${meta["count"]} files',
                                    size: 11,
                                    muted: true,
                                  ),
                                  if (meta['collection'] != '')
                                    label(
                                      meta['collection'],
                                      size: 11,
                                      color: paint.link,
                                    ),
                                ], gap: 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                      tool(
                        'Favorite $name',
                        busy
                            ? null
                            : () => run(() async {
                                final next = {
                                  ...library,
                                  id: {...meta, 'favorite': !fav},
                                };
                                await host.write('templates', jsonEncode(next));
                                library.addAll(next);
                              }),
                        active: fav,
                        icon: ArcaneIcon.star,
                      ),
                    ],
                  );
                },
              ),
            if (history == null)
              hint(
                'Open a project before adding a component. Dimension templates open as new drafts.',
              ),
          ]),
          h,
          id: 'template-library',
        );
      });
    }

    show();
  });

  static const _builtInTypes = [
    'regions',
    'biomes',
    'caves',
    'generators',
    'procedural',
    'objects',
    'structures',
    'expressions',
    'spawners',
    'entities',
    'loot',
  ];

  void builtIns(void Function() back, {String? type, _LinkTemplate? linked}) {
    String source = type == 'spawners' || type == 'entities'
        ? 'underworld'
        : 'overworld';
    String kind = type ?? 'regions', query = '';
    final editions = <String, ResourceIndex>{};
    final catalog = widget.catalog!;
    void show() => panel('Iris templates', (w, h) {
      final library = editions.putIfAbsent(
        source,
        () => PackInspector(widget.schemas).index(catalog.components(source)),
      );
      final paths = library.byType[kind] ?? const <String>[];
      String name(String file) {
        if (kind == 'structures') {
          return catalog.landmarks[loadKey(file)]!.name;
        }
        if (kind == 'regions') {
          return catalog.regions[loadKey(file).split('/').last]!.name;
        }
        if (kind == 'biomes') {
          return library.pack.read(file)['name'] ?? loadKey(file);
        }
        return words(loadKey(file).split('/').last);
      }

      final list = [
        for (final file in paths)
          if (query.isEmpty ||
              '${name(file)} $file'.toLowerCase().contains(query.toLowerCase()))
            file,
      ];
      return scroll(
        stack([
          bar([
            tool('Back', back),
            for (final s in ['overworld', 'underworld'])
              tool(
                words(s),
                () => setState(() => source = s),
                active: source == s,
                tab: true,
              ),
          ]),
          if (type == null || type == 'objects')
            bar([
              for (final t in _builtInTypes)
                if (type == null || t == 'objects' || t == 'procedural')
                  tool(
                    words(t),
                    () => setState(() {
                      kind = t;
                      query = '';
                    }),
                    active: kind == t,
                  ),
            ], gap: 2),
          searchBox(
            'Find an Iris template',
            query,
            (s) => setState(() => query = s),
          ),
          hint(
            '${list.length} ${list.length == 1 ? "template" : "templates"}   /   Each copy includes its dependencies.',
          ),
          if (paths.isEmpty)
            hint(
              'No ${words(kind).toLowerCase()} in ${words(source)}. Try the other pack.',
            ),
          if (list.isNotEmpty)
            ListView.builder(
              key: ValueKey('$source-$kind-$query'),
              itemExtent: 48,
              itemCount: list.length,
              height: math.min(math.max(144, h - 200), list.length * 48.0),
              itemBuilder: (_, i) {
                final file = list[i];
                final title = name(file);
                final count = library.dependencies(file).length;
                return _Press(
                  'Use $file',
                  busy
                      ? null
                      : () => run(() async {
                          final item = StudioTemplate.capture(
                            library,
                            file,
                            title,
                            widget.schemas,
                          );
                          Uint8List? preview;
                          try {
                            if (kind == 'biomes' || kind == 'regions') {
                              final biome = kind == 'regions'
                                  ? 'biomes/${item.source.read(file)["landBiomes"].first}.json'
                                  : file;
                              final model = biomeSketch(
                                item.source,
                                item.source.read(biome),
                                seed,
                              );
                              if (model.voxels.isNotEmpty) {
                                preview = model.render(
                                  widget.atlas,
                                  pixels: 360,
                                );
                              }
                            } else if (kind == 'procedural') {
                              preview = Growth(
                                item.source,
                                Recipe(item.source.read(file)),
                                seed,
                                0,
                              ).model().render(widget.atlas, pixels: 360);
                            } else if (kind == 'structures') {
                              final landmark =
                                  catalog.landmarks[loadKey(file)]!;
                              preview = objectUI
                                  .fixed(landmark.variants.first)
                                  .model
                                  .render(widget.atlas, pixels: 360);
                            } else if (kind == 'objects') {
                              preview = objectUI
                                  .fixed(item.source.files[file]!)
                                  .model
                                  .render(widget.atlas, pixels: 360);
                            }
                          } on FormatException {
                            // A component can still be copied if it requires the native preview.
                          }
                          useTemplate(
                            item,
                            show,
                            type: type,
                            linked: linked,
                            preview: preview,
                            initialRole:
                                BiomeRole.values
                                    .where(
                                      (role) =>
                                          library.usedBy[file]?.any(
                                            (link) =>
                                                link.trail.first == role.field,
                                          ) ??
                                          false,
                                    )
                                    .firstOrNull ??
                                BiomeRole.land,
                          );
                        }),
                  fill: true,
                  height: 46,
                  child: Row(
                    spacing: 9,
                    children: [
                      fileIcon(file),
                      Expanded(
                        child: stack([
                          label(title, bold: true),
                          label(file, size: 11, muted: true),
                        ], gap: 2),
                      ),
                      label(
                        '$count ${count == 1 ? "file" : "files"}',
                        size: 11,
                        muted: true,
                      ),
                    ],
                  ),
                );
              },
            ),
        ], gap: 7),
        h,
        id: 'iris-templates',
      );
    });
    show();
  }

  void useTemplate(
    StudioTemplate item,
    void Function() back, {
    String? type,
    _LinkTemplate? linked,
    void Function()? organize,
    Uint8List? preview,
    BiomeRole initialRole = BiomeRole.land,
  }) {
    var role = initialRole;
    String key = item.key;
    if (!item.project && history != null && pack.files.containsKey(item.root)) {
      key = '$key-copy';
    }
    final inputs = {
      for (final field in item.parameters) field.id: field.value.toString(),
    };
    final project = item.project;
    final target = project || history == null ? null : pack;
    final usable = project || target != null;
    const skip = 'Leave unassigned';
    String owner = skip;
    final owners = target == null || linked != null
        ? <String>[]
        : [
            for (final kind in switch (item.type) {
              'regions' => ['dimensions'],
              'biomes' => ['regions'],
              'objects' || 'procedural' => ['biomes', 'regions'],
              'spawners' ||
              'structures' ||
              'caves' => ['dimensions', 'regions', 'biomes'],
              _ => <String>[],
            })
              ...index.targets(kind),
          ];
    void show() => panel(item.name, (w, h) {
      String error = '';
      Map<String, String> paths = {};
      if (usable) {
        try {
          paths = item.destinations(target, key);
          for (final field in item.parameters) {
            field.parse(inputs[field.id]!);
          }
        } on FormatException catch (e) {
          error = e.message;
        }
      }
      final entries = paths.entries.toList();
      return scroll(
        stack([
          label(item.root, bold: true, wrap: true),
          if (preview != null)
            Image.memory(preview, alt: item.name, height: 152, fillWidth: true),
          if (!usable) hint('Open a project to add this component.'),
          if (usable) ...[
            TextInput(
              label: project ? 'New dimension key' : 'New resource key',
              value: key,
              onChanged: (v) => setState(() => key = v),
            ),
            if (owners.isNotEmpty)
              enumRow('placement', owner, [skip, ...owners], (s) {
                owner = s;
                show();
              }, title: item.type == 'biomes' ? 'Add to region' : 'Place in'),
            if (item.type == 'biomes' && owner != skip)
              bar([
                label('Biome role', muted: true),
                for (final r in BiomeRole.values)
                  tool(
                    r.label,
                    () => setState(() => role = r),
                    active: r == role,
                  ),
              ]),
            if (item.parameters.isNotEmpty) group('Starting parameters'),
            for (final f in item.parameters)
              if (f.value is bool)
                Checkbox(
                  label: f.label,
                  value: inputs[f.id] == 'true',
                  onChanged: (v) => setState(() => inputs[f.id] = v.toString()),
                )
              else if (f.schema['enum'] is List &&
                  (f.schema['enum'] as List).isNotEmpty)
                enumRow(
                  'Parameter ${f.label}',
                  inputs[f.id]!,
                  List<String>.from(f.schema['enum']),
                  (s) {
                    inputs[f.id] = s;
                    show();
                  },
                  title: f.label,
                )
              else
                TextInput(
                  label: f.label,
                  value: inputs[f.id]!,
                  onChanged: (v) => setState(() => inputs[f.id] = v),
                ),
            if (error.isNotEmpty) Text(error, color: TextColor.error),
            if (entries.isNotEmpty) ...[
              group('${paths.length} files'),
              ListView.builder(
                itemCount: entries.length,
                itemExtent: 28,
                height: math.min(140, entries.length * 28.0),
                itemBuilder: (_, i) {
                  final e = entries[i];
                  return rowItem(
                    e.value,
                    null,
                    text: e.key == e.value ? e.key : '${e.key} → ${e.value}',
                    leading: fileIcon(e.key),
                    tip: e.value,
                  );
                },
              ),
              hint(
                project
                    ? 'Creates an independent draft.'
                    : owner == skip
                    ? 'Existing files stay untouched. Links in the copies follow the new keys.'
                    : 'Adds a placement in $owner. Undo reverses the entire import.',
              ),
            ],
          ],
          bar([
            if (usable)
              action(
                project ? 'Create from template' : 'Add to project',
                error.isNotEmpty || busy
                    ? null
                    : () {
                        try {
                          final copy = item.instantiate(target, key, inputs);
                          final file = paths[item.root]!;
                          final next = owner == skip
                              ? copy
                              : copy.attach(owner, file, role: role);
                          closePanel();
                          if (project) {
                            setState(() => load(next));
                          } else if (linked != null) {
                            linked(next, referenceKey(type!, file));
                          } else {
                            change(() => history!.edit(next));
                            openResource(file);
                          }
                        } catch (e) {
                          setState(() => message = e.toString());
                        }
                      },
                primary: true,
              ),
            action(
              'Export template ZIP',
              busy
                  ? null
                  : () => run(() async {
                      await host.save(
                        '${item.key.split("/").last}-template.zip',
                        item.zip(),
                      );
                    }),
            ),
            if (organize != null) action('Organize', organize),
            action('Back', back),
          ]),
        ]),
        h,
        id: 'use-${item.root}',
      );
    });
    show();
  }
}
