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

  Widget recipeHierarchy(Recipe recipe, RecipePart? selected) {
    final hidden = <RecipePart>[];
    final items = <Widget>[];
    for (final node in recipe.nodes) {
      if (hidden.any((p) => p.contains(node))) continue;
      final folded = designer.collapsed.contains(node.key);
      if (folded) hidden.add(node);
      final hasChildren =
          node.shape.containsKey('part') ||
          (node.data['children'] is List && node.data['children'].isNotEmpty);
      items.add(
        Row(
          children: [
            SizedBox(width: math.min(80, node.depth * 12).toDouble()),
            if (hasChildren)
              tool(
                'Toggle ${node.key}',
                () => setState(() {
                  if (!designer.collapsed.remove(node.key)) {
                    designer.collapsed.add(node.key);
                  }
                }),
                icon: folded ? ArcaneIcon.chevronRight : ArcaneIcon.chevronDown,
                padding: 3,
              )
            else
              const SizedBox(width: 22),
            Expanded(
              child: rowItem(
                'Select ${node.key}',
                () {
                  setState(() {
                    designer.node = node.key;
                    designer.section = 'Parts';
                  });
                },
                text: node.title,
                tip: node.key,
                active: node == selected,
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
    return stack([
      bar([
        tool('Add root', () => insertPart(null)),
        if (selected != null) tool('Add child', () => insertPart(selected)),
      ], gap: 0),
      rule(),
      ...items,
      rule(),
      if (selected != null) ...[
        bar([
          tool(
            'Move part',
            removable ? () => movePart(recipe, selected) : null,
          ),
          tool(
            'Duplicate part',
            selected.isCopy
                ? null
                : () => recipeEdit(
                    (r) => designer.node = r.duplicate(r.byKey(selected.key)),
                  ),
            icon: ArcaneIcon.copy,
          ),
          tool(
            'Remove part',
            removable
                ? () => recipeEdit((r) {
                    r.remove(r.byKey(selected.key));
                    designer.node = selected.parent?.key ?? '';
                  })
                : null,
            icon: ArcaneIcon.x,
          ),
        ], gap: 1),
        bar([tool('Save part', () => savePart(recipe, selected))]),
        Checkbox(
          label: 'Only this subtree',
          value: designer.isolated,
          onChanged: (value) => setState(() => designer.isolated = value),
        ),
      ],
    ], gap: 3);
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
    progress = 1;
    models = List.generate(count, (_) => Model());
    objectImage = null;
    if (recipe.issues.isNotEmpty) return;
    final growth = Growth(pack, recipe, base, modelIndex);
    models[modelIndex] = growth.model(source);
    ui.clipped = growth.clipped;
    renderObject();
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
              progress = 1;
              replay?.cancel();
              renderObject();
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
    final ready =
        recipe.issues.isEmpty && models.isNotEmpty && objectImage != null;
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
          modelControls(),
          Image.memory(
            objectImage!,
            alt: 'Procedural preview',
            fillWidth: true,
            height: (h * .47).clamp(205, 490).toDouble(),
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
          playback(),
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
      modelIndex = angle = 0;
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
    final tree = recipeHierarchy(recipe, selected);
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
      return splitView(
        w,
        h,
        stack([scene, rule(), inset(tree)]),
        detail,
        width: 332,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 205,
          height: h,
          color: paint.inset,
          child: scroll(inset(tree, x: 5, y: 8), h, id: 'tree-$path'),
        ),
        Container(width: 1, height: h, color: paint.divider),
        Expanded(child: scroll(scene, h, id: 'recipe-scene-$path')),
        Container(width: 1, height: h, color: paint.divider),
        Container(
          width: 335,
          height: h,
          color: paint.panel,
          child: scroll(
            inset(detail, x: 10, y: 8),
            h,
            id: 'recipe-$path-${ui.node}-${ui.section}',
          ),
        ),
      ],
    );
  }
}
