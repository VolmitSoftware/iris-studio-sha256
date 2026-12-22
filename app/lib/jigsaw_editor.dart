part of 'studio.dart';

class _JigsawState {
  int layoutSeed = 1337, step = 0, selected = 0, member = 0;
  int? roof;
  late final placement = _PlacementState();
  String root = '',
      file = '',
      tab = 'Structure',
      details = 'Connector',
      query = '';
  bool textured = false, model = false, move = false;
  JigGraph? graph;
  Object? revision, imageKey;
  Uint8List? image;
  Model? volume;
  JigReplay? replay;
  final previews = <Uint8List, Uint8List>{};
  final templates = <String, Uint8List>{};
  JigGraph prepare(Pack source, String path) {
    if (graph?.pack != source) {
      graph = JigGraph(source);
      previews.removeWhere((k, _) => !source.files.containsValue(k));
      revision = null;
      replay = null;
    }
    if (path != file) {
      file = path;
      member = selected = 0;
      move = false;
      query = '';
    }
    if (path.startsWith('structures/') && root != path) {
      root = path;
      tab = 'Structure';
      roof = null;
      replay = null;
      revision = null;
    }
    return graph!;
  }

  void accept(JigReplay value) {
    replay = value;
    step = math.max(0, value.steps.length - 1);
    roof = null;
  }

  Uint8List? sample(String object, Atlas atlas) {
    final bytes = graph!.pack.files['objects/$object.iob'];
    if (bytes == null) return null;
    try {
      return previews.putIfAbsent(
        bytes,
        () => FixedObject.read(bytes).model.render(atlas, pixels: 144),
      );
    } on FormatException {
      return null;
    }
  }
}

extension _JigsawEditor on _Studio {
  void createKit() {
    var name = jigsawTemplates.first;
    var id = 'dungeon';
    bool place = true, typed = false;
    String error = '';
    final ui = jigUI;
    panel('Structure templates', (w, h) {
      final valid =
          id.split('/').every(identifier.hasMatch) &&
          !pack.files.containsKey('structures/$id.json');
      Uint8List artFor(String key) => ui.templates.putIfAbsent(key, () {
        const prefix = 'example';
        final example = Pack(prefix, {}).insertKit(prefix, key);
        final assembly = JigGraph(example)
            .sketch(example.read('structures/$prefix.json'), 1337);
        return assembly
            .model(
              example,
              assembly.steps.length - 1,
              roof: key == jigsawTemplates.last ? null : 1,
            )
            .render(widget.atlas, pixels: 260);
      });
      return scroll(
        stack([
          for (final (i, kind) in jigsawTemplates.indexed)
            rowItem(
              kind,
              () => setState(() {
                name = kind;
                error = '';
                if (!typed) id = ['dungeon', 'tunnels', 'settlement'][i];
              }),
              height: 86,
              active: kind == name,
              leading: Image.memory(
                artFor(kind),
                width: 118,
                height: 79,
                alt: '$kind example',
              ),
            ),
          TextInput(
            label: 'Structure key',
            value: id,
            placeholder: 'ruins/keep',
            size: ComponentSize.sm,
            onChanged: (s) => setState(() {
              typed = true;
              id = s;
              error = '';
            }),
          ),
          if (!valid)
            hint(
              'Choose an unused key. Use lowercase letters, numbers, hyphens, underscores or / between folders.',
            ),
          _switch(
            label: name == jigsawTemplates.last
                ? 'Place on the surface'
                : 'Place below ground',
            value: place,
            onChanged: (v) => setState(() => place = v),
          ),
          hint(
            'Create the structure, weighted pools, pieces and fixed models together.${place ? " Edit spacing and height in Placement." : ""}',
          ),
          if (error.isNotEmpty) hint(error),
          bar([
            action(
              'Create structure',
              valid
                  ? () {
                      try {
                        final result = pack.insertKit(
                          id,
                          name,
                          parent: place ? pack.dimension : null,
                        );
                        closePanel();
                        change(() => history!.edit(result));
                        jigOpen('structures/$id.json');
                        if (host.hasEngine) sampleJigsaw();
                      } on FormatException catch (e) {
                        setState(() => error = e.message);
                      }
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  void jigOpen(String file, {bool? replay}) {
    if (!pack.files.containsKey(file)) return;
    final next = (replay ?? file.startsWith('structures/'))
        ? 'Jigsaw replay'
        : 'Jigsaw connections';
    if (tab != 'Tool' || view != next) openTool(next);
    selectToolFile(file);
    jigUI.prepare(pack, file);
  }

  void sampleJigsaw() {
    final ui = jigUI, resource = path, source = pack, value = ui.layoutSeed;
    if (!resource.startsWith('structures/')) return;
    final graph = ui.prepare(source, resource);
    final key = (source, resource, seed, value);
    ui.revision = key;
    if (ui.replay == null) {
      ui.accept(graph.sketch(pack.read(resource), value));
    }
    if (!canSampleTools) {
      setState(() => ui.accept(graph.sketch(pack.read(resource), value)));
      return;
    }
    generateView<JigReplay>(
      (report) async => JigReplay.read(
        await renderTool(
          AssemblyTool(seed, resource, value),
          report,
          () => host.assemble(source, seed, resource, value, report: report),
        ),
      ),
      (v) {
        if (ui.revision == key && path == resource) ui.accept(v);
      },
    );
  }

  Widget jigToolLink(
    String file, {
    String? text,
    String? title,
    Widget? leading,
    Widget? trailing,
    bool active = false,
  }) {
    final exists = pack.files.containsKey(file);
    return rowItem(
      title ?? 'Inspect $file',
      exists ? () => jigOpen(file) : null,
      text: text ?? '${exists ? "" : "Missing  "}${loadKey(file)}',
      tip: file,
      leading: leading ?? fileIcon(file),
      trailing: trailing,
      active: active,
    );
  }

  Widget jigTabs(
    List<String> names,
    String active,
    void Function(String) choose,
  ) => bar([
    for (final name in names)
      tool(
        name,
        () => setState(() => choose(name)),
        active: name == active,
        tab: true,
        padding: 7,
      ),
  ], gap: 2);

  Widget jigPicture(
    String name,
    Uint8List image,
    double h, {
    void Function(double, double)? select,
  }) {
    return LayoutBuilder(
      builder: (_, bounds) {
        final side = math.min(bounds.maxWidth, math.max(203.0, h));
        return TerrainFrame.png(image, side, name, (
          path,
          name,
        ), pick: select).widget();
      },
    );
  }

  Widget jigSave(String file, Uint8List? bytes) => tool(
    'Save structure image',
    () => run(() async {
      final name = '${loadKey(path).split("/").last}-$file.png';
      if (bytes == null) {
        await toolModel.save(this, name);
      } else {
        await host.save(name, bytes);
      }
    }),
    icon: ArcaneIcon.download,
  );

  Widget jigReplayView(double w, double h, Json doc) {
    final ui = jigUI, graph = ui.prepare(pack, path);
    final key = (pack, path, seed, ui.layoutSeed);
    if (ui.revision != key || ui.replay == null) {
      ui.revision = key;
      ui.accept(graph.sketch(doc, ui.layoutSeed));
    }
    final trace = ui.replay;
    final steps = trace?.steps ?? const <JigStep>[];
    final last = steps.length - 1;
    final active = steps.isEmpty ? null : steps[ui.step];
    final monitor = toolModel;
    final pictureKey = (trace, ui.step, ui.textured);
    String modelError = '';
    if (trace != null && active != null && ui.imageKey != pictureKey) {
      ui.image = null;
      ui.volume = null;
      try {
        if (ui.textured) {
          ui.volume = trace.model(pack, ui.step);
        } else {
          ui.image = trace.draw(ui.step);
        }
        ui.imageKey = pictureKey;
      } on FormatException catch (e) {
        modelError = e.message;
      }
    }
    if (ui.textured && ui.volume != null && trace != null && active != null) {
      final target = path, step = ui.step, layoutSeed = ui.layoutSeed;
      final finalStep = step == last;
      monitor.bind(pack, seed, 'Assembled structure', ui.volume!, (source, _) {
        final next = JigGraph(source).sketch(source.read(target), layoutSeed);
        final end = next.steps.length - 1;
        return next.model(source, finalStep ? end : math.min(step, end));
      }, initial: ui.roof ?? trace.extent.max.y);
    }
    void seek(int? n) {
      if (n != null) setState(() => ui.step = n.clamp(0, last));
    }

    final focus = active?.socket;
    final min = trace?.extent.min.y ?? 0, max = trace?.extent.max.y ?? 0;
    final scene = inset(
      stack([
        previewToolbar([
          action(
            'Assemble',
            generating ? null : sampleJigsaw,
            primary: canSampleTools,
          ),
          SizedBox(
            width: 188,
            child: inspectorField(
              'Assembly seed',
              ui.layoutSeed,
              (value) => setState(() => ui.layoutSeed = value),
            ),
          ),
          tool(
            'Next seed',
            () => setState(() => ui.layoutSeed++),
            icon: ArcaneIcon.plus,
          ),
          action('Structure templates', createKit),
          if (active != null && (ui.image != null || ui.volume != null))
            jigSave('layout', ui.image),
        ]),
        if (viewError.isNotEmpty) hint(viewError),
        if (modelError.isNotEmpty) hint(modelError),
        if (trace != null) ...[
          if (trace.exact)
            label('Iris   ·   ${trace.outcome}', bold: true, wrap: true)
          else
            hint(
              'Approximate layout   ·   ${trace.placed.length} ${trace.placed.length == 1 ? 'piece' : 'pieces'}   ·   ${canSampleTools ? "Assemble to check all rules in Iris." : "Pair desktop to check all rules in Iris."}',
            ),
          for (final warning in trace.diagnostics) hint(warning),
          if (trace.omitted > 0) hint('${trace.omitted} steps omitted.'),
          if (active != null) ...[
            bar([
              jigTabs(
                ['Footprint', 'Textured model'],
                ui.textured ? 'Textured model' : 'Footprint',
                (t) => ui.textured = t == 'Textured model',
              ),
              if (ui.textured) ...[
                if (max > min)
                  tool(
                    'Cutaway',
                    () => setState(
                      () => ui.roof = ui.roof == null ? (min + max) ~/ 2 : null,
                    ),
                    active: ui.roof != null,
                  ),
              ] else
                hint('North ↑   ·   Pick a piece to see its step'),
            ]),
            if (ui.textured && ui.volume != null) ...[
              if (!modelWindows.containsKey(modelKey))
                monitor.preview(this, math.max(218, h - 300)),
            ] else if (ui.image != null)
              jigPicture(
                'Jigsaw footprint',
                ui.image!,
                h - 300,
                select: (x, z) => seek(trace.pick(x, z, ui.step)),
              ),
            Row(
              spacing: 6,
              children: [
                tool(
                  'Previous',
                  ui.step > 0 ? () => seek(ui.step - 1) : null,
                  icon: ArcaneIcon.chevronLeft,
                ),
                if (last > 0)
                  Expanded(
                    child: Slider(
                      label: 'Assembly timeline',
                      value: ui.step.toDouble(),
                      min: 0,
                      max: last.toDouble(),
                      onChanged: (v) => seek(v.round()),
                    ),
                  )
                else
                  const Spacer(),
                tool(
                  'Next',
                  ui.step < last ? () => seek(ui.step + 1) : null,
                  icon: ArcaneIcon.chevronRight,
                ),
                label('${ui.step + 1} / ${steps.length}', size: 12, mono: true),
              ],
            ),
            bar([
              tool('Start', () => seek(0)),
              tool('Next piece', () => seek(trace.seek(ui.step, 'PLACE'))),
              tool(
                'Next rejection',
                trace.seek(ui.step, 'REJECT') != null
                    ? () => seek(trace.seek(ui.step, 'REJECT'))
                    : null,
              ),
              tool('Final layout', () => seek(last)),
            ], gap: 3),
            if (active.path != null)
              jigToolLink(
                active.path!,
                title: 'Open step resource',
                text: '${active.action}   ${active.key}',
                trailing: ArcaneIcon.externalLink(size: IconSize.xs),
              )
            else
              label('${active.action}   ${active.key}', bold: true, wrap: true),
            label(active.reason, wrap: true),
            if (focus != null)
              hint(
                '${focus["direction"]} at ${readPoint(focus).coords}   ·   ${focus["target"] ?? ""}   ·   ${focus["pool"] ?? ""}',
              ),
            if (active.bounds != null)
              label(active.bounds!.caption, mono: true, size: 12, wrap: true),
          ],
        ],
      ], gap: 6),
    );
    return splitView(
      w,
      h,
      ui.tab == 'Placement'
          ? inset(
              placementField(
                pack,
                ui.placement,
                loadKey(path),
                math.max(200, h - 211),
              ),
            )
          : scene,
      jigStructure(doc, graph),
      width: 352,
      keepScene: modelWindows.containsKey(modelKey),
    );
  }

  Widget jigStructure(Json doc, JigGraph graph) {
    final ui = jigUI,
        root = _Fields(this, doc),
        start = '${doc["startPool"] ?? ""}';
    final themes = doc['themeSets'];
    final files = start.isEmpty ? <String>[] : graph.closure(start);
    final members = files
        .where((f) => f.contains(ui.query.trim().toLowerCase()))
        .toList();
    return stack([
      jigTabs(
        ['Structure', 'Graph', 'Placement', 'Themes'],
        ui.tab,
        (s) => ui.tab = s,
      ),
      if (ui.tab == 'Structure') ...[
        root.reference('startPool', 'jigsaw-pools', optional: false),
        if (start.isNotEmpty)
          jigToolLink(
            'jigsaw-pools/$start.json',
            title: 'Edit start pool',
            text: 'Edit pool   $start',
            trailing: ArcaneIcon.chevronRight(size: IconSize.xs),
          ),
        group('Assembly limits'),
        root.numeric('maxDepth', 7, title: 'Maximum depth'),
        root.numeric('maxSizeChunks', 8, title: 'Radius in chunks'),
        root.options('mode', 'SPATIAL_JIGSAW'),
        root.options(
          'branchFailurePolicy',
          'FAIL_ASSEMBLY',
          title: 'Failed branch',
        ),
        root.toggle('requireCaps'),
        root.options('compatibility', 'IRIS_EXTENDED'),
        root.options('placeMode', 'STRUCTURE_PIECE'),
        if (root.get('compatibility') == 'VANILLA_PORTABLE')
          hint(
            'Vanilla requires terminating branches, depth at most 20, radius at most 8 and portable pieces.',
          ),
        group('Workcell'),
        for (final axis in ['x', 'y', 'z'])
          root
              .child('cellSize', prefix: 'Cell')
              .number(
                axis,
                15,
                decimal: false,
                min: 1,
                max: axis == 'y' ? 192 : 128,
                title: axis.toUpperCase(),
              ),
        if (root.get('mode') == 'PLANAR_JIGSAW')
          action('Planar workcells', () => jigProperty(root, 'planarWorkcells'))
        else
          root.text('spatialWorkcellDisplayName', title: 'Workcell label'),
        bar([
          action('Block replacements', () => jigProperty(root, 'edit')),
          action('Loot', () => jigProperty(root, 'loot')),
        ]),
      ] else if (ui.tab == 'Graph') ...[
        hint('${files.length} resources reachable from $start'),
        searchBox(
          'Filter graph',
          ui.query,
          (text) => setState(() => ui.query = text),
        ),
        for (final type in ['jigsaw-pools', 'jigsaw-pieces']) ...[
          Row(
            children: [
              Expanded(
                child: group(type == 'jigsaw-pools' ? 'Pools' : 'Pieces'),
              ),
              tool(
                'New $type',
                () => newResource(type: type),
                icon: ArcaneIcon.plus,
              ),
            ],
          ),
          for (final file in members.where((f) => f.startsWith('$type/')))
            jigToolLink(file),
        ],
      ] else if (ui.tab == 'Themes') ...[
        hint(
          'Iris selects one theme per assembly by weight. Unrestricted pieces work with every theme.',
        ),
        if (themes is List)
          for (final (i, v) in themes.indexed)
            if (v is Json) ...[
              Row(
                children: [
                  Expanded(
                    child: root
                        .child('themeSets')
                        .child(i, prefix: 'Theme ${i + 1}')
                        .text('key', inline: true, title: 'Theme ${i + 1}'),
                  ),
                  tool(
                    'Remove theme ${i + 1}',
                    () => root.removeAt('themeSets', i),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
              root
                  .child('themeSets')
                  .child(i, prefix: 'Theme ${i + 1}')
                  .numeric('weight', 1),
            ],
        bar([
          action('Add theme', () {
            final taken = jigItems(themes).map((t) => t['key']).toSet();
            var i = 1;
            while (taken.contains('theme-$i')) {
              i++;
            }
            root.append('themeSets', {'key': 'theme-$i', 'weight': 1});
          }),
        ]),
      ] else
        jigPlacement(),
    ], gap: 6);
  }

  void jigProperty(_Fields f, String field) {
    if (f.get(field) == null) {
      final type = Schemas.forPath(f.file);
      final spec = f.schema(field);
      f.set(
        field,
        widget.schemas.initial(type, spec, reference: index.firstKey),
      );
    }
    f.open(field);
  }

  Widget jigPlacement() {
    final key = loadKey(path);
    final placements = <({String from, int i})>{
      for (final link in index.usedBy[path] ?? const <Link>[])
        if (link.trail.length > 2 &&
            link.trail.first == 'structures' &&
            link.trail[1] is int)
          (from: link.from, i: link.trail[1] as int),
    };
    void place() => selectAsset(
      'Place $key',
      [
        for (final type in ['dimensions', 'regions', 'biomes'])
          ...?index.byType[type],
      ],
      '',
      (file) {
        try {
          final next = pack.placeKit(key, file);
          change(() => history!.edit(next));
        } on FormatException catch (e) {
          setState(() => message = e.message);
        }
      },
    );
    Widget placement(String file, int n) {
      final owner = _Fields(this, pack.read(file), file: file);
      final item = owner.child('structures').child(n, prefix: '$file ${n + 1}');
      final kind = item.get('distribution', 'RANDOM_SPREAD'),
          anchor = '${item.get("anchor", "LEGACY")}';
      return stack([
        rule(),
        rowItem(
          'Edit placement in $file',
          () => item.open(),
          text: file,
          trailing: ArcaneIcon.pencil(size: IconSize.xs),
        ),
        item.text('placementId', title: 'Placement ID'),
        item.options('distribution', 'RANDOM_SPREAD'),
        if (kind == 'RANDOM_SPREAD') ...[
          item.numeric('spacing', 32, title: 'Spacing in chunks'),
          item.numeric('separation', 8, title: 'Separation'),
          if (item.get('spacing', 32) is num &&
              item.get('separation', 8) is num &&
              item.get('spacing', 32) <= item.get('separation', 8))
            hint('Spacing must exceed separation.'),
        ],
        if (kind == 'DENSITY') item.numeric('density', .02),
        if (kind == 'CONCENTRIC_RINGS') ...[
          item.numeric('ringCount', 128),
          item.numeric('ringDistance', 32),
          item.numeric('ringSpread', 3),
        ],
        item.numeric('salt', 165745296),
        item.options('anchor', 'LEGACY'),
        if (anchor == 'LEGACY') item.toggle('underground'),
        item.numeric('minHeight', -2032),
        item.numeric('maxHeight', 2032),
        if (anchor.startsWith('CAVE_')) ...[
          item.references('caveBiomes', 'biomes'),
          item.numeric('caveAnchorAttempts', 8, title: 'Search attempts'),
          item.numeric('caveAnchorScanStep', 1, title: 'Vertical step'),
          item.numeric('caveMinimumClearance', 3, title: 'Cave clearance'),
        ],
        item
            .child('terrain', prefix: item.name('terrain'))
            .options('mode', 'SOURCE', title: 'Terrain'),
        item.toggle('underwater', false, 'Allow submerged starts'),
        item.toggle('allowWater', false, 'Allow river crossings'),
        bar([
          action('Remove from ${loadKey(file)}', () {
            final list = item.get('structures');
            if (list is List &&
                list.length == 1 &&
                item.get('nativeStructures', []).isEmpty == true) {
              owner.removeAt('structures', n);
            } else if (list is List) {
              item.set('structures', [...list]..remove(key));
            }
          }),
        ]),
      ], gap: 5);
    }

    return stack([
      bar([action('Add placement', place, primary: true)]),
      if (placements.isEmpty)
        hint('Choose a dimension, region or biome to generate this structure.'),
      for (final entry in placements) placement(entry.from, entry.i),
    ]);
  }

  Widget jigBack() {
    final ui = jigUI;
    final owners = <String>{
      for (final link in index.usedBy[path] ?? const <Link>[])
        if (link.from.startsWith('jigsaw-') ||
            link.from.startsWith('structures/'))
          link.from,
    };
    return bar([
      if (ui.root.isNotEmpty && pack.files.containsKey(ui.root))
        action('Replay ${loadKey(ui.root)}', () => jigOpen(ui.root)),
      if (owners.isNotEmpty)
        action(
          'Used by (${owners.length})',
          () => selectAsset('Used by ${loadKey(path)}', owners, '', jigOpen),
        ),
      action('Structure templates', createKit),
    ], gap: 4);
  }

  Widget? jigThumb(JigPiece? piece, {double size = 56}) {
    final bytes = piece == null
        ? null
        : jigUI.sample(piece.object, widget.atlas);
    if (bytes == null) return null;
    return Image.memory(
      bytes,
      width: size,
      height: size,
      alt: '${piece!.object} model',
    );
  }

  Widget jigPoolView(double w, double h, Json doc) {
    final ui = jigUI, graph = ui.prepare(pack, path), root = _Fields(this, doc);
    final raw = doc['pieces'];
    final entries = raw is List ? raw : const [];
    ui.member = ui.member.clamp(0, math.max(0, entries.length - 1));
    final member = root
        .child('pieces')
        .child(ui.member, prefix: 'Member ${ui.member + 1}');
    final value = member.object;
    final current = graph.piece('${member.get("piece", "")}');
    final fallback = '${doc["fallback"] ?? ""}';
    final scene = inset(
      stack([
        jigBack(),
        Row(
          children: [
            Expanded(child: heading('Pool entries')),
            tool('Add piece', () {
              ui.member = entries.length;
              root.addReference(
                'pieces',
                'jigsaw-pieces',
                unique: false,
                title: 'Add piece',
                wrap: (s) => {'piece': s, 'weight': 1, 'chance': 1},
              );
            }),
            tool('Empty end', () {
              ui.member = entries.length;
              root.append('pieces', {'empty': true, 'weight': 1, 'chance': 1});
            }),
          ],
        ),
        if (entries.isEmpty)
          hint('An empty pool ends the branch unless a fallback is required.'),
        if (entries.isNotEmpty)
          ListView.builder(
            key: ValueKey('members-$path'),
            height: math.min(entries.length * 65.0, math.max(220.0, h - 190)),
            itemCount: entries.length,
            itemExtent: 65,
            itemBuilder: (_, i) {
              final data = entries[i];
              if (data is! Json) {
                return rowItem(
                  'Edit entry ${i + 1}',
                  () => root.open('pieces'),
                );
              }
              final name = '${data["piece"] ?? ""}',
                  empty = data['empty'] == true,
                  part = graph.piece(name);
              return rowItem(
                'Select member ${i + 1}',
                () => setState(() => ui.member = i),
                active: ui.member == i,
                height: 64,
                leading: jigThumb(part),
                text: empty
                    ? 'End branch'
                    : name.isEmpty
                    ? 'Missing piece'
                    : name,
                trailing: label(
                  '×${data["weight"] ?? 1}   ${jigPercent(data["chance"])}',
                  muted: true,
                  size: 12,
                ),
              );
            },
          ),
        hint(
          'Chance decides which entries participate. Weight controls their relative frequency.',
        ),
        if (current != null && ui.sample(current.object, widget.atlas) != null)
          Center(child: jigThumb(current, size: 174)!),
      ]),
    );
    final inspector = stack([
      group('Fallback'),
      root.reference('fallback', 'jigsaw-pools'),
      root.toggle('mandatoryFallback'),
      if (fallback == loadKey(path))
        hint('A pool cannot fall back to itself.')
      else if (fallback.isNotEmpty)
        jigToolLink(
          'jigsaw-pools/$fallback.json',
          title: 'Inspect fallback',
          text: 'Inspect $fallback',
        )
      else if (doc['mandatoryFallback'] == true)
        hint('Choose a fallback pool with a terminal piece.'),
      if (value is Json) ...[
        rule(),
        group('Member ${ui.member + 1}'),
        if (member.get('empty') == true)
          hint('End this branch without placing another piece.')
        else ...[
          member.reference('piece', 'jigsaw-pieces', optional: false),
          if (current != null)
            jigToolLink(
              'jigsaw-pieces/${current.key}.json',
              title: 'Edit member piece',
              text: 'Edit ${current.key}',
              trailing: ArcaneIcon.chevronRight(size: IconSize.xs),
            ),
        ],
        member.numeric('weight', 1),
        member.numeric('chance', 1.0),
        bar([
          action('Duplicate member', () {
            ui.member = entries.length;
            root.append('pieces', value);
          }),
          action('Remove member', () => root.removeAt('pieces', ui.member)),
        ]),
      ],
    ], gap: 6);
    return splitView(w, h, scene, inspector);
  }

  String jigPercent(dynamic value) => value is num
      ? '${(value * 100).toStringAsFixed(value * 100 % 1 == 0 ? 0 : 1)}%'
      : '100%';

  Widget jigPieceView(double w, double h, Json doc) {
    final ui = jigUI, graph = ui.prepare(pack, path), root = _Fields(this, doc);
    final part = graph.piece(loadKey(path))!;
    final sockets = part.sockets;
    ui.selected = ui.selected.clamp(0, math.max(0, sockets.length - 1));
    final selected = sockets.isEmpty ? null : sockets[ui.selected];
    final size = part.size;
    final file = 'objects/${part.object}.iob';
    final monitor = toolModel;
    final key = (pack, path, ui.model, ui.model ? null : ui.selected);
    String error = '';
    if (ui.imageKey != key) {
      ui.image = null;
      ui.volume = null;
      if (size != origin && pack.files.containsKey(file)) {
        try {
          final model = objectUI.fixed(pack.files[file]!).model;
          if (ui.model) {
            ui.volume = model;
          } else {
            ui.image = part.outline(model, selected?.index ?? -1);
          }
          ui.imageKey = key;
        } on FormatException catch (e) {
          error = e.message;
        }
      }
    }
    if (ui.model && ui.volume != null) {
      final target = path;
      monitor.bind(pack, seed, '3D piece', ui.volume!, (source, _) {
        final piece = JigGraph(source).piece(loadKey(target));
        final bytes = source.files['objects/${piece?.object}.iob'];
        if (bytes == null) {
          throw const FormatException('Select a fixed object for this piece.');
        }
        return FixedObject.read(bytes).model;
      });
    }
    void select(int n) => setState(() {
      ui.selected = n;
      ui.details = 'Connector';
      ui.move = false;
    });
    void add() {
      final used = sockets.map((c) => c.face).toSet();
      final face =
          [
            for (int i = 0; i < 6; i++)
              if (!used.contains(i)) i,
          ].firstOrNull ??
          0;
      final pool = selected?.pool ?? index.firstKey('jigsaw-pools') ?? '';
      select(sockets.length);
      root.append(
        'connectors',
        jigsawSocket(size.x, size.y, size.z, face, pool),
      );
    }

    void point(double u, double v) {
      if (ui.move && selected != null) {
        final (x, z) = part.projection.point(u, v);
        final next = (x: x, y: selected.position.y, z: z);
        if (!size.contains(next)) return;
        root
            .child('connectors')
            .child(selected.index)
            .set('position', next.json);
        setState(() => ui.move = false);
      } else {
        final hit = part.hit(u, v);
        if (hit != null) select(sockets.indexWhere((c) => c.index == hit));
      }
    }

    final scene = inset(
      stack([
        jigBack(),
        bar([
          jigTabs(
            ['Connections', '3D piece'],
            ui.model ? '3D piece' : 'Connections',
            (s) {
              ui.model = s == '3D piece';
              ui.move = false;
            },
          ),
          if (!ui.model && selected != null)
            tool(
              'Move on grid',
              () => setState(() => ui.move = !ui.move),
              active: ui.move,
            ),
          if (ui.image != null || ui.volume != null) jigSave('piece', ui.image),
        ]),
        if (error.isNotEmpty) hint(error),
        if (ui.image != null || ui.volume != null) ...[
          if (ui.model) ...[
            if (!modelWindows.containsKey(modelKey))
              monitor.preview(this, math.max(190, h * .54)),
          ] else
            jigPicture('Piece connections', ui.image!, h * .54, select: point),
          hint(
            ui.move
                ? 'Click a cell to move the selected connector. Y stays fixed.'
                : ui.model
                ? '${part.object}   ·   ${size.x} × ${size.y} × ${size.z}'
                : 'North ↑   ·   Lighter blue indicates height. Select an orange or green point.',
          ),
        ] else
          hint('Select a fixed object for this piece in Piece.'),
        Row(
          children: [
            Expanded(child: heading('Connectors')),
            tool(
              'Add connector',
              size == origin ? null : add,
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        if (sockets.isEmpty)
          hint('Add a connector to join this piece to a pool.'),
        for (final (i, c) in sockets.indexed)
          rowItem(
            'Connector ${i + 1}',
            () => select(i),
            active: selected == c,
            text: c.label,
            trailing: Container(
              constraints: BoxConstraints(maxWidth: math.min(170.0, w * .22)),
              child: label(c.issue(size) ?? c.pool, size: 12, muted: true),
            ),
          ),
      ], gap: 5),
    );

    final panel = stack([
      jigTabs(
        ['Connector', 'Matches', 'Piece', 'Rules'],
        ui.details,
        (s) => ui.details = s,
      ),
      if (ui.details == 'Piece') ...[
        root.text('displayName'),
        rowItem(
          'Choose piece object',
          () => pickValue(
            'Fixed object',
            part.object,
            [
              for (final f in index.byType['objects'] ?? const <String>[])
                _Option(loadKey(f), f, f),
            ],
            (value) => root.set('object', value),
            type: 'objects',
          ),
          text: part.object.isEmpty ? 'Choose fixed object' : part.object,
          trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
        ),
        bar([
          if (pack.files.containsKey(file))
            action('Inspect model', () {
              openTool('Objects');
              selectToolFile(file);
            }),
          action(
            'Import .iob',
            () => newResource(
              type: 'objects',
              linked: (next, key) {
                final file = root.file;
                final result = next.write(
                  file,
                  next.read(file)..['object'] = key,
                );
                change(() => history!.edit(result));
              },
            ),
          ),
        ]),
        root.toggle('rotatable', true),
        root.toggle('collidable', true),
        hint(
          '${size.x} × ${size.y} × ${size.z} blocks. Connector positions start at the lowest corner.',
        ),
      ] else if (ui.details == 'Rules') ...[
        root.child('rules').toggle('terminal'),
        root.child('rules').numeric('minimumDepth', 0),
        root.child('rules').numeric('maximumDepth', 30),
        root.child('rules').numeric('minimumPlacements', 0),
        root.child('rules').numeric('maximumPlacements', 0),
        hint(
          'A maximum of zero allows any number of copies within the assembly limit.',
        ),
        group('Allowed themes'),
        if (doc['themes'] is List)
          for (final (i, theme) in (doc['themes'] as List).indexed)
            rowItem(
              'Remove theme $theme',
              () => root.removeAt('themes', i),
              text: '$theme',
              trailing: ArcaneIcon.x(size: IconSize.xs),
            ),
        bar([
          action('Choose theme', () {
            final all = <String>{
              for (final f in index.byType['structures'] ?? const <String>[])
                for (final v in jigItems(graph.doc(f)?['themeSets']))
                  if (v['key'] is String) v['key'] as String,
            };
            pickValue('Theme', '', [for (final t in all) _Option(t)], (s) {
              if (doc['themes'] is! List || !doc['themes'].contains(s)) {
                root.append('themes', s);
              }
            }, custom: true);
          }),
        ]),
        hint('Leave this list empty to use the piece in every theme.'),
      ] else if (selected == null) ...[
        hint('Choose a fixed object and add a connector to inspect matches.'),
        action('Piece settings', () => setState(() => ui.details = 'Piece')),
      ] else if (ui.details == 'Matches') ...[
        jigMatches(graph, part, selected),
      ] else
        jigConnector(root, part, selected),
    ], gap: 6);
    return splitView(
      w,
      h,
      scene,
      panel,
      width: 364,
      id: 'piece-$path-${ui.details}-${ui.selected}',
      keepScene: modelWindows.containsKey(modelKey),
    );
  }

  Widget jigConnector(_Fields root, JigPiece piece, JigSocket socket) {
    final ui = jigUI;
    final size = piece.size, loc = socket.position;
    final f = root
        .child('connectors')
        .child(socket.index, prefix: 'Connector ${socket.index + 1}');
    final p = f.child('position');
    final issue = socket.issue(size);
    return stack([
      if (issue != null) hint(issue),
      f.reference('pool', 'jigsaw-pools', optional: false),
      bar([
        action('Check matches', () => setState(() => ui.details = 'Matches')),
        if (pack.files.containsKey('jigsaw-pools/${socket.pool}.json'))
          action(
            'Edit pool',
            () => jigOpen('jigsaw-pools/${socket.pool}.json'),
          ),
      ]),
      f.choice('direction', directions.first, directions),
      f.choice('top', directions[4], directions),
      f.choice('joint', 'ROLLABLE', ['ROLLABLE', 'ALIGNED']),
      if (size != origin) ...[
        Row(
          spacing: 4,
          children: [
            for (final (key, n, dim) in [
              ('x', loc.x, size.x),
              ('y', loc.y, size.y),
              ('z', loc.z, size.z),
            ])
              Expanded(
                child: p.number(
                  key,
                  n,
                  decimal: false,
                  min: 0,
                  max: dim - 1,
                  title: key.toUpperCase(),
                  width: 13,
                ),
              ),
          ],
        ),
        bar([
          action(
            'Snap to face',
            socket.face < 0
                ? null
                : () => f.update((d) {
                    d['position'] = facePosition(
                      size.x,
                      size.y,
                      size.z,
                      socket.face,
                    );
                    d['top'] = directions[socket.face < 4 ? 4 : 0];
                  }),
          ),
          action(
            'Remove connector',
            () => root.removeAt('connectors', socket.index),
          ),
        ]),
      ],
      f.text('name', inline: true, title: 'Name'),
      f.text('targetName', inline: true, title: 'Target'),
      f.text('channel', inline: true, title: 'Channel'),
      if (socket.target.trim() != socket.target ||
          socket.channel.trim() != socket.channel)
        hint('Leading and trailing spaces affect matching.'),
      group('Final block'),
      f.block('finalState', 'minecraft:air'),
      f.numeric('selectionPriority', 0),
      f.numeric('placementPriority', 0),
    ], gap: 6);
  }

  Widget jigMatches(JigGraph graph, JigPiece owner, JigSocket socket) {
    final fits = graph.candidates(owner, socket).toList();
    return stack([
      group('${fits.where((m) => m.issue == null).length} physical matches'),
      hint('Target “${socket.target}”   ·   Channel “${socket.channel}”'),
      hint('Assembly also checks themes, limits and collisions.'),
      for (final (i, match) in fits.indexed) ...[
        if (i == 0 || fits[i - 1].pool != match.pool)
          jigToolLink(
            'jigsaw-pools/${match.pool}.json',
            title: 'Inspect pool ${match.pool}',
            text: '${i == 0 ? "Pool" : "Fallback"}   ${match.pool}',
          ),
        if (match.entry.isNotEmpty)
          rowItem(
            'Candidate ${i + 1}',
            match.piece == null
                ? null
                : () {
                    jigOpen('jigsaw-pieces/${match.piece!.key}.json');
                    jigUI.details = 'Connector';
                    jigUI.selected = match.piece!.sockets
                        .indexWhere((s) => s.index == match.socket)
                        .clamp(0, math.max(0, match.piece!.sockets.length - 1));
                  },
            text: match.piece?.key ?? '${match.entry["piece"] ?? "Empty"}',
            leading: jigThumb(match.piece),
            height: 60,
            trailing: label(
              '×${match.entry["weight"] ?? 1}  ${jigPercent(match.entry["chance"])}',
              size: 11,
              muted: true,
            ),
          ),
        label(
          match.description,
          color: match.issue == null ? paint.link : paint.muted,
          wrap: true,
          size: 12,
        ),
      ],
    ], gap: 5);
  }
}
