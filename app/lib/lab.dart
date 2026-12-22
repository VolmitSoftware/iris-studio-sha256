part of 'studio.dart';

class _ObjectState {
  final _objects = <Uint8List, FixedObject>{};
  final _icons = <Uint8List, Uint8List>{};
  String comparison = '', material = '', materialQuery = '';
  int page = 0;
  void clear() {
    comparison = material = materialQuery = '';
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
    modelIndex = 0;
    objectUI.material = '';
  }

  Widget objectViewport(Model model, double height, String name, String file,
      {int variant = 0, String? highlight}) {
    if (model.voxels.isEmpty) {
      return SizedBox(height: height, child: Center(child: hint('No visible blocks in this model.')));
    }
    return _TerrainView(
      key: ValueKey((file, name)),
      model: model,
      atlas: widget.atlas,
      highlight: highlight,
      height: height,
      example: false,
      caption: name,
      save: (bytes) => run(() => host.save(
          '${loadKey(file).split("/").last}-$variant.png', bytes)),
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
      },
    );
  }

  void placeObject({bool single = false}) {
    final selected = path;
    final key =
        referenceKey('objects', selected) + (single ? '#$modelIndex' : '');
    final choices = [...?index.byType['biomes'], ...?index.byType['regions']];
    selectAsset('Place $key in a biome or region', choices, '', (owner) {
      final model = models.isEmpty ? null : models[modelIndex];
      panel('Object placement', (w, h) => _ObjectTrial(
        this, owner, key, model, w, h, key: ValueKey((owner, key)),
      ));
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
        ]),
        objectViewport(model, math.max(174, h - (tab == 'Tool' ? 226 : 66)),
            'Object preview', path, highlight: objectUI.material.isEmpty ? null : objectUI.material),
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
