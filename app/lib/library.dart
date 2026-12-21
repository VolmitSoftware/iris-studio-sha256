part of 'studio.dart';

extension _Library on _Studio {
  void openProject(bool folder) => run(() async {
    final input = await host.open(folder: folder);
    if (input != null) load(input);
  });
  Widget welcome(double w, double h) {
    final side = w >= 800 ? 270.0 : 0.0;
    final chosen = Foundation.values[templateIndex];
    final samples = widget.samples;
    final recentList = stack([
      group('Projects'),
      rowItem(
        'Create dimension',
        () => start(Foundation.blank),
        leading: ArcaneIcon.plus(size: IconSize.sm),
      ),
      rowItem(
        'Open folder',
        busy ? null : () => openProject(true),
        leading: ArcaneIcon.folderOpen(size: IconSize.sm),
      ),
      rowItem(
        'Open ZIP',
        busy ? null : () => openProject(false),
        leading: ArcaneIcon.archive(size: IconSize.sm),
        tip: 'Open an Iris pack ZIP or compiled .iris file',
      ),
      rowItem(
        'Connect to server',
        busy ? null : connect,
        leading: ArcaneIcon.link(size: IconSize.sm),
      ),
      rowItem(
        'My templates',
        () => templateLibrary(),
        leading: ArcaneIcon.copy(size: IconSize.sm),
      ),
      rowItem('Browse blocks', () => browse((_) {}), leading: art('palettes')),
      rule(),
      group('Recent projects'),
      if (recent.isEmpty)
        inset(
          hint('Open or create a dimension to keep a draft on this device.'),
        ),
      for (final e in recent.entries.toList().reversed)
        Row(
          children: [
            Expanded(
              child: _Press(
                e.value,
                busy
                    ? null
                    : () => run(() async {
                        await saving;
                        final source = await host.loadDraft(e.key);
                        final revisions = await readRevisions(e.key);
                        if (mounted) load(source, e.key, revisions);
                      }),
                fill: true,
                height: 48,
                child: stack([
                  label(e.value.split('  ·  ').first),
                  label(e.value.split('  ·  ').last, muted: true, size: 11),
                ], gap: 2),
              ),
            ),
            tool(
              'Duplicate ${e.value.split('  ·  ').first}',
              busy
                  ? null
                  : () => run(() async {
                      await saving;
                      load(await host.loadDraft(e.key));
                    }),
              icon: ArcaneIcon.copy,
            ),
          ],
        ),
    ], gap: 2);
    final templates = stack([
      group('Start from a template'),
      for (final (i, type) in Foundation.values.indexed)
        _Press(
          type.title,
          () => setState(() {
            templateIndex = i;
            galleryRegion = -2;
            galleryBiome = 0;
            gallery.select(0);
          }),
          fill: true,
          height: 49,
          active: templateIndex == i,
          child: Row(
            spacing: 9,
            children: [
              if (samples == null)
                blockIcon(type.surface, 34)
              else
                Image.memory(
                  samples.icon(type, 0),
                  alt: '${type.title} sample',
                  width: 41,
                  height: 41,
                ),
              Expanded(
                child: stack([
                  label(type.title, bold: templateIndex == i),
                  label(type.summary, size: 11, muted: true),
                ], gap: 1),
              ),
            ],
          ),
        ),
    ], gap: 2);
    final draft = Creation(chosen, catalog: widget.catalog);
    final selected = draft.selectedHabitats.toList();
    final region = galleryRegion < 0 || selected.isEmpty
        ? null
        : selected[galleryRegion];
    final key = region?.keys[galleryBiome];
    final counts = foundationCounts.putIfAbsent(chosen, () {
      final source =
          (Creation(chosen, catalog: widget.catalog)
                ..key = 'preview'
                ..name = chosen.title)
              .build();
      int count(String type) =>
          source.files.keys.where((p) => p.startsWith('$type/')).length;
      return '${count("regions")} regions   /   ${count("biomes")} biomes   /   ${count("generators")} generators   /   ${count("objects")} models   /   ${count("procedural")} recipes';
    });
    final scene = galleryRegion == -2 && samples != null
        ? gallery.load(samples, chosen)
        : null;
    final level = gallery.level ?? (chosen.roof ? draft.sea + 49 : null);
    final sample = scene != null
        ? gallery.render(landscape, scene, level)
        : region == null || key == null
        ? thumbnails.putIfAbsent(chosen, () => landscape.diagram(draft))
        : biomeThumbnails.putIfAbsent((region.source, key), () {
            final source = widget.catalog!.components(
              region.source,
              only: region,
            );
            final model = biomeSketch(
              source,
              source.read('biomes/$key.json'),
              draft.seed,
            );
            return model.render(widget.atlas, pixels: 690);
          });
    final preview = stack([
      Row(
        spacing: 9,
        children: [
          art('world-3d'),
          Expanded(child: heading(chosen.title)),
          action('Use ${chosen.title}', () => start(chosen), primary: true),
        ],
      ),
      hint(chosen.summary),
      if (selected.isNotEmpty) label(counts, size: 12, wrap: true),
      rule(),
      if (selected.isNotEmpty || samples != null)
        bar([
          if (samples != null)
            tool(
              'Iris samples',
              () => setState(() => galleryRegion = -2),
              active: scene != null,
            ),
          tool(
            'Terrain',
            () => setState(() => galleryRegion = -1),
            active: region == null && scene == null,
          ),
          for (final (i, r) in selected.indexed)
            _Press(
              r.name,
              () => setState(() {
                galleryRegion = i;
                galleryBiome = 0;
              }),
              active: region == r,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [swatch(r.color, 9), label(r.name)],
              ),
            ),
        ], gap: 3),
      Image.memory(
        sample,
        alt: scene != null
            ? '${chosen.title} Iris chunk ${scene.x}, ${scene.z}'
            : region == null
            ? '${chosen.title} terrain sketch'
            : '${region.title(key!)} biome sketch',
        height: (h * .43).clamp(190, 490),
        fillWidth: true,
      ),
      if (scene != null && samples != null) ...[
        bar([
          for (var i = 0; i < samples.count(chosen); i++)
            _Press(
              'Location ${i + 1}',
              () => setState(() => gallery.select(i)),
              active: gallery.location == i,
              height: 48,
              padding: 4,
              child: Image.memory(
                samples.icon(chosen, i),
                alt: 'Location ${i + 1}',
                width: 42,
                height: 42,
              ),
            ),
        ], gap: 3),
        Row(
          spacing: 6,
          children: [
            tool(
              'Rotate sample',
              () => setState(() => gallery.turn++),
              icon: ArcaneIcon.rotateCw,
            ),
            tool(
              'Surface',
              () => setState(() => gallery.level = null),
              active: gallery.level == null,
            ),
            Expanded(
              child: Slider(
                label: 'Sample slice',
                min: scene.minY.toDouble(),
                max: (scene.minY + scene.height - 1).toDouble(),
                value: (level ?? scene.minY + scene.height - 1).toDouble(),
                onChanged: (y) => setState(() => gallery.level = y.round()),
              ),
            ),
            label(
              'Y ${level ?? scene.minY + scene.height - 1}',
              mono: true,
              size: 12,
            ),
            tool(
              'Save sample PNG',
              busy
                  ? null
                  : () => run(() async {
                      await host.save(
                        '${chosen.name}-${scene.x}-${scene.z}.png',
                        sample,
                      );
                    }),
              icon: ArcaneIcon.download,
            ),
          ],
        ),
        hint(
          'Generated by Iris   /   Seed 1337   /   Chunk ${scene.x}, ${scene.z}${chosen.roof && gallery.level == null ? "   /   Roof cut away" : ""}',
        ),
      ] else if (region != null) ...[
        bar([
          for (final (i, name) in region.land.indexed)
            tool(
              name.replaceFirst('Underworld ', ''),
              () => setState(() => galleryBiome = i),
              active: galleryBiome == i,
              tab: true,
              tip: region.keys[i],
            ),
        ], gap: 3),
        hint('Biome sketch   /   ${region.coast.join("   ·   ")}'),
        if (draft.caves)
          hint('Underground   /   ${region.caves.join("   ·   ")}'),
      ] else ...[
        bar([
          blockIcon(draft.surface, 26),
          label(words(draft.surface)),
          blockIcon(draft.rock, 26),
          label(words(draft.rock)),
        ]),
        hint(
          'Terrain sketch   /   Y ${draft.floor} to ${draft.ceiling - 1}   /   Sea Y ${draft.sea}',
        ),
      ],
    ], gap: 9);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (side > 0)
          SizedBox(
            width: side,
            height: h,
            child: inset(
              island(scroll(inset(recentList, x: 5, y: 0), h - 20)),
              x: 6,
              y: 6,
            ),
          ),
        Expanded(
          child: scroll(
            inset(
              stack([
                if (side == 0) recentList,
                if (w >= 930)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 22,
                    children: [
                      SizedBox(
                        width: 285,
                        child: scroll(templates, h - 36, id: 'foundations'),
                      ),
                      Expanded(child: island(inset(preview, x: 16, y: 12))),
                    ],
                  )
                else ...[
                  scroll(
                    templates,
                    (h * .32).clamp(180, 310),
                    id: 'foundations',
                  ),
                  preview,
                ],
              ]),
              x: 16,
              y: 12,
            ),
            h,
            id: 'home',
          ),
        ),
      ],
    );
  }

  String normalizeBlock(String value) =>
      value.split('[').first.replaceFirst('minecraft:', '');
  BlockAppearance appearance(String key, [Map<String, String>? data]) =>
      resolveBlock(history == null ? null : pack, key, data);

  // Give the vanilla entry its full name when a local resource shadows it.
  String browserKey(String key) {
    final id = normalizeBlock(key);
    if (history != null &&
        key.startsWith('minecraft:') &&
        pack.files.containsKey('blocks/$id.json')) {
      return 'minecraft:$id';
    }
    return id;
  }

  String stateSuffix(Map<String, String> properties) => properties.isEmpty
      ? ''
      : '[${properties.entries.map((p) => "${p.key}=${p.value}").join(",")}]';
  Widget blockIcon(String key, double size, [Map<String, String>? data]) {
    final model = appearance(key, data);
    final id = normalizeBlock(model.id);
    if (model.cyclic || !widget.atlas.blocks.contains(id)) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(child: ArcaneIcon.box(size: IconSize.sm)),
      );
    }
    return Image.memory(
      widget.atlas.icon(id, model.states),
      alt: id,
      width: size,
      height: size,
    );
  }

  void inspectBlock(String key) {
    browse((_) {}, key, inlineStates(key));
    choose = null;
    inspecting = true;
    choose = (_) {};
  }

  Widget blocks(double w, double h) {
    final local = history == null
        ? <String>{}
        : index.targets('blocks').map(loadKey).toSet();
    final catalog = <String>{
      ...widget.atlas.blocks,
      ...?widget.schemas.registry['blocks']?.keys.cast<String>(),
      ...local,
      for (final id in local)
        if (widget.schemas.registry['blocks']?[id] != null) 'minecraft:$id',
      selectedBlock,
    }.toList()..sort();
    final search = blockQuery
        .toLowerCase()
        .replaceAll(' ', '_')
        .replaceFirst('minecraft:', '');
    final matches = [
      for (final id in catalog)
        if ((!packBlocksOnly || local.contains(id)) &&
            id.toLowerCase().contains(search))
          id,
    ];
    final exact =
        blockQuery.startsWith('minecraft:') &&
            matches.contains('minecraft:$search')
        ? 'minecraft:$search'
        : search;
    if (matches.remove(exact)) matches.insert(0, exact);
    final model = appearance(selectedBlock);
    final props = widget.schemas.states(model.id, widget.atlas);
    final browseOnly = inspecting || draft == null && history == null;
    void back() => setState(() {
      inspecting = false;
      choose = null;
      message = '';
    });
    final side = w >= 800 ? 306.0 : 0.0;
    final width = w - side;
    final count = math.max(1, ((width - 38) / 113).floor());
    final size = (width - 40 - (count - 1) * 6) / count;
    final selection = stack([
      Row(
        spacing: 8,
        children: [
          blockIcon(selectedBlock, 68, state),
          Expanded(
            child: stack([
              label(words(selectedBlock), bold: true, wrap: true),
              label(
                '$selectedBlock${stateSuffix(state)}',
                mono: true,
                muted: true,
                size: 11,
                wrap: true,
                selectable: true,
              ),
            ], gap: 5),
          ),
        ],
      ),
      if (!browseOnly)
        bar([
          action('Use block', () {
            final callback = choose!;
            back();
            callback(selectedBlock);
          }, primary: true),
          if (state.isNotEmpty)
            action('Reset states', () => setState(state.clear)),
        ]),
      if (model.cyclic)
        hint(
          'Circular block reference. Choose a base block in Blocks and mods.',
        )
      else if (history != null &&
          pack.files.containsKey('blocks/$selectedBlock.json'))
        label('Inherits ${model.key}', wrap: true, muted: true),
      if (!model.cyclic &&
          !widget.atlas.blocks.contains(normalizeBlock(model.id)))
        hint('No visible model in VolmitAtlas for this block.'),
      if (editState) ...[
        group('Block states'),
        if (props.isEmpty && state.isEmpty)
          hint('This block has no listed states.'),
        for (final key in {...props.keys, ...state.keys})
          stack([
            label(key, bold: true, mono: true, size: 12),
            bar([
              for (final value in <String>{
                'Default',
                ...?props[key],
                if (state[key] != null) state[key]!,
              })
                tool(
                  value,
                  () => setState(() {
                    if (value == 'Default') {
                      state.remove(key);
                    } else {
                      state[key] = value;
                    }
                  }),
                  active: (state[key] ?? 'Default') == value,
                  padding: 6,
                  height: 24,
                ),
            ], gap: 2),
          ], gap: 4),
        if (history != null && !browseOnly) ...[
          group('Custom state'),
          TextInput(
            label: 'State name',
            size: ComponentSize.sm,
            value: customState,
            onChanged: (s) => setState(() => customState = s),
          ),
          TextInput(
            label: 'State value',
            size: ComponentSize.sm,
            value: customValue,
            onChanged: (s) => setState(() => customValue = s),
          ),
          bar([
            action(
              'Set state',
              customState.isEmpty || customValue.isEmpty
                  ? null
                  : () => setState(() {
                      state[customState] = customValue;
                      customValue = customState = '';
                    }),
            ),
          ]),
        ],
      ],
    ]);
    const pageSize = 48;
    final top = bar([
      tool('Back', back),
      heading('VolmitAtlas'),
      label('${matches.length} blocks', size: 12, muted: true),
      if (local.isNotEmpty)
        tool(
          'Pack blocks (${local.length})',
          () => setState(() {
            packBlocksOnly = !packBlocksOnly;
            page = 0;
          }),
          active: packBlocksOnly,
        ),
    ]);
    final results = stack([
      top,
      TextInput(
        label: 'Find a block',
        autofocus: true,
        value: blockQuery,
        size: ComponentSize.sm,
        onChanged: (v) => setState(() {
          blockQuery = v;
          page = 0;
        }),
      ),
      if (matches.isEmpty)
        hint(
          packBlocksOnly
              ? 'No pack blocks match. Turn off Pack blocks to search the full catalog.'
              : 'No block matches this search.',
        ),
      if (history != null &&
          !browseOnly &&
          RegExp(r'^[a-z0-9_.-]+:[a-z0-9_./-]+$').hasMatch(blockQuery) &&
          !catalog.contains(search))
        bar([
          action(
            'Select $blockQuery',
            () => setState(() {
              selectedBlock = blockQuery;
              state.clear();
            }),
          ),
        ]),
      if (side == 0) selection,
      if (matches.length > pageSize)
        bar([
          tool('Previous', page == 0 ? null : () => setState(() => page--)),
          hint('${page + 1} / ${(matches.length / pageSize).ceil()}'),
          tool(
            'Next',
            (page + 1) * pageSize >= matches.length
                ? null
                : () => setState(() => page++),
          ),
        ]),
      bar([
        for (final id in matches.skip(page * pageSize).take(pageSize))
          SizedBox(
            width: size,
            child: _Press(
              id,
              () => setState(() {
                if (selectedBlock != id) state.clear();
                selectedBlock = id;
              }),
              active: selectedBlock == id,
              fill: true,
              padding: 3,
              height: 99,
              child: stack([
                Center(child: blockIcon(id, 50)),
                Text(
                  id.replaceAll('_', ' '),
                  textAlign: TextAlign.center,
                  size: FontSize.sm,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  selectable: false,
                ),
              ], gap: 2),
            ),
          ),
      ]),
    ]);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: scroll(inset(results, x: 14, y: 10), h, id: 'blocks-$page'),
        ),
        if (side > 0)
          SizedBox(
            width: side,
            child: inset(island(scroll(inset(selection), h - 20)), x: 6, y: 6),
          ),
      ],
    );
  }
}
