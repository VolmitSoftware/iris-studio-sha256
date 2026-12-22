part of 'studio.dart';

class _Option {
  final String key, detail;
  final String? file;
  const _Option(this.key, [this.detail = '', this.file]);
}

extension _Editor on _Studio {
  void openResource(
    String file, {
    List<dynamic> trail = const [],
    String section = 'Settings',
    bool remember = true,
  }) {
    if (!pack.files.containsKey(file)) {
      setState(() => message = 'Missing $file');
      return;
    }
    rememberEditor();
    var safeTrail = trail;
    if (trail.isNotEmpty && file.endsWith('.json')) {
      try {
        safeTrail = validTrail(
          jsonDecode(utf8.decode(pack.files[file]!)),
          trail,
        );
      } on FormatException {
        safeTrail = [];
      }
    }
    if (generating) setState(cancelGeneration);
    setState(() {
      if (remember && tab == 'Resources' && path != file && path.isNotEmpty) {
        backStack.add((path: path, trail: List.of(crumbs)));
      }
      path = file;
      revealBranch = safeTrail.isNotEmpty;
      branchOffset = 0;
      pane = section;
      allKeys = true;
      referenceQuery = '';
      mobileMenu = false;
      tab = 'Resources';
      crumbs
        ..clear()
        ..addAll(safeTrail);
      final dirs = file.split('/')..removeLast();
      while (dirs.isNotEmpty) {
        folders.add(dirs.join('/'));
        dirs.removeLast();
      }
      filter = selectedKey = placementQuery = newKey = query = message =
          drawer = '';
      dialog = null;
      rememberEditor();
      if (galleryPath != file) {
        models = [];
        galleryPath = '';
        objectUI.materialQuery = objectUI.material = '';
      }
    });
  }

  void up() {
    if (crumbs.isNotEmpty) {
      setState(() {
        expanded.remove(jsonEncode(crumbs));
        selectedKey = '${crumbs.removeLast()}';
        filter = '';
      });
    } else if (backStack.isNotEmpty) {
      final previous = backStack.removeLast();
      if (pack.files.containsKey(previous.path)) {
        openResource(previous.path, trail: previous.trail, remember: false);
      } else {
        up();
      }
    } else {
      navigate('Overview');
    }
  }

  Widget browser(double w, double h) {
    final q = browserQuery.toLowerCase().trim();
    final rows = <({String path, int level, bool folder})>[];
    if (q.isNotEmpty) {
      for (final p in index.visibleFiles) {
        if (p.toLowerCase().contains(q)) {
          rows.add((path: p, level: 0, folder: false));
        }
      }
    } else {
      void visit(String dir, int level) {
        for (final entry in index.children[dir] ?? const <String>[]) {
          final branch = index.children.containsKey(entry);
          rows.add((path: entry, level: level, folder: branch));
          if (branch && folders.contains(entry)) visit(entry, level + 1);
        }
      }

      visit('', 0);
    }
    return stack([
      Container(
        color: paint.panel,
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(spacing: 3, children: [
          Expanded(child: searchBox(
            'Search pack',
            browserQuery,
            (s) => setState(() => browserQuery = s),
          )),
          tool('Collapse folders', () => setState(folders.clear),
              icon: ArcaneIcon.chevronsUp, padding: 5),
          tool('New resource', () => newResource(), icon: ArcaneIcon.plus, padding: 5),
        ]),
      ),
      rule(),
      if (rows.isEmpty)
        inset(hint('No files match this path.'))
      else
        ListView.builder(
          key: ValueKey('files-$q'),
          height: math.max(1, h - 45),
          itemExtent: 30,
          itemCount: rows.length,
          itemBuilder: (_, i) {
            final row = rows[i], file = row.path;
            final isOpen = folders.contains(file);
            return inset(rowItem(
              file,
              row.folder
                  ? () => setState(() {
                      if (!folders.add(file)) folders.remove(file);
                    })
                  : () => openResource(file),
              leading: row.folder
                  ? (isOpen ? ArcaneIcon.folderOpen : ArcaneIcon.folderClosed)(
                      size: IconSize.sm,
                    )
                  : fileIcon(file),
              text: q.isNotEmpty ? file : file.split('/').last,
              indent: math.min(row.level * 10.0, w * .44),
              tip: file,
              active: !row.folder && path == file,
              trailing: row.folder
                  ? label(
                      '${index.children[file]!.length}',
                      size: 11,
                      muted: true,
                    )
                  : null,
            ), x: 6, y: 1);
          },
        ),
    ], gap: 0);
  }

  Widget workspace(double w, double h) {
    return switch (tab) {
      'Maps' => worldView(w, h),
      'Resources' when editors.length > 1 && h > 335 => stack([
        editorTabs(w),
        rule(),
        resource(w, h - _editorRow),
      ], gap: 0),
      'Resources' => resource(w, h),
      'References' => references(w, h, global: true),
      'History' => versions(w, h),
      'Tool' => specialist(w, h),
      _ => overview(w, h, export: tab == 'Export'),
    };
  }

  Widget resource(double w, double h) {
    final bytes = pack.files[path];
    if (bytes == null) return overview(w, h);
    dynamic doc;
    String? parseError;
    if (path.endsWith('.json')) {
      try {
        doc = jsonDecode(utf8.decode(bytes));
      } on FormatException catch (e) {
        parseError = e.message;
      }
    }
    final isJson = path.endsWith('.json') && parseError == null;
    final isModel = path.endsWith('.iob');
    final preview = isModel || path.endsWith('.png') || isJson && doc is Json &&
        (widget.schemas.types.contains(fileType) || fileType.startsWith('snippet/'));
    final compact = w < (preview ? 709 : 615);
    final sections = [
      if (isJson) 'Settings',
      if (preview && !previewDetached) 'Preview',
      if (isJson &&
          [
            'dimensions',
            'regions',
            'biomes',
            'generators',
            'caves',
            'procedural',
            'structures',
            'jigsaw-pools',
            'jigsaw-pieces',
            'entities',
            'loot',
            'spawners',
            'markers',
            'blocks',
            'mods',
            'image-maps',
            'expressions',
          ].contains(fileType))
        'Design',
      if (!isJson) 'File',
      if (path.endsWith('.json')) 'Source',
      'References',
    ];
    final current = pane == 'Selection' && sections.contains('Source')
        ? 'Source'
        : sections.contains(pane)
        ? pane
        : sections.first;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (previewDetached)
          tool('Dock Preview', () => dock(path), icon: ArcaneIcon.panelRight),
        if (isJson)
          tool('Find nested settings', searchNested, icon: ArcaneIcon.search),
        if (w >= 640)
          tool(
            'Duplicate resource',
            () => manageResource(true),
            icon: ArcaneIcon.copy,
          ),
        tool(
          'Manage resource',
          () => manageResource(false),
          icon: ArcaneIcon.ellipsis,
        ),
      ],
    );
    return stack([
      Container(
        height: _editorHeader,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          spacing: 6,
          children: [
            tool('Back', up, icon: ArcaneIcon.arrowLeft),
            fileIcon(path),
            Expanded(
              child: Tooltip(
                message: path,
                child: label(w < 540 ? path.split('/').last : path, bold: true),
              ),
            ),
            if (!compact)
              for (final item in sections)
                tool(
                  item,
                  () => setState(() => pane = item),
                  active: current == item,
                  tab: true,
                  height: _editorHeader,
                ),
            actions,
          ],
        ),
      ),
      rule(),
      if (compact)
        Container(
          height: 32,
          color: paint.panel,
          child: Row(
            children: [
              for (final item in sections)
                tool(
                  item,
                  () => setState(() => pane = item),
                  active: current == item,
                  tab: true,
                  height: 32,
                  padding: w < 390 ? 3 : 7,
                ),
            ],
          ),
        ),
      ((double height) {
        if (current == 'Source') {
          final steps = validTrail(doc, crumbs);
          dynamic branch = doc;
          for (final step in steps) {
            branch = branch[step];
          }
          final key = branch is List ? int.tryParse(selectedKey) : selectedKey;
          if (selectedKey.isNotEmpty &&
              (branch is Map && branch.containsKey(key) ||
                  branch is List &&
                      key is int &&
                      key >= 0 &&
                      key < branch.length)) {
            steps.add(key);
            branch = branch[key];
          }
          final selected = pane == 'Selection' && steps.isNotEmpty;
          final pointer = settingPointer(steps);
          final source = selected
              ? const JsonEncoder.withIndent('  ').convert(branch)
              : utf8.decode(bytes, allowMalformed: true);
          return scroll(
            inset(
              stack([
                bar([
                  if (steps.isNotEmpty) ...[
                    tool(
                      'Full file',
                      () => setState(() => pane = 'Source'),
                      active: !selected,
                    ),
                    tool(
                      'Selection',
                      () => setState(() => pane = 'Selection'),
                      active: selected,
                    ),
                  ],
                  hint(
                    selected
                        ? 'Read only   ·   Formatted selection'
                        : 'Read only   ·   ${bytes.length} bytes',
                  ),
                ]),
                if (steps.isNotEmpty)
                  label(
                    pointer,
                    mono: true,
                    selectable: true,
                    wrap: true,
                    size: 12,
                  ),
                if (parseError != null) hint('Cannot read JSON. $parseError'),
                TextArea(
                  key: ValueKey('$path/$pane/$pointer'),
                  name: 'JSON source',
                  value: source,
                  rows: math.max(6, ((height - 108) / 23).floor()),
                  readOnly: true,
                  resize: TextAreaResize.none,
                ),
              ], gap: 6),
            ),
            height,
            id: 'source/$path/$pane',
          );
        }
        if (current == 'Preview') {
          return resourcePreview(height);
        }
        if (current == 'References') return references(w, height);
        if (current == 'Design' && doc is Json) return design(w, height, doc);
        if (isJson) return properties(w, height, doc, preview:preview && !previewDetached);
        if (isModel) return fixedView(w, height);
        if (fileType == 'images' && path.endsWith('.png')) {
          return imageEditor(w, height, null);
        }
        return scroll(
          inset(
            stack([
              heading(path),
              hint('${bytes.length} bytes'),
              if (parseError != null)
                Text('Cannot read JSON. $parseError', color: TextColor.error),
              if (path.endsWith('.png'))
                Image.memory(
                  bytes,
                  alt: path,
                  height: math.min(height * .6, 560.0),
                  fillWidth: true,
                ),
              if (RegExp(r'\.(md|txt|csv|properties|yml|yaml)$').hasMatch(path))
                label(
                  utf8.decode(bytes, allowMalformed: true),
                  mono: true,
                  selectable: true,
                  wrap: true,
                ),
              bar([
                action(
                  'Save file',
                  () => run(() async {
                    await host.save(path.split('/').last, bytes);
                  }),
                ),
              ]),
            ]),
          ),
          height,
          id: path,
        );
      })(h - _editorRow - (compact ? 32 : 0)),
    ], gap: 0);
  }

  void pickValue(
    String title,
    String value,
    List<_Option> entries,
    void Function(String) onSelect, {
    bool custom = false,
    String? type,
    void Function()? create,
  }) {
    var term = '';
    var typed = value;
    void select(String key) {
      closePanel();
      onSelect(key);
    }

    panel(title, (w, h) {
      final result = term.isEmpty
          ? entries
          : entries
                .where(
                  (e) => '${e.key} ${e.detail}'.toLowerCase().contains(
                    term.toLowerCase(),
                  ),
                )
                .toList();
      final height = h - 68 - (custom ? 76 : 0) - (create != null ? 38 : 0);
      final lineHeight = entries.any((e) => e.detail.isNotEmpty) ? 50.0 : 30.0;
      return stack([
        searchBox(
          'Search choices',
          term,
          (s) => setState(() => term = s),
          autofocus: true,
        ),
        label(
          '${result.length} choices   /   ${value.isEmpty ? "No selection" : value}',
          size: 11,
          muted: true,
        ),
        if (result.isNotEmpty)
          ListView.builder(
            key: ValueKey('choices-$term'),
            height: math.max(28, height),
            itemExtent: lineHeight,
            itemCount: result.length,
            itemBuilder: (_, i) {
              final entry = result[i];
              return _Press(
                entry.key,
                () => select(entry.key),
                fill: true,
                active: entry.key == value,
                height: lineHeight,
                child: Row(
                  spacing: 8,
                  children: [
                    if (entry.file != null) fileIcon(entry.file!),
                    Expanded(
                      child: stack([
                        label(
                          entry.key.isEmpty ? 'Empty string' : entry.key,
                          mono: true,
                          size: 12,
                        ),
                        if (entry.detail.isNotEmpty)
                          label(entry.detail, muted: true, size: 11),
                      ], gap: 2),
                    ),
                    if (entry.key == value) ArcaneIcon.check(size: IconSize.sm),
                  ],
                ),
              );
            },
          )
        else
          SizedBox(
            height: math.max(height, 28),
            child: inset(hint('No matching choices.')),
          ),
        if (create != null)
          bar([action('Create ${type ?? "resource"}', create)]),
        if (custom)
          Row(
            spacing: 6,
            children: [
              label('Custom value',size:12,muted:true),
              Expanded(
                child: _FieldFrame(TextInput(
                  name: 'Custom value',
                  borderless:true,
                  size: ComponentSize.sm,
                  value: typed,
                  onChanged: (s) => setState(() => typed = s),
                  onSubmitted: select,
                )),
              ),
              action('Use value', () => select(typed)),
            ],
          ),
      ], gap: 5);
    });
  }

  Json starterResource(String type, String id) {
    final current = widget.schemas;
    final base = current.initial(
      type,
      current.root(type),
      reference: index.firstKey,
    ) as Json;
    final title = words(id.split('/').last);
    if (base.containsKey('name')) base['name'] = title;
    final preset =
        (Creation(Foundation.overworld)
              ..name = 'Starter'
              ..key = 'sample'
              ..caves = true
              ..trees = true
              ..spawns = true)
            .build();
    switch (type) {
      case 'dimensions':
        return {
          'version': 1,
          'fluidHeight': 63,
          'mode': {'type': 'OVERWORLD'},
          'dimensionHeight': {'min': -64, 'max': 320},
          'logicalHeight': 384,
          'name': title,
          'regions': [index.firstKey('regions') ?? 'starter'],
        };
      case 'regions':
        return {
          'name': title,
          'landBiomes': [index.firstKey('biomes') ?? 'starter'],
        };
      case 'biomes':
        final biome = preset.read('biomes/starter.json');
        return {
          'name': title,
          'derivative': biome['derivative'],
          'vanillaDerivative': biome['vanillaDerivative'],
          'layers': biome['layers'],
          'generators': [
            {
              'generator': index.firstKey('generators') ?? 'terrain',
              'min': 3,
              'max': 32,
            },
          ],
        };
      case 'generators':
        return preset.read('generators/terrain.json');
      case 'caves':
        return preset.read('caves/halls.json');
      case 'procedural':
        return preset.read('procedural/trees/canopy.json');
      case 'blocks':
        return {'block': 'minecraft:stone'};
      case 'entities':
        return {'type': 'minecraft:zombie', 'surface': 'LAND'};
      case 'loot':
        return {...preset.read('loot/drops.json'), 'name': title};
      case 'expressions':
        return {'expression': '0'};
      case 'image-maps':
        return {'source': index.firstKey('images') ?? ''};
      case 'spawners':
        return {'group': 'NORMAL', 'maxEntitiesPerChunk': 3};
      default:
        return base;
    }
  }

  void newResource({
    String? type,
    Json? initial,
    String suggestedKey = '',
    void Function(Pack next, String key)? linked,
  }) {
    var folder = type ?? resourceType;
    var name = suggestedKey;
    bool defaults = true;
    final types = [
      ...widget.schemas.types,
      'objects',
      'images',
      ...(widget.schemas.snippets.keys.toList()..sort()),
    ];
    panel('New resource', (w, h) {
      final ext = extensionFor(folder);
      final dest = '$folder/$name.$ext';
      final valid =
          name.split('/').every(identifier.hasMatch) &&
          (folder != 'dimensions' || identifier.hasMatch(name)) &&
          !pack.files.containsKey(dest);
      // Starter resources refer to the first available dependency. When a
      // whole branch is missing, create its defaults in this same revision.
      final dependencies = <String, String>{};
      if (defaults && initial == null) {
        var owner = folder;
        for (final (parent, child, key) in [
          ('dimensions', 'regions', 'starter'),
          ('regions', 'biomes', 'starter'),
          ('biomes', 'generators', 'terrain'),
        ]) {
          if (parent == owner && index.firstKey(child) == null) {
            dependencies[child] = key;
            owner = child;
          }
        }
      }
      void add(Object data) {
        var next = pack.write(dest, data);
        for (final entry in dependencies.entries) {
          next = next.write(
            '${entry.key}/${entry.value}.json',
            starterResource(entry.key, entry.value),
          );
        }
        closePanel();
        if (linked != null) {
          linked(next, referenceKey(type!, dest));
        } else {
          change(() => history!.edit(next));
          if (tab == 'Tool' && toolFiles.contains(dest)) {
            if (view=='Cave explorer') caveUI.region=false;
            selectToolFile(dest);
          } else {
            openResource(dest);
          }
        }
      }

      return scroll(
        stack([
          if (type == null || type == 'objects') ...[
            heading('Resource type'),
            bar([
              for (final t
                  in type == 'objects'
                      ? ['objects', 'procedural']
                      : types.where((e) => !e.startsWith('snippet/')))
                tool(
                  t,
                  () => setState(() {
                    folder = t;
                    resourceType = t;
                  }),
                  active: folder == t,
                ),
            ]),
            if (type == null)
              bar([
                action(
                  folder.startsWith('snippet/')
                      ? folder
                      : 'Choose snippet type',
                  () {
                    final all = widget.schemas.snippets.keys.toList()..sort();
                    pickValue('Snippet type', '', [
                      for (final item in all) _Option(item),
                    ], (key) => newResource(type: key));
                  },
                ),
              ]),
          ] else
            heading(folder),
          TextInput(
            label: 'Resource key',
            value: name,
            placeholder: 'forest/canopy',
            size: ComponentSize.sm,
            onChanged: (s) => setState(() => name = s),
          ),
          label(dest, mono: true, size: 12, muted: true),
          for (final entry in dependencies.entries)
            hint('Also creates ${entry.key}/${entry.value}.json'),
          if (!valid && name.isNotEmpty)
            hint(
              pack.files.containsKey(dest) ? 'A file already uses this key.' : 'Use lowercase letters, digits, underscores, hyphens and / between folders.',
            ),
          if (ext == 'json')
            bar([
              tool(
                initial == null
                    ? 'Starter settings'
                    : folder == 'procedural'
                    ? 'Template settings'
                    : 'Copy current settings',
                () => setState(() => defaults = true),
                active: defaults,
              ),
              tool(
                'Required fields only',
                () => setState(() => defaults = false),
                active: !defaults,
              ),
            ]),
          bar([
            action(
              ext == 'json' ? 'Create $folder' : 'Import .$ext',
              !valid || busy
                  ? null
                  : () {
                      if (ext == 'json') {
                        final doc = defaults
                            ? initial ?? starterResource(folder, name)
                            : widget.schemas.initial(
                                folder,
                                widget.schemas.root(folder),
                                reference: index.firstKey,
                              );
                        add(doc);
                      } else {
                        run(() async {
                          final data = await host.pick(ext);
                          if (data != null) {
                            if (ext == 'iob') objectUI.fixed(data);
                            add(data);
                          }
                        });
                      }
                    },
              primary: true,
            ),
            action(
              'My templates',
              () => templateLibrary(type: type, linked: linked),
            ),
            action('Cancel', closePanel, quiet: true),
          ]),
        ]),
        h,
      );
    });
  }

  void manageResource(bool copy) {
    final source = path, type = fileType;
    final original = loadKey(path).replaceFirst(RegExp('^snippet/[^/]+/'), '');
    var key = copy ? '$original-copy' : original;
    bool deleting = false;
    final links = index.usedBy[source] ?? [];
    final fileName = path.split('/').last;
    final prefix = path.contains('/') ? '$type/' : '';
    final suffix = fileName.lastIndexOf('.') > 0
        ? fileName.substring(fileName.lastIndexOf('.'))
        : '';
    panel(copy ? 'Duplicate resource' : 'Manage resource', (w, h) {
      final dest = '$prefix$key$suffix';
      final canMove =
          key.split('/').every(identifier.hasMatch) &&
          (prefix.isNotEmpty || !key.contains('/')) &&
          (type != 'dimensions' || identifier.hasMatch(key)) &&
          !pack.files.containsKey(dest);
      return scroll(
        stack([
          label(source, bold: true, wrap: true),
          if (!deleting) ...[
            TextInput(
              label: 'New key',
              value: key,
              onChanged: (s) => setState(() => key = s),
            ),
            label(dest, mono: true, size: 12),
            if (links.isNotEmpty && !copy)
              hint('Rename updates ${links.length} references in this draft.'),
            bar([
              action(
                copy ? 'Duplicate' : 'Rename',
                canMove
                    ? () {
                        try {
                          final next = index.rename(
                            source,
                            dest,
                            duplicate: copy,
                          );
                          closePanel();
                          change(() => history!.edit(next));
                          openResource(dest, remember: copy);
                        } catch (e) {
                          setState(() => message = e.toString());
                        }
                      }
                    : null,
                primary: true,
              ),
              if (!copy) action('Duplicate', () => manageResource(true)),
              if (!copy &&
                  (widget.schemas.root(type).isNotEmpty ||
                      type == 'images' ||
                      type == 'objects'))
                action('Save as template', () => saveTemplate(source)),
              if (!copy)
                action(
                  'Save file',
                  () => run(() async {
                    await host.save(path.split('/').last, pack.files[path]!);
                  }),
                ),
              if (!copy && source != pack.dimension)
                action('Delete', () => setState(() => deleting = true)),
            ]),
            if (!copy &&
                source.startsWith('dimensions/') &&
                source != pack.dimension)
              bar([
                action('Use for preview', () {
                  closePanel();
                  change(() => history!.edit(Pack(original, pack.files)));
                  showView('Biomes');
                }),
              ]),
          ] else ...[
            heading('Delete from the draft?'),
            if (links.isNotEmpty)
              hint('This will leave ${links.length} broken references.'),
            bar([
              action('Delete resource', () {
                closePanel();
                change(() => history!.edit(pack.remove(source)));
                openResource(pack.dimension, remember: false);
              }),
              action('Cancel', closePanel),
            ]),
          ],
          if (links.isNotEmpty) group('Used by'),
          for (final e in links)
            rowItem(
              e.from,
              () => openResource(
                e.from,
                trail: e.trail.take(e.trail.length - 1).toList(),
              ),
              leading: fileIcon(e.from),
            ),
        ]),
        h,
      );
    });
  }

  Widget references(double w, double h, {bool global = false}) {
    final outgoing = index.uses[path] ?? [],
        incoming = index.usedBy[path] ?? [];
    final q = referenceQuery.toLowerCase();
    final links =
        (global
                ? index.uses.values.expand((v) => v)
                : [...outgoing, ...incoming])
            .where(
              (e) =>
                  q.isEmpty ||
                  e.from.toLowerCase().contains(q) ||
                  e.to.toLowerCase().contains(q) ||
                  e.key.toLowerCase().contains(q),
            )
            .toList();
    return inset(
      stack([
        heading(global ? 'Pack references' : 'References for $path'),
        searchBox(
          'Filter references',
          referenceQuery,
          (s) => setState(() => referenceQuery = s),
        ),
        hint(
          global
              ? '${links.length} links in this pack'
              : '${incoming.length} incoming  ·  ${outgoing.length} outgoing',
        ),
        if (links.isEmpty)
          hint('No links match. Choose another file or clear the search.')
        else
          ListView.builder(
            key: ValueKey('links-$path-$q'),
            itemExtent: 57,
            itemCount: links.length,
            height: math.max(28, h - 132),
            itemBuilder: (_, i) {
              final link = links[i];
              final exists = pack.files.containsKey(link.to);
              return Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: _Press(
                      'Edit ${link.from} ${link.trail.join("/")}',
                      () => openResource(
                        link.from,
                        trail: link.trail.take(link.trail.length - 1).toList(),
                      ),
                      fill: true,
                      height: 50,
                      child: stack([
                        label(link.from),
                        label(link.trail.join(' › '), size: 11, muted: true),
                      ], gap: 2),
                    ),
                  ),
                  ArcaneIcon.arrowRight(size: IconSize.sm),
                  Expanded(
                    child: rowItem(
                      link.to,
                      exists ? () => openResource(link.to) : null,
                      color: exists ? paint.link : const Color(0xffef636f),
                      leading: fileIcon(link.to),
                    ),
                  ),
                ],
              );
            },
          ),
      ], gap: 8),
      x: 12,
      y: 10,
    );
  }

  void saveZip() => run(() async {
    final source = pack;
    final name = '${source.key}.zip';
    if (await host.save(name, source.zip())) message = 'Exported $name';
  });

  Widget overview(double w, double h, {bool export = false}) {
    final health = pack.health;
    final errors = index.exportErrors;
    final notes = {...health.designNotes, ...index.notes};
    final ready = errors.isEmpty;
    final unused = index.files
        .where(
          (p) =>
              !index.reachable.contains(p) &&
              p.endsWith('.json') &&
              !p.startsWith('.') &&
              p.contains('/'),
        )
        .toList();
    return scroll(
      inset(
        stack([
          heading(export ? 'Export ${pack.key}.zip' : 'Dimension overview'),
          if (export) ...[
            hint(
              'The ZIP contains the complete ${pack.key}/ folder. Extract it into the Iris packs directory.',
            ),
            bar([
              action('Save ZIP', ready ? () => saveZip() : null, primary: true),
              if (host.canExportFolder)
                action(
                  'Export pack folder',
                  ready
                      ? () => run(() async {
                          final source = pack;
                          if (await host.exportFolder(source)) {
                            message =
                                'Exported ${source.key}/. The directory is ready for a Git handoff.';
                          }
                        })
                      : null,
                ),
              action('Save as template', () => saveTemplate(pack.dimension)),
              action('Git handoff', ready ? gitExport : null),
              action('Region screenshot', ready ? regionScreenshot : null),
            ]),
            if (host.hasEngine)
              nativeExports(ready)
            else
              hint(
                'For .iris compilation, native verification and Minecraft datapacks, open the ZIP in Iris Studio desktop.',
              ),
          ] else ...[
            bar([
              action('New resource', () => newResource()),
              action('Geography', () => showView('Geography')),
              action('My templates', () => templateLibrary()),
              action('Pack references', () => navigateReferences()),
              action('History', () => navigate('History')),
              action('Export dimension', () => navigate('Export dimension')),
            ]),
            rule(),
            group('Resources'),
            for (final entry in index.byType.entries)
              rowItem(
                entry.key,
                () {
                  setState(() {
                    browserQuery = '${entry.key}/';
                    showSide = true;
                    mobileMenu = narrow;
                  });
                },
                leading: fileIcon(entry.key),
                trailing: label('${entry.value.length}', muted: true),
              ),
          ],
          rule(),
          heading('Project health'),
          if (ignoredWarnings.isNotEmpty)
            action('Manage ignored warnings', reviewIssues),
          if (ready)
            const Text(
              'Local reference checks passed.',
              color: TextColor.success,
            ),
          if (errors.isNotEmpty) ...[
            Text(
              errors.length == 1
                  ? 'Resolve one issue before export'
                  : '${errors.length} issues to resolve before export',
              color: TextColor.error,
            ),
            for (final error in errors.take(4)) healthRow(error),
            bar([
              action(
                'Review issues',
                () => reviewHealth('Project issues', errors),
              ),
              action('Inspect references', navigateReferences),
            ]),
          ],
          if (notes.isNotEmpty)
            rowItem(
              'Design observations (${notes.length})',
              () => reviewHealth('Design observations', notes),
              leading: ArcaneIcon.info(size: IconSize.sm),
            ),
          if (index.compatibility.isNotEmpty)
            rowItem(
              'Block compatibility (${index.compatibility.length})',
              () => reviewHealth('Block compatibility', index.compatibility),
              leading: art('palettes'),
            ),
          if (index.unrecognized.isNotEmpty)
            rowItem(
              'Files with unlisted keys (${index.unrecognized.length})',
              () => reviewHealth('Unlisted keys', [
                for (final e in index.unrecognized.entries)
                  '${e.key}   ${e.value.map((s) => s.split("/").last).toSet().join(", ")}',
              ]),
              leading: art('file'),
            ),
          if (unused.isNotEmpty)
            rowItem('Outside the dimension graph (${unused.length})', () {
              pickValue('Outside the dimension graph', '', [
                for (final p in unused) _Option(p, '', p),
              ], openResource);
            }, leading: ArcaneIcon.folderClosed(size: IconSize.sm)),
          hint(
            '${index.reachable.length} linked files. Minecraft ${widget.schemas.registry["version"]} reference catalog. Verify generation against the Iris and Minecraft versions you plan to use.',
          ),
        ], gap: 8),
        x: 18,
        y: 16,
      ),
      h,
      id: tab,
    );
  }

  void navigateReferences() => showView('Pack references');

  Iterable<String> compare(dynamic a, dynamic b, String trail) sync* {
    if (a is Map && b is Map) {
      for (final key in {...a.keys, ...b.keys}) {
        final field = '$trail / $key';
        if (!a.containsKey(key)) {
          yield '$field   Added   ${summary(b[key])}';
        } else if (!b.containsKey(key)) {
          yield '$field   Removed   ${summary(a[key])}';
        } else {
          yield* compare(a[key], b[key], field);
        }
      }
    } else if (a is List && b is List) {
      for (int i = 0; i < math.max(a.length, b.length); i++) {
        final field = '$trail / ${i + 1}';
        if (i >= a.length) {
          yield '$field   Added   ${summary(b[i])}';
        } else if (i >= b.length) {
          yield '$field   Removed   ${summary(a[i])}';
        } else {
          yield* compare(a[i], b[i], field);
        }
      }
    } else if (a != b) {
      yield '$trail   ${summary(a)}  →  ${summary(b)}';
    }
  }
}
