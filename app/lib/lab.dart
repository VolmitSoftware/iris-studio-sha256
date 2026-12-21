part of 'studio.dart';

class _ObjectState {
  final _objects = <Uint8List, FixedObject>{};
  final _icons = <Uint8List, Uint8List>{};
  String comparison = '', ground = '', material = '', materialQuery = '';
  int page = 0;
  void clear() {
    comparison = ground = material = materialQuery = '';
    page = 0;
    _objects.clear();
    _icons.clear();
  }

  FixedObject fixed(Uint8List bytes) {
    if (_objects.containsKey(bytes)) return _objects[bytes]!;
    if (_objects.length >= 12) _objects.remove(_objects.keys.first);
    return _objects[bytes] = FixedObject.read(bytes);
  }

  Uint8List icon(Uint8List bytes, Atlas atlas) {
    if (_icons.length >= 96 && !_icons.containsKey(bytes)) {
      _icons.remove(_icons.keys.first);
    }
    return _icons.putIfAbsent(
      bytes,
      () => fixed(bytes).model.render(atlas, pixels: 140),
    );
  }
}

extension _Lab on _Studio {
  void showFixedModel(String file) {
    final bytes = pack.files[file]!;
    final model = objectUI.fixed(bytes).model;
    if (galleryPath == file && models.isNotEmpty) return;
    models = [model];
    galleryPath = file;
    modelIndex = angle = 0;
    objectUI.material = '';
    progress = 1;
    renderObject();
  }

  void renderObject() {
    if (models.isEmpty) return;
    final model = models[modelIndex];
    var target = model;
    if (objectUI.ground.isNotEmpty &&
        model.voxels.isNotEmpty &&
        progress == 1) {
      final first = model.voxels.first;
      final low = model.voxels.fold<int>(first.y, (y, v) => math.min(y, v.y));
      final size = model.size;
      final r = ((math.max(size.width, size.depth) + 3) ~/ 2).clamp(3, 24);
      target = Model();
      for (int x = -r; x <= r; x++) {
        for (int z = -r; z <= r; z++) {
          target.voxels.add((x: x, y: low - 1, z: z, block: objectUI.ground));
        }
      }
      target.voxels.addAll(model.voxels);
    }
    objectImage = target.render(
      widget.atlas,
      angle: angle,
      fraction: progress,
      highlight: objectUI.material.isEmpty ? null : objectUI.material,
    );
  }

  void replayObject() {
    replay?.cancel();
    progress = 0;
    replay = Timer.periodic(const Duration(milliseconds: 120), (timer) {
      if (!mounted ||
          path != galleryPath ||
          !['Resources', 'Tool'].contains(tab) ||
          models.isEmpty ||
          history == null ||
          choose != null) {
        timer.cancel();
        return;
      }
      setState(() {
        progress = math.min(1, timer.tick / 16);
        if (progress == 1) timer.cancel();
        renderObject();
      });
    });
  }

  void chooseGround() {
    pickMaterialBlock(
      objectUI.ground.isEmpty
          ? {'block': 'minecraft:grass_block'}
          : {'block': objectUI.ground},
      (item) => setState(() {
        objectUI.ground = blockWithState(item);
        if (models.isNotEmpty) renderObject();
      }),
    );
  }

  Future<List<Model>> sampleModels(
    String resource,
    Report report, {
    int? previewSeed,
  }) {
    final request = ModelTool(resource, previewSeed);
    return renderTool(
      request,
      report,
      () => host.models(request.snapshot(pack), request.key, report: report),
    );
  }

  void generateModels({int? previewSeed}) {
    final resource = path;
    final procedural = fileType == 'procedural';
    generateView<List<Model>>(
      (report) => sampleModels(resource, report, previewSeed: previewSeed),
      (result) {
        if (path != resource ||
            result.isEmpty ||
            procedural &&
                (designer.previewSeed != previewSeed || designer.isolated)) {
          return;
        }
        galleryPath = resource;
        models = result;
        if (procedural) {
          designer.exact = true;
          designer.icons.clear();
        }
        modelIndex = modelIndex.clamp(0, result.length - 1);
        progress = 1;
        renderObject();
      },
    );
  }

  Widget modelControls() => bar([
    tool(
      'Rotate left',
      () => setState(() {
        angle--;
        renderObject();
      }),
      icon: ArcaneIcon.rotateCcw,
    ),
    tool(
      'Rotate',
      () => setState(() {
        angle++;
        renderObject();
      }),
      icon: ArcaneIcon.rotateCw,
    ),
    tool('Replay layers', replay?.isActive == true ? null : replayObject),
    tool('Ground block', chooseGround, active: objectUI.ground.isNotEmpty),
    if (objectUI.ground.isNotEmpty)
      tool(
        'Remove ground',
        () => setState(() {
          objectUI.ground = '';
          renderObject();
        }),
        icon: ArcaneIcon.x,
      ),
    tool(
      'Save model image',
      objectImage == null
          ? null
          : () => run(() async {
              await host.save(
                '${loadKey(path).split("/").last}-$modelIndex.png',
                objectImage!,
              );
            }),
      icon: ArcaneIcon.download,
    ),
  ], gap: 2);

  Widget playback() => Row(
    spacing: 8,
    children: [
      Expanded(
        child: Slider(
          min: 0,
          max: 1,
          value: progress,
          label: 'Construction',
          onChanged: (n) => setState(() {
            replay?.cancel();
            progress = n.toDouble();
            renderObject();
          }),
        ),
      ),
      label('${(progress * 100).round()}%', muted: true, size: 11),
    ],
  );

  void placeObject({bool single = false}) {
    final selected = path;
    final key =
        referenceKey('objects', selected) + (single ? '#$modelIndex' : '');
    final choices = [...?index.byType['biomes'], ...?index.byType['regions']];
    selectAsset('Place $key in a biome or region', choices, '', (owner) {
      var chance = '0.1',
          density = '1',
          underwater = false,
          mode = 'CENTER_HEIGHT';
      panel('Object placement', (w, h) {
        final probability = double.tryParse(chance);
        final count = int.tryParse(density);
        final valid =
            probability != null &&
            probability >= 0 &&
            probability <= 1 &&
            count != null &&
            count >= 1;
        return scroll(
          stack([
            heading(key),
            hint(owner),
            if (objectImage != null)
              Image.memory(objectImage!, alt: 'Placement preview', height: 145),
            TextInput(
              label: 'Chance per chunk',
              value: chance,
              size: ComponentSize.sm,
              onChanged: (v) => setState(() => chance = v),
            ),
            TextInput(
              label: 'Density per chunk',
              value: density,
              size: ComponentSize.sm,
              onChanged: (v) => setState(() => density = v),
            ),
            if (!valid)
              hint(
                'Use a chance from 0 to 1 and a positive whole number for density.',
              ),
            group('Placement mode'),
            bar([
              for (final name in [
                'CENTER_HEIGHT',
                'MIN_HEIGHT',
                'MAX_HEIGHT',
                'STILT',
                'CEILING_HANG',
              ])
                tool(
                  name,
                  () => setState(() => mode = name),
                  active: mode == name,
                ),
            ]),
            Checkbox(
              label: 'Underwater',
              value: underwater,
              onChanged: (v) => setState(() => underwater = v),
            ),
            bar([
              action(
                'Add placement',
                valid
                    ? () {
                        final root = pack.read(owner);
                        final list = root.putIfAbsent(
                          'objects',
                          () => <dynamic>[],
                        );
                        if (list is! List) {
                          setState(
                            () => message = 'This file uses a different placement format. Open its settings to inspect it.',
                          );
                          return;
                        }
                        list.add({
                          'place': [key],
                          'chance': probability,
                          'density': count,
                          'mode': mode,
                          if (underwater) 'underwater': true,
                        });
                        change(() => history!.edit(pack.write(owner, root)));
                        closePanel();
                        openResource(
                          owner,
                          trail: ['objects', list.length - 1],
                        );
                      }
                    : null,
                primary: true,
              ),
              action('Cancel', closePanel, quiet: true),
            ]),
          ], gap: 7),
          h,
        );
      });
    });
  }

  Widget objectPlacements() {
    final links = index.usedBy[path] ?? [];
    return stack([
      bar([
        action('Place object', () => placeObject(), primary: true),
        if (fileType == 'procedural' && models.isNotEmpty)
          action('Place #$modelIndex', () => placeObject(single: true)),
      ]),
      if (links.isNotEmpty) ...[
        group('Used by ${links.length}'),
        for (final link in links.take(8))
          rowItem(
            link.from,
            () => openResource(
              link.from,
              trail: link.trail
                  .take(math.max(0, link.trail.length - 1))
                  .toList(),
            ),
            leading: fileIcon(link.from),
            tip: link.trail.join(' / '),
          ),
        if (links.length > 8)
          tool(
            'All references',
            () => openResource(path, section: 'References'),
          ),
      ],
    ], gap: 3);
  }

  Widget materialCounts(Model model) {
    final blocks = model.materials.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final q = objectUI.materialQuery.toLowerCase();
    final matches = blocks.where((e) => e.key.toLowerCase().contains(q));
    return stack([
      group('${blocks.length} block states'),
      if (blocks.length > 8)
        searchBox(
          'Filter materials',
          objectUI.materialQuery,
          (s) => setState(() => objectUI.materialQuery = s),
        ),
      for (final e in matches.take(40))
        rowItem(
          'Highlight ${e.key}',
          () => setState(() {
            objectUI.material = objectUI.material == e.key ? '' : e.key;
            renderObject();
          }),
          leading: blockIcon(e.key, 30),
          text: normalizeBlock(e.key),
          active: objectUI.material == e.key,
          height: 34,
          tip: e.key,
          trailing: label('${e.value}', size: 11, muted: true),
        ),
      if (matches.length > 40)
        hint('Showing 40 of ${matches.length}. Filter by block or state.'),
      if (objectUI.material.isNotEmpty) ...[
        label(objectUI.material, mono: true, wrap: true, size: 11),
        bar([
          tool('Inspect block', () => inspectBlock(objectUI.material)),
          tool(
            'Clear highlight',
            () => setState(() {
              objectUI.material = '';
              renderObject();
            }),
          ),
        ]),
      ],
    ], gap: 2);
  }

  Widget fixedStrip(double w) {
    final list = toolFiles
        .where(
          (p) =>
              p.endsWith('.iob') &&
              p.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    if (list.length <= 1) return const SizedBox.shrink();
    final perPage = (w / 126).floor().clamp(2, 6);
    final pages = (list.length / perPage).ceil();
    final current = objectUI.page.clamp(0, pages - 1);
    return stack([
      bar([
        heading('Models'),
        tool(
          'Previous models',
          current == 0
              ? null
              : () => setState(() => objectUI.page = current - 1),
          icon: ArcaneIcon.chevronLeft,
        ),
        hint('${current + 1} / $pages'),
        tool(
          'Next models',
          current + 1 >= pages
              ? null
              : () => setState(() => objectUI.page = current + 1),
          icon: ArcaneIcon.chevronRight,
        ),
      ]),
      bar([
        for (final file in list.skip(current * perPage).take(perPage))
          SizedBox(
            width: 110,
            child: _Press(
              'View $file',
              () => selectToolFile(file),
              tip: file,
              height: 111,
              active: file == path,
              fill: true,
              child: stack([
                fixedThumb(file),
                label(loadKey(file).split('/').last, size: 11),
              ], gap: 2),
            ),
          ),
      ]),
    ], gap: 5);
  }

  Widget fixedThumb(String file) {
    try {
      return Image.memory(
        objectUI.icon(pack.files[file]!, widget.atlas),
        alt: file,
        height: 80,
        fillWidth: true,
      );
    } on FormatException {
      return const SizedBox(
        height: 80,
        child: Center(child: Text('Unreadable')),
      );
    }
  }

  Widget fixedView(double w, double h) {
    try {
      showFixedModel(path);
    } on FormatException catch (error) {
      return inset(
        stack([
          heading('Cannot preview $path'),
          hint(error.message),
          bar([action('Replace object', replaceObject)]),
        ]),
      );
    }
    final fixed = objectUI.fixed(pack.files[path]!);
    final model = models.first;
    final scene = inset(
      stack([
        previewToolbar([
          if (canSampleTools)
            action(
              'Render model',
              generating ? null : generateModels,
              primary: true,
            ),
          modelControls(),
        ]),
        Image.memory(
          objectImage!,
          alt: 'Object preview',
          fillWidth: true,
          height: math.max(174, math.min(530.0, h * .54)),
        ),
        playback(),
        if (viewError.isNotEmpty) hint(viewError),
        if (tab == 'Tool') fixedStrip(w > 650 ? w - 336 : w - 28),
      ], gap: 6),
    );
    final info = stack([
      heading(loadKey(path)),
      label(
        '${fixed.width} × ${fixed.height} × ${fixed.depth} blocks',
        muted: true,
      ),
      hint(
        '${model.voxels.length} visible blocks · ${fixed.tiles} tile records',
      ),
      bar([
        tool('Import .iob', () => newResource(type: 'objects')),
        tool('Replace object', replaceObject),
        tool(
          'Save file',
          () => run(() async {
            await host.save(path.split('/').last, pack.files[path]!);
          }),
        ),
      ]),
      objectPlacements(),
      rule(),
      materialCounts(model),
    ], gap: 7);
    return splitView(w, h, scene, info);
  }

  void replaceObject() => run(() async {
    final file = path;
    final next = await host.pick('iob');
    if (next == null || file != path) return;
    objectUI.fixed(next);
    change(() => history!.edit(pack.write(file, next)));
  });
}
