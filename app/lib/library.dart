part of 'studio.dart';

extension _Library on _Studio {
  void openProject(bool folder) => run(() async {
    final input = await host.open(folder: folder);
    if (input != null) load(input);
  });
  Widget welcome(double w, double h) {
    final side = w >= 800 ? paneWidth('Projects',232,202,w-556) : 0.0;
    final usable=w-side;
    final templatesWidth=paneWidth('Foundations',270,230,usable-418);
    final chosen = Foundation.values[templateIndex];
    final samples = widget.samples;
    final recentList = stack([
      group('Project'),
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
      rule(),
      group('Library'),
      rowItem(
        'My templates',
        () => templateLibrary(),
        leading: ArcaneIcon.copy(size: IconSize.sm),
      ),
      rowItem('Browse blocks', () => browse((_) {}), leading: art('palettes')),
      rule(),
      if (side > 0 || recent.isNotEmpty) group('Recent projects'),
      if (side > 0 && recent.isEmpty)
        inset(hint('New drafts appear here.'), x: 8, y: 3),
      for (final e in recent.entries.toList().reversed)
        Row(
          children: [
            Expanded(
              child: _Press(
                e.value,
                busy
                    ? null
                    : () => run(() => reopenDraft(e.key)),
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
            selectTemplate(type);
          }),
          fill: true,
          height: 52,
          active: templateIndex == i,
          child: Row(
            spacing: 9,
            children: [
              if (samples == null)
                blockIcon(type.surface, 34)
              else
                Image.memory(
                  samples.regionIcon(type),
                  alt: '${type.title} sample',
                  width: 46,
                  height: 46,
                ),
              Expanded(
                child: stack([
                  label(type.title, bold: templateIndex == i),
                  label(type.summary, size: 12, muted: true),
                ], gap: 3),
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
    Pack examplePack() {
      if (galleryPack?.$1 != chosen) {
        final example = Creation(chosen, catalog: widget.catalog)
          ..key = 'preview'
          ..name = chosen.title;
        galleryPack = (chosen, example.build());
      }
      return galleryPack!.$2;
    }
    final counts = foundationCounts.putIfAbsent(chosen, () {
      final source = examplePack();
      int count(String type) =>
          source.files.keys.where((p) => p.startsWith('$type/')).length;
      return '${count("regions")} regions   ·   ${count("biomes")} biomes   ·   ${count("generators")} generators   ·   ${count("objects")} models   ·   ${count("procedural")} recipes';
    });
    final scene = galleryRegion == -2 && samples != null
        ? gallery.load(samples, chosen)
        : null;
    final level = chosen.roof ? draft.sea + 49 : null;
    final full = scene != null && wholeSample && galleryArea?.$1 == chosen
        ? galleryArea!.$2
        : null;
    final previewHeight = math.max(214.0, h - 300);
    final preview = stack([
      bar([
        label(chosen.title, size: 18, bold: true, wrap: true),
        _Press(
          'Use ${chosen.title}',
          () => start(chosen),
          outlined: true,
          height: 32,
          padding: 12,
          tip: 'Open the dimension wizard with ${chosen.title} selected',
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            label('Use template', bold: true),
            ArcaneIcon.arrowRight(size: IconSize.sm),
          ]),
        ),
      ], gap: 14),
      if (selected.isNotEmpty)
        Tooltip(
          message: 'Includes selected resources from IrisDimensions/${draft.edition}. Available offline.',
          child: hint('IrisDimensions/${draft.edition}   ·   $counts'),
        )
      else hint(chosen.summary),
      if (selected.isNotEmpty || samples != null)
        bar([
          if (samples != null)
            tool(
              'Iris samples',
              () => setState(() => galleryRegion = -2),
              padding: 5,
              active: scene != null,
              tab: true,
            ),
          tool(
            'Terrain',
            () => setState(() => galleryRegion = -1),
            padding: 5,
            active: region == null && scene == null,
            tab: true,
          ),
          for (final (i, r) in selected.indexed)
            _Press(
              r.name,
              () => setState(() {
                galleryRegion = i;
                galleryBiome = 0;
              }),
              active: region == r,
              tab: true,
              padding: 5,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [swatch(r.color, 9), label(r.name)],
              ),
            ),
        ], gap: 2),
      if (full != null)
        regionalView(
          full,
          previewHeight,
          1337,
          chosen.name,
          level: level,
          example: true,
        )
      else if (scene != null && wholeSample && regionError.isEmpty)
        Image.memory(
          samples!.regionIcon(chosen),
          alt: '${chosen.title} region',
          height: previewHeight,
          fillWidth: true,
        )
      else if (scene != null)
        chunkView(
          scene,
          previewHeight,
          chosen.name,
          level: level,
          example: true,
        )
      else if (region != null && key != null)
        _ResourcePreview(this, examplePack(), 'biomes/$key.json', draft.seed,
            previewHeight, false, embedded: true, key: ValueKey((chosen,key)))
      else
        Image.memory(
          thumbnails.putIfAbsent(chosen, () => landscape.diagram(draft)),
          alt: '${chosen.title} terrain sketch',
          height: (h * .43).clamp(190, 490),
          fillWidth: true,
        ),
      if (scene != null && samples != null) ...[
        rule(),
        bar([
          tool(
            'Region 32 × 32',
            () => setState(() {
              wholeSample = true;
              unawaited(loadRegion(chosen));
            }),
            active: full != null,
          ),
          for (var i = 0; i < samples.count(chosen); i++)
            _Press(
              'Location ${i + 1}',
              () => setState(() {
                wholeSample = false;
                gallery.select(i);
              }),
              active: !wholeSample && gallery.location == i,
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
        if (full == null && wholeSample)
          hint(regionError.isEmpty ? 'Loading region…' : regionError),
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
        hint('Coast   /   ${region.coast.join("   ·   ")}'),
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
        if (side > 0) ...[
          SizedBox(
            width: side-6,
            height: h,
            child: inset(
              island(scroll(inset(recentList, x: 4, y: 0), h - 20)),
              x: 6,
              y: 6,
            ),
          ),
          paneDivider('Projects',side,h,202,w-556,left:true),
        ],
        Expanded(
          child: scroll(
            inset(
              stack([
                if (side == 0) recentList,
                if (usable >= 698)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      SizedBox(
                        width: templatesWidth-6,
                        child: island(scroll(templates, h - 20, id: 'foundations')),
                      ),
                      paneDivider('Foundations',templatesWidth,h-20,230,usable-418,left:true),
                      Expanded(child: inset(preview, x: 6, y: 12)),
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
              x: side > 0 ? 2 : 12,
              y: 6,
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
    final side = w >= 800 ? paneWidth('Block state',306,278,w-460) : 0.0;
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
        hint('No visible preview model for this block.'),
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
      heading(widget.atlas.sourceLabel),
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
        if (side > 0) ...[
          paneDivider('Block state',side,h,278,w-460),
          SizedBox(
            width: side-6,
            child: inset(island(scroll(inset(selection), h - 20)), x: 6, y: 6),
          ),
        ],
      ],
    );
  }
}
