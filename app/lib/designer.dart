part of 'studio.dart';

class _DesignerState {
  String resource = '', node = '', section = 'Parts';
  final collapsed = <String>{}, locked = <String>{};
  bool isolated = false, exact = false, clipped = false;
  int? previewSeed;
  int offset = 0;
  String? signature;
  final icons = <int, Uint8List>{};
  final saved = <String, Json>{};
  void reset(String file) {
    node = '';
    resource = file;
    section = 'Parts';
    collapsed.clear();
    locked.clear();
    isolated = exact = clipped = false;
    previewSeed = null;
    offset = 0;
    signature = null;
    icons.clear();
  }
}

extension _Designer on _Studio {
  void createRecipe() {
    pickValue(
      'Object templates',
      '',
      [
        for (final name in recipeTemplates)
          _Option(name, '${recipeTemplate(name)["variants"]} variations'),
      ],
      (name) => newResource(type: 'procedural', initial: recipeTemplate(name)),
    );
  }

  void recipeEdit(void Function(Recipe) fn) {
    mutate((root) => fn(Recipe(root)));
  }

  void partEdit(RecipePart part, void Function(RecipePart) edit) {
    recipeEdit((recipe) => edit(recipe.byKey(part.key)));
  }

  void insertPart(RecipePart? parent) {
    final saved = designer.saved;
    panel(
      'Add part',
      (w, h) => scroll(
        stack([
          hint(parent == null ? 'New root part' : 'Attach to ${parent.key}'),
          for (final shape in partKinds)
            rowItem(
              'Add $shape',
              () {
                closePanel();
                recipeEdit((recipe) {
                  final target = parent == null
                      ? null
                      : recipe.byKey(parent.key);
                  designer.node = recipe.append(target, Recipe.newPart(shape));
                  designer.collapsed.remove(parent?.key);
                });
              },
              leading: art('procedural'),
              trailing: label(
                switch (shape) {
                  'stem' => 'Trunk or spike',
                  'blob' => 'Crown or volume',
                  'branches' => 'Along a parent',
                  _ => 'Around a center',
                },
                size: 11,
                muted: true,
              ),
            ),
          if (saved.isNotEmpty) ...[
            group('Saved parts'),
            for (final name in saved.keys)
              Row(
                children: [
                  Expanded(
                    child: rowItem(
                      'Insert $name',
                      () => graftRecipe(parent, saved[name]!),
                      text: name,
                      leading: art('objects'),
                    ),
                  ),
                  tool(
                    'Forget $name',
                    () => run(() async {
                      saved.remove(name);
                      await host.write('part-library', jsonEncode(saved));
                    }),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
          ],
          if (index.byType['procedural']?.isNotEmpty == true) ...[
            group('Combine recipes'),
            hint(
              'Each root becomes a child of the selection. Different materials sharing a role receive separate names.',
            ),
            bar([
              action('Insert another recipe', () {
                selectAsset(
                  'Choose a recipe',
                  index.byType['procedural']!,
                  '',
                  (file) {
                    try {
                      graftRecipe(parent, pack.read(file));
                    } catch (error) {
                      setState(() => message = error.toString());
                    }
                  },
                );
              }),
            ]),
          ],
        ], gap: 6),
        h,
      ),
    );
  }

  void graftRecipe(RecipePart? parent, Json template) {
    closePanel();
    recipeEdit((recipe) {
      final target = parent == null ? null : recipe.byKey(parent.key);
      designer.node = recipe.graft(target, template);
      designer.collapsed.remove(parent?.key);
    });
  }

  void savePart(Recipe recipe, RecipePart selected) {
    var name = '';
    panel(
      'Save part',
      (w, h) => scroll(
        stack([
          hint(
            'Save the selected subtree and its materials for use in any local draft.',
          ),
          TextInput(
            label: 'Part name',
            value: name,
            onChanged: (v) => setState(() => name = v.trim()),
          ),
          if (designer.saved.containsKey(name)) hint('Choose a new name.'),
          bar([
            action(
              'Save to library',
              busy || name.isEmpty || designer.saved.containsKey(name)
                  ? null
                  : () => run(() async {
                      final entry = recipe.template(selected);
                      await host.write(
                        'part-library',
                        jsonEncode({...designer.saved, name: entry}),
                      );
                      designer.saved[name] = entry;
                      closePanel();
                    }),
              primary: true,
            ),
          ]),
        ]),
        h,
      ),
    );
  }

  void movePart(Recipe recipe, RecipePart selected) {
    final parents = recipe.nodes.where(
      (node) => !selected.contains(node) && selected.parent != node,
    );
    pickValue(
      'Move part',
      selected.parent?.key ?? 'Root',
      [
        if (selected.parent != null) const _Option('Root'),
        for (final node in parents) _Option(node.key, node.title),
      ],
      (name) => recipeEdit((current) {
        designer.node = current.move(
          current.byKey(selected.key),
          name == 'Root' ? null : current.byKey(name),
        );
        designer.collapsed.clear();
      }),
    );
  }

  Widget recipeHierarchy(Recipe recipe, RecipePart? selected, double? height) {
    final nodes = <RecipePart>[];
    RecipePart? hidden;
    for (final node in recipe.nodes) {
      if (hidden?.contains(node) == true) continue;
      hidden = designer.collapsed.contains(node.key) ? node : null;
      nodes.add(node);
    }
    Widget part(int index) {
      final node = nodes[index];
      final folded = designer.collapsed.contains(node.key);
      final hasChildren =
          node.shape.containsKey('part') ||
          (node.data['children'] is List && node.data['children'].isNotEmpty);
      return Container(
        height: 28,
        color: node == selected
            ? paint.selected
            : paint.propertyBackground(node.depth, index.isOdd),
        padding: EdgeInsets.only(
          left: 4 + math.min(72, node.depth * 14).toDouble(),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: hasChildren
                  ? tool(
                      'Toggle ${node.key}',
                      () => setState(() {
                        if (!designer.collapsed.remove(node.key)) {
                          designer.collapsed.add(node.key);
                        }
                      }),
                      icon: folded
                          ? ArcaneIcon.chevronRight
                          : ArcaneIcon.chevronDown,
                      padding: 3,
                    )
                  : null,
            ),
            Expanded(
              child: _Press(
                'Select ${node.key}',
                () => setState(() {
                  designer.node = node.key;
                  designer.section = 'Parts';
                }),
                fill: true,
                padding: 3,
                tip: '${node.title} · ${node.key}',
                child: label(node.title, size: 12, bold: node == selected),
              ),
            ),
          ],
        ),
      );
    }

    final removable =
        selected != null &&
        !selected.isCopy &&
        (selected.parent != null || (recipe.doc['parts'] as List).length > 1);
    Widget scope(bool isolated) {
      final active = designer.isolated == isolated;
      return Expanded(
        child: _Press(
          isolated ? 'Only this subtree' : 'Whole model',
          () => setState(() => designer.isolated = isolated),
          active: active,
          fill: true,
          padding: 0,
          height: 26,
          tip: isolated
              ? 'Preview the selected part and its children'
              : 'Preview all parts',
          child: Center(
            child: label(
              isolated ? 'Subtree' : 'Whole model',
              size: 12,
              bold: active,
              muted: !active,
            ),
          ),
        ),
      );
    }

    return stack([
      Container(
        height: 38,
        color: paint.panel,
        padding: const EdgeInsets.only(left: 10, right: 5),
        child: Row(
          children: [
            Expanded(child: label('Hierarchy', size: 12, bold: true)),
            tool('Add root', () => insertPart(null), icon: ArcaneIcon.plus),
            tool(
              'Add child',
              selected == null ? null : () => insertPart(selected),
              icon: ArcaneIcon.cornerDownRight,
            ),
          ],
        ),
      ),
      rule(),
      inset(Row(spacing: 2, children: [scope(false), scope(true)]), x: 6, y: 5),
      rule(),
      if (height == null)
        for (int i = 0; i < nodes.length; i++) part(i)
      else
        ListView.builder(
          key: ValueKey('tree-$path'),
          height: math.max(1, height - 113),
          itemExtent: 28,
          itemCount: nodes.length,
          itemBuilder: (_, i) => part(i),
        ),
      rule(),
      Container(
        color: paint.panel,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Row(
          children: [
            tool(
              'Move part',
              removable ? () => movePart(recipe, selected) : null,
              icon: ArcaneIcon.move,
            ),
            tool(
              'Duplicate part',
              selected == null || selected.isCopy
                  ? null
                  : () => recipeEdit(
                      (r) => designer.node = r.duplicate(r.byKey(selected.key)),
                    ),
              icon: ArcaneIcon.copy,
            ),
            tool(
              'Save part',
              selected == null ? null : () => savePart(recipe, selected),
              icon: ArcaneIcon.save,
            ),
            const Spacer(),
            tool(
              'Remove part',
              removable
                  ? () => recipeEdit((r) {
                      r.remove(r.byKey(selected.key));
                      designer.node = selected.parent?.key ?? '';
                    })
                  : null,
              icon: ArcaneIcon.trash2,
            ),
          ],
        ),
      ),
    ], gap: 0);
  }

  void prepareRecipe(Recipe recipe, RecipePart? selected) {
    final ui = designer;
    final rawSeed = recipe.doc['seed'];
    final base = ui.previewSeed ?? (rawSeed is int ? rawSeed : 1337);
    final source = ui.isolated ? selected?.key : null;
    final signature = '$path:$base:$source';
    if (galleryPath == path && ui.signature == signature && models.isNotEmpty) {
      return;
    }
    final count = recipe.doc['variants'] is int
        ? (recipe.doc['variants'] as int).clamp(1, 64)
        : 6;
    galleryPath = path;
    ui.signature = signature;
    ui.exact = ui.clipped = false;
    ui.icons.clear();
    modelIndex = modelIndex.clamp(0, count - 1);
    ui.offset = (modelIndex ~/ 4) * 4;
    models = List.generate(count, (_) => Model());
    if (recipe.issues.isNotEmpty) return;
    final growth = Growth(pack, recipe, base, modelIndex);
    models[modelIndex] = growth.model(source);
    ui.clipped = growth.clipped;
  }

  void variation(Recipe recipe, int number) {
    final ui = designer;
    if (ui.exact || models[number].voxels.isNotEmpty) return;
    final raw = recipe.doc['seed'];
    final base = ui.previewSeed ?? (raw is int ? raw : 1337);
    final growth = Growth(pack, recipe, base, number);
    models[number] = growth.model(ui.isolated ? ui.node : null);
  }

  Widget variations(Recipe recipe) {
    final ui = designer;
    final start = ui.offset;
    final end = math.min(start + 4, models.length);
    final thumbnails = <Widget>[];
    for (int i = start; i < end; i++) {
      final icon = ui.icons.putIfAbsent(i, () {
        variation(recipe, i);
        return models[i].render(widget.atlas, pixels: 144);
      });
      thumbnails.add(
        Expanded(
          child: _Press(
            'Variant $i',
            () => setState(() {
              modelIndex = i;
            }),
            fill: true,
            height: 108,
            active: modelIndex == i,
            padding: 3,
            child: stack([
              Image.memory(
                icon,
                alt: 'Variation $i',
                height: 78,
                fillWidth: true,
              ),
              Center(child: label('#$i', size: 11, muted: i != modelIndex)),
            ], gap: 1),
          ),
        ),
      );
    }
    return stack([
      Row(
        children: [
          Expanded(
            child: label(
              '${ui.exact ? "Iris" : "Sketch"} · ${models.length} variants',
              size: 12,
              bold: true,
            ),
          ),
          tool(
            'Previous variants',
            start == 0 ? null : () => setState(() => ui.offset = start - 4),
            icon: ArcaneIcon.chevronLeft,
          ),
          tool(
            'Next variants',
            end == models.length ? null : () => setState(() => ui.offset = end),
            icon: ArcaneIcon.chevronRight,
          ),
        ],
      ),
      Row(spacing: 3, children: thumbnails),
    ], gap: 2);
  }

  Widget recipeScene(Recipe recipe, RecipePart? selected, double h) {
    final ui = designer;
    final ready = recipe.issues.isEmpty && models.isNotEmpty;
    return inset(
      stack([
        previewToolbar([
          if (canSampleTools)
            action(
              'Generate variants',
              generating || !ready
                  ? null
                  : () {
                      if (ui.isolated) {
                        setState(() => ui.isolated = false);
                      }
                      generateModels(previewSeed: ui.previewSeed);
                    },
              primary: true,
            ),
          tool('New template', createRecipe),
          tool(
            'Vary seed',
            () => recipeEdit((r) {
              ui.previewSeed = null;
              r.doc['seed'] = math.Random().nextInt(2147483647);
            }),
          ),
        ]),
        if (viewError.isNotEmpty) hint(viewError),
        for (final error in recipe.issues.take(8)) hint(error),
        if (ready) ...[
          objectViewport(
            models[modelIndex],
            math.max(205, h - 305),
            'Procedural preview',
            path,
            variant: modelIndex,
          ),
          Row(
            children: [
              Expanded(
                child: label(
                  '${models[modelIndex].voxels.length} blocks · #$modelIndex',
                  size: 12,
                  muted: true,
                ),
              ),
              if (selected != null)
                Expanded(
                  child: label(selected.key, mono: true, size: 11, muted: true),
                ),
            ],
          ),
          variations(recipe),
          if (!ui.exact)
            hint(
              ui.clipped
                  ? 'Large recipe · showing a partial construction sketch.'
                  : 'Construction sketch · generate with Iris for exact block placement.',
            ),
          if (ui.exact)
            hint('Iris generated these variations in an isolated draft.'),
        ],
      ], gap: 6),
      x: 10,
      y: 8,
    );
  }

  Widget recipeDesigner(double w, double h, Json doc) {
    final ui = designer;
    if (ui.resource != path) {
      ui.reset(path);
      modelIndex = 0;
      objectUI.material = '';
      galleryPath = '';
    }
    final recipe = Recipe(doc);
    final selected =
        recipe.nodes.where((p) => p.key == ui.node).firstOrNull ??
        recipe.nodes.firstOrNull;
    ui.node = selected?.key ?? '';
    try {
      prepareRecipe(recipe, selected);
    } catch (error) {
      recipe.issues.add('Could not sketch this recipe. $error');
    }
    final tree = recipeHierarchy(recipe, selected, w < 890 ? null : h);
    final detail = stack([
      bar([
        for (final name in ['Parts', 'Materials', 'Variants', 'Placement'])
          tool(
            name,
            () => setState(() => ui.section = name),
            active: ui.section == name,
            tab: true,
            padding: 5,
          ),
      ], gap: 0),
      switch (ui.section) {
        'Materials' => recipeMaterials(recipe),
        'Variants' => variationSettings(recipe),
        'Placement' => stack([
          objectPlacements(),
          if (models.isNotEmpty) materialCounts(models[modelIndex]),
        ]),
        _ =>
          selected == null
              ? hint('Add the first part to begin.')
              : partInspector(recipe, selected),
      },
    ], gap: 7);
    final scene = recipeScene(recipe, selected, h);
    if (w < 890) {
      return splitView(w, h, scene, stack([tree, detail]), width: 332);
    }
    final treeWidth = paneWidth('Parts tree', 210, 183, w - 660);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: treeWidth - 6,
          height: h,
          color: paint.inset,
          child: tree,
        ),
        paneDivider('Parts tree', treeWidth, h, 183, w - 660, left: true),
        Expanded(
          child: splitView(
            w - treeWidth,
            h,
            scene,
            detail,
            width: 341,
            id: 'recipe-$path-${ui.node}-${ui.section}',
          ),
        ),
      ],
    );
  }
}
