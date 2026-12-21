part of 'studio.dart';

class _View {
  final String group, name, icon, key;
  const _View(this.group, this.name, this.icon, this.key);
}

const _views = [
  _View('World', 'Biomes', 'biomes', '1'),
  _View('World', 'Regions', 'regions', '2'),
  _View('World', 'Height', 'height', '3'),
  _View('World', 'Rivers', 'rivers', '4'),
  _View('World', '3D world', 'world-3d', '5'),
  _View('World', 'Geography', 'regions', '9'),
  _View('Biome layers', 'Land biomes', 'land-biomes', '6'),
  _View('Biome layers', 'Sea biomes', 'sea-biomes', '7'),
  _View('Biome layers', 'Cave land', 'cave-biomes', '8'),
  _View('Blocks', 'Palettes', 'palettes', 'P'),
  _View('Blocks', 'Objects', 'objects', 'O'),
  _View('Blocks', 'Procedural', 'procedural', 'T'),
  _View('Blocks', 'Blocks and mods', 'palettes', 'U'),
  _View('Generators', 'Noise', 'noise', 'N'),
  _View('Generators', 'Image maps', 'image-maps', 'I'),
  _View('Generators', 'Hydrology', 'rivers', 'H'),
  _View('Generators', 'Entities and loot', 'objects', 'E'),
  _View('Inspect', 'Cave explorer', 'cave-biomes', 'F1'),
  _View('Inspect', 'Compare objects', 'objects', 'F2'),
  _View('Inspect', 'Object designer', 'procedural', 'D'),
  _View('Inspect', 'Jigsaw replay', 'objects', 'J'),
  _View('Inspect', 'Jigsaw connections', 'procedural', 'F4'),
  _View('Inspect', 'Pack references', 'regions', 'F5'),
  _View('Generation', 'Pregeneration', 'height', 'F9'),
  _View('Diagnostics', 'Object Load', 'profiler', 'F6'),
  _View('Diagnostics', 'Decorator Load', 'profiler', 'F7'),
  _View('Diagnostics', 'Layer Load', 'profiler', 'F8'),
];
const _tiles = mapLayers;

extension _World on _Studio {
  Widget sidebar(double w, double h) {
    final split = sideViews && tab == 'Tool' && h > 345;
    final bottom = split
        ? math.min(
            (h * .48).floorToDouble(),
            76.0 + 28 * math.max(3, toolFiles.length),
          )
        : 0.0;
    return stack([
      Row(
        spacing: 1,
        children: [
          tool(
            'Views',
            () => setState(() => sideViews = true),
            active: sideViews,
            tab: true,
          ),
          tool(
            'Pack',
            () => setState(() => sideViews = false),
            active: !sideViews,
            tab: true,
          ),
          const Spacer(),
          if (w >= 210)
            tool(
              'Dimension overview',
              () => navigate('Overview'),
              icon: ArcaneIcon.folderOpen,
            ),
          tool('New resource', () => newResource(), icon: ArcaneIcon.plus),
        ],
      ),
      rule(),
      if (sideViews)
        scroll(
          inset(
            stack([
              for (final (i, item) in _views.indexed) ...[
                if (i == 0 || _views[i - 1].group != item.group)
                  group(item.group),
                rowItem(
                  item.name,
                  () => showView(item.name),
                  leading: art(item.icon),
                  trailing: keycap(item.key),
                  active:
                      item.name == view &&
                      ['Maps', 'References', 'Tool'].contains(tab),
                ),
              ],
            ], gap: 0),
            x: 6,
            y: 4,
          ),
          h - 29 - bottom,
          id: 'views',
          name: 'Studio views',
        )
      else
        browser(w, h - 29),
      if (split) toolBrowser(w, bottom),
    ], gap: 0);
  }

  void showView(String name) {
    rememberEditor();
    if (name == 'Pack references') {
      setState(() {
        view = name;
        tab = 'References';
        sideViews = true;
        mobileMenu = false;
        referenceQuery = '';
      });
      return;
    }
    if (name == 'Views' && !_tiles.containsKey(view)) name = 'Biomes';
    setState(() {
      sideViews = true;
      mobileMenu = false;
      if (view != name) {
        highlighted = regionPreview = null;
        expandedRegions.clear();
      }
      view = name;
      tab = 'Maps';
      viewError = '';
      message = '';
      hover = '';
    });
    if (_tiles.containsKey(name)) {
      final cached = world;
      if (cached == null ||
          worldSeed != seed ||
          cached.exact != canRenderMaps ||
          !cached.request.matches(mapRequest(_tiles[name]!))) {
        renderMap();
      }
    } else if (name == '3D world' || name == 'Pregeneration') {
      if (generating) setState(cancelGeneration);
      if (name == '3D world' &&
          (host.hasEngine || previewLink != null) &&
          (chunk?.seed != '$seed' || chunk?.x != cx || chunk?.z != cz)) {
        generateChunk();
      }
    } else {
      if (generating) setState(cancelGeneration);
      openTool(name);
    }
  }

  void cancelGeneration() {
    _requestId++;
    tick?.cancel();
    tick = null;
    wheelTimer?.cancel();
    watch.stop();
    previewLink?.cancel();
    host.cancelPreview();
    fraction = null;
    activity = '';
  }

  Future<void> generateView<T>(
    Future<T> Function(Report) task,
    void Function(T) receive,
  ) async {
    if (generating) cancelGeneration();
    final id = ++_requestId;
    final source = pack;
    bool valid() => mounted && _requestId == id && history?.current == source;
    void report(String text, [double? value]) {
      if (!valid()) return;
      activity = text;
      fraction = value;
    }

    setState(() {
      viewError = '';
      watch
        ..reset()
        ..start();
      activity = 'Preparing preview';
      tick = Timer.periodic(
        const Duration(milliseconds: 350),
        (_) => refresh(),
      );
    });
    try {
      final value = await task(report);
      if (valid()) receive(value);
    } on PreviewCancelled {
      if (valid()) activity = '';
    } catch (error) {
      if (valid()) viewError = error.toString();
    } finally {
      if (valid()) {
        setState(() {
          watch.stop();
          tick?.cancel();
          tick = null;
          fraction = null;
          activity = '';
        });
      }
    }
  }

  bool get canSampleTools =>
      host.hasEngine || previewLink?.supportsTools == true;

  Future<T> renderTool<T>(
    PreviewTool<T> tool,
    Report report,
    Future<T> Function() local,
  ) {
    if (host.hasEngine) return local();
    report('Sampling with Iris on desktop');
    return previewLink!.sample(pack, tool);
  }

  bool get previewInHeader =>
      tab == 'Tool' &&
      const {
        'Noise',
        'Object designer',
        'Procedural',
        'Objects',
        'Cave explorer',
        'Jigsaw replay',
        'Image maps',
        'Hydrology',
      }.contains(view);

  Widget previewConnection({bool compact = false, bool maps = false}) {
    final icon = compact ? ArcaneIcon.link : null;
    if (host.hasEngine) {
      return tool(
        previewShare == null ? 'Share preview' : 'Preview link',
        busy
            ? null
            : () {
                if (previewShare == null) shareWorldPreview();
                panel(
                  'Desktop preview',
                  (w, h) => scroll(
                    stack([
                      if (busy && previewShare == null)
                        hint('Preparing preview…')
                      else
                        ...shareControls(),
                      if (message.isNotEmpty) hint(message),
                      bar([action('Done', closePanel)]),
                    ]),
                    h,
                  ),
                );
              },
        icon: icon,
        active: previewShare != null,
      );
    }
    if (previewLink == null) {
      return tool(
        'Pair desktop preview',
        busy ? null : pairPreview,
        icon: icon,
      );
    }
    final supported = maps ? canRenderMaps : canSampleTools;
    return tool(
      supported ? 'Desktop connected' : 'Update desktop',
      disconnectPreview,
      icon: icon,
      active: true,
      tip: supported
          ? 'End preview link'
          : 'End this link and update Studio desktop for tool previews.',
    );
  }

  Widget previewToolbar(
    List<Widget> controls, {
    bool available = true,
    bool maps = false,
  }) {
    return stack([
      bar([
        ...controls,
        if (available && !previewInHeader) previewConnection(maps: maps),
      ], gap: 3),
      rule(),
    ], gap: 5);
  }

  bool get canRenderMaps => host.hasEngine || previewLink?.supportsMaps == true;

  Future<WorldMap> sampleMap(MapRequest request, Report report) async {
    final source = pack, targetSeed = seed, link = previewLink;
    if (host.hasEngine) {
      return host.map(source, targetSeed, request, report: report);
    }
    if (link != null && link.supportsMaps) {
      report('Rendering $view on desktop');
      return link.map(source, targetSeed, request);
    }
    report('Drawing assignment sketch');
    await Future<void>.delayed(Duration.zero);
    return sketch(source, request, targetSeed);
  }

  MapRequest mapRequest(String type) {
    final width = winWidth - inspectorWidth(winWidth);
    final height = math.max(1.0, winHeight - 64);
    final size = math.max(height, width);
    return MapRequest(
      type,
      visibleWidth: width / size,
      visibleHeight: height / size,
      region: view == 'Regions' ? regionPreview : null,
      highlight: highlighted,
      x: mapX,
      z: mapZ,
      scale: mapScale,
      size: canRenderMaps ? 640 : 320,
      shading: shading,
      borders: borders,
      water: water,
      display: ['BIOME', 'REGION'].contains(type) ? display : 'PICKS',
    );
  }

  void renderMap() {
    final type = _tiles[view];
    if (type == null || history == null) return;
    final request = mapRequest(type);
    final targetSeed = seed;
    if (world?.request.layer != type ||
        world?.request.region != request.region ||
        worldSeed != seed) {
      world = null;
      hover = '';
    }
    // Keep the first frame useful while the desktop engine validates and
    // stages a large pack. The map labels distinguish the sketch from Iris.
    if (world == null && canRenderMaps) {
      try {
        world = sketch(
          pack,
          MapRequest(
            type,
            x: mapX,
            z: mapZ,
            size: 320,
            scale: mapScale * 2,
            visibleWidth: request.visibleWidth,
            visibleHeight: request.visibleHeight,
            region: request.region,
          ),
          seed,
        );
      } on Object {
        // Invalid input is diagnosed by the engine, which is authoritative.
      }
    }
    generateView<WorldMap>((report) => sampleMap(request, report), (map) {
      world = map;
      worldSeed = targetSeed;
      hover = '';
    });
  }

  void toggleOverlay(String key) {
    if (key == 'S') shading = !shading;
    if (key == 'B') borders = !borders;
    if (key == 'W') water = !water;
    renderMap();
  }

  void resetMap() {
    mapScale = 4;
    mapX = mapZ = 0;
    renderMap();
  }

  void zoom(double factor) {
    mapScale = (mapScale * factor).clamp(.25, 64.0);
    wheelTimer?.cancel();
    wheelTimer = Timer(const Duration(milliseconds: 170), () {
      if (mounted && history != null && tab == 'Maps') renderMap();
    });
  }

  void mapPosition() {
    numbers.clear();
    invalid.clear();
    panel(
      'Map position',
      (w, h) => scroll(
        stack([
          bar([
            number('World seed', seed, (v) => seed = v.toInt()),
            number(
              'Block X',
              mapX,
              (v) => mapX = v.toInt(),
              min: -30000000,
              max: 30000000,
            ),
            number(
              'Block Z',
              mapZ,
              (v) => mapZ = v.toInt(),
              min: -30000000,
              max: 30000000,
            ),
            number(
              'Blocks per pixel',
              mapScale,
              (v) => mapScale = v.toDouble(),
              decimal: true,
              min: .25,
              max: 64,
            ),
          ]),
          bar([
            if (canRenderMaps && ['Biomes', 'Regions'].contains(view))
              for (final choice in ['PICKS', 'NOISE', 'BOTH'])
                tool(
                  words(choice.toLowerCase()),
                  () => setState(() => display = choice),
                  active: choice == display,
                ),
            tool(
              'Shading',
              () => setState(() => shading = !shading),
              active: shading,
            ),
            tool(
              'Borders',
              () => setState(() => borders = !borders),
              active: borders,
            ),
            tool('Water', () => setState(() => water = !water), active: water),
            tool('Grid', () => setState(() => grid = !grid), active: grid),
          ]),
          bar([
            action(
              'Go to position',
              invalid.isEmpty
                  ? () {
                      closePanel();
                      renderMap();
                    }
                  : null,
              primary: true,
            ),
            action('Reset zoom', () {
              closePanel();
              resetMap();
            }),
            if (world != null)
              action(
                'Save map',
                () => run(() async {
                  await host.save('${pack.key}-$view.png', world!.image);
                }),
              ),
          ]),
          if (host.hasEngine)
            ...shareControls()
          else if (previewLink == null)
            bar([action('Pair desktop preview', busy ? null : pairPreview)])
          else
            bar([action('End preview link', disconnectPreview)]),
          hint(
            'Drag the map to pan. Use the wheel to zoom. Click a sample to edit its source file.',
          ),
        ]),
        h,
      ),
    );
  }

  Widget worldView(double totalWidth, double h) {
    if (!_tiles.containsKey(view)) return generation(totalWidth, h);
    final inspector = inspectorWidth(totalWidth);
    final w = totalWidth - inspector;
    final map = world;
    final left = showSide && !narrow ? panelWidth : 0.0;
    final side = math.max(w, h);
    final step = map == null ? 1.0 : map.request.size / side;
    MapSubject? at(double x, double y) => map?.at(
      ((x - w / 2) * step + map.request.size / 2).floor(),
      ((y - h / 2) * step + map.request.size / 2).floor(),
    );
    final width = w - left;
    return Stack(
      clipOverflow: true,
      children: [
        SizedBox(width: totalWidth, height: h),
        if (map != null)
          Positioned.fill(
            right: inspector,
            child: Surface(
              map.image,
              w,
              h,
              '$view map',
              pick: (x, y) {
                final pick = at(x, y);
                if (pick != null && pick.path.startsWith('water/')) {
                  highlight(pick.path);
                } else if (pick != null && pack.files.containsKey(pick.path)) {
                  openResource(pick.path);
                }
              },
              drag: (dx, dy) {
                mapX = (map.request.x - dx * step * map.request.scale)
                    .round()
                    .clamp(-30000000, 30000000);
                mapZ = (map.request.z - dy * step * map.request.scale)
                    .round()
                    .clamp(-30000000, 30000000);
                renderMap();
              },
              wheel: (v) {
                if (v != 0) zoom(v > 0 ? 1.35 : 1 / 1.35);
              },
              hover: (x, y) {
                final p = at(x, y);
                final pos =
                    '${p?.name ?? ""}   ${(map.request.x + (x - w / 2) * step * map.request.scale).floor()}, ${(map.request.z + (y - h / 2) * step * map.request.scale).floor()}';
                if (hover != pos) setState(() => hover = pos);
              },
            ).widget(),
          ),
        if (grid && map != null) ...gridLines(map, w, h, step),
        if (map == null || viewError.isNotEmpty)
          Positioned(
            left: left + 12,
            right: 12 + inspector,
            top: 0,
            bottom: 0,
            child: Center(
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: math.min(width - 40, 510),
                ),
                child: island(
                  inset(
                    stack([
                      Row(
                        spacing: 8,
                        children: [
                          art(
                            _views.firstWhere((v) => v.name == view).icon,
                            size: 24,
                          ),
                          heading(view),
                        ],
                      ),
                      if (generating) ...[
                        hint('$activity  ·  ${watch.elapsed.inSeconds}s'),
                        ProgressBar(
                          value: fraction ?? 0,
                          indeterminate: fraction == null,
                          height: 4,
                        ),
                        bar([
                          action('Cancel', () => setState(cancelGeneration)),
                          action(
                            'Open world settings',
                            () => openResource(pack.dimension),
                          ),
                        ]),
                      ] else ...[
                        if (viewError.isNotEmpty)
                          scroll(
                            label(viewError, wrap: true, selectable: true),
                            math.min(130, h * .35),
                          ),
                        bar([
                          action('Refresh', renderMap, primary: true),
                          action(
                            'Open world settings',
                            () => openResource(pack.dimension),
                          ),
                        ]),
                      ],
                    ]),
                    x: 14,
                    y: 12,
                  ),
                  border: true,
                ),
              ),
            ),
          ),
        if (map != null) ...[
          Positioned(
            left: left + 6,
            bottom: 6,
            child: island(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  tool('Zoom in', () => zoom(.5), icon: ArcaneIcon.plus),
                  tool('Zoom out', () => zoom(2), icon: ArcaneIcon.minus),
                  tool('Position', mapPosition),
                  if (width > 350)
                    tool('Legend', () {
                      if (inspector == 0 &&
                          (narrow || totalWidth - left < 610)) {
                        panel('Map legend', (w, h) => mapInspector(map, h));
                      } else {
                        setState(() => legend = !legend);
                      }
                    }, active: inspector > 0),
                  if (width > 450) tool('Refresh', renderMap),
                  if (width > 570)
                    label(
                      '   ${map.request.scale.toStringAsFixed(2)} blocks/px  ',
                      size: 11,
                      muted: true,
                    ),
                ],
              ),
            ),
          ),
          if (!map.exact || previewLink != null)
            Positioned(
              left: left + 6,
              top: 6,
              child: island(
                inset(
                  label(
                    map.exact
                        ? 'Iris · Desktop'
                        : canRenderMaps
                        ? (generating
                              ? 'Draft sketch  ·  Loading Iris…'
                              : 'Draft sketch')
                        : 'Assignment sketch  ·  offline',
                    size: 12,
                  ),
                  x: 5,
                  y: 3,
                ),
              ),
            ),
          if (inspector > 0)
            Positioned(
              right: 0,
              top: 0,
              width: inspector,
              height: h,
              child: mapInspector(map, h),
            ),
        ],
      ],
    );
  }

  Iterable<Widget> gridLines(
    WorldMap map,
    double w,
    double h,
    double step,
  ) sync* {
    final scale = map.request.scale * step;
    final distance = scale < .55
        ? 16
        : scale > 12
        ? 2048
        : 512;
    final spacing = distance / scale;
    for (
      double x = (w / 2 - map.request.x / scale) % spacing;
      x < w;
      x += spacing
    ) {
      yield Positioned(
        left: x,
        top: 0,
        bottom: 0,
        width: 1,
        child: Container(color: const Color(0x55474747)),
      );
    }
    for (
      double y = (h / 2 - map.request.z / scale) % spacing;
      y < h;
      y += spacing
    ) {
      yield Positioned(
        top: y,
        left: 0,
        right: 0,
        height: 1,
        child: Container(color: const Color(0x55474747)),
      );
    }
  }

  void disconnectPreview() {
    final remote = previewLink != null;
    if (remote && generating) cancelGeneration();
    setState(stopSharing);
    if (remote && tab == 'Maps' && _tiles.containsKey(view)) renderMap();
  }

  void shareWorldPreview() => run(() async {
    final source = pack;
    final share = await host.sharePreview(source, () {
      if (!mounted || history?.current != source) return;
      setState(() {
        if (previewShare?.connected != true && previewShare?.code == '') {
          previewShare = null;
        }
      });
    });
    if (!mounted || history?.current != source) {
      share.stop();
      return;
    }
    previewShare = share;
  });

  void pairPreview() {
    String code = '', problem = '';
    final source = pack;
    panel(
      'Pair desktop preview',
      (w, h) => scroll(
        stack([
          hint(
            'Open the same project ZIP in Studio desktop. Choose Share preview in a preview toolbar, Position or 3D world. Paste the one-use code here.',
          ),
          hint(
            'The browser sends the project fingerprint, resource keys, seeds, coordinates and preview options to this computer. Editing either project ends the link.',
          ),
          TextInput(
            label: 'Preview code',
            value: code,
            type: TextInputType.password,
            disabled: busy,
            onChanged: (s) => setState(() {
              code = s;
              problem = '';
            }),
          ),
          if (problem.isNotEmpty) label(problem, wrap: true),
          bar([
            action(
              'Connect preview',
              busy || code.trim().isEmpty
                  ? null
                  : () => run(() async {
                      final panel = dialog;
                      try {
                        final link = await PreviewLink.connect(
                          code,
                          source,
                          host.direct,
                          download: host.regionDownload,
                        );
                        if (!mounted ||
                            history?.current != source ||
                            panel != dialog) {
                          await link.close();
                          return;
                        }
                        previewLink = link;
                        previewExpiry = Timer(
                          link.expires.difference(DateTime.now()),
                          disconnectPreview,
                        );
                        world = null;
                        waterUI.map = null;
                        closePanel();
                        if (tab != 'Maps') return;
                        if (_tiles.containsKey(view)) {
                          renderMap();
                        } else if (view == '3D world') {
                          generateChunk();
                        }
                      } on FormatException catch (e) {
                        problem = e.message;
                      }
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }

  void generateChunk({bool batch = false}) {
    if (invalid.isNotEmpty || history == null) return;
    final source = pack, x = cx, z = cz, s = seed;
    final link = previewLink;
    final radius = batch ? batchRadius : 0;
    final count = (2 * radius + 1) * (2 * radius + 1);
    generateView<Chunk>(
      (report) async {
        if (link != null) {
          report('Generating on desktop');
          return link.generate(source, s, x, z);
        }
        var done = 0;
        Chunk? center;
        for (int i = -radius; i <= radius; i++) {
          for (int j = -radius; j <= radius; j++) {
            final c = await host.generate(
              source,
              s,
              x + i,
              z + j,
              report: (text, [value]) {
                report(
                  batch ? '$done / $count  ·  $text' : text,
                  batch ? done / count : value,
                );
              },
            );
            if (i == 0 && j == 0) center = c;
            done++;
          }
        }
        return center!;
      },
      (result) {
        regionMode = false;
        chunk = result;
        picture = null;
        if (batch) {
          message =
              'Generated $count isolated chunks in ${watch.elapsed.inSeconds}s. Showing the center.';
        }
      },
    );
  }

  List<Widget> shareControls() {
    final share = previewShare;
    return [
      if (share == null)
        bar([
          action('Share preview', busy ? null : shareWorldPreview),
          hint(
            'Let a browser on this computer sample maps, terrain and resources in this revision.',
          ),
        ]),
      if (share != null) ...[
        if (share.connected)
          hint('Browser connected. Editing this project ends sharing.')
        else ...[
          hint(
            'Copy this one-use code into Pair desktop preview in the browser on this computer. Expires in 10 minutes.',
          ),
          label(share.code, mono: true, selectable: true, wrap: true),
        ],
        bar([action('Stop sharing', disconnectPreview)]),
      ],
    ];
  }

  Widget generation(double width, double height) {
    final batch = view == 'Pregeneration';
    final current = regionMode && !batch ? null : chunk;
    final ui = stack([
      bar([heading(view), hint('${pack.key}   /   isolated preview')]),
      if (host.hasEngine && !batch) ...shareControls(),
      if (!host.hasEngine && (previewLink == null || batch)) ...[
        hint(
          batch ? 'Use Studio desktop for batch generation.' : 'Pair the same project on this computer to generate chunks and regions with Iris.',
        ),
        if (!batch)
          bar([
            action(
              'Pair desktop preview',
              busy ? null : pairPreview,
              primary: true,
            ),
          ]),
        bar([
          action('Export dimension ZIP', () => navigate('Export dimension')),
          action('View biome sketch', () => showView('Biomes')),
        ]),
      ] else ...[
        bar([
          if (previewLink != null) hint('Desktop connected'),
          number('World seed', seed, (v) => seed = v.toInt()),
          number(
            'Chunk X',
            cx,
            (v) => cx = v.toInt(),
            min: -1875000,
            max: 1875000,
          ),
          number(
            'Chunk Z',
            cz,
            (v) => cz = v.toInt(),
            min: -1875000,
            max: 1875000,
          ),
          if (batch)
            number(
              'Radius in chunks',
              batchRadius,
              (v) => batchRadius = v.toInt(),
              min: 0,
            ),
        ]),
        bar([
          if (generating)
            action('Cancel', () => setState(cancelGeneration))
          else
            action(
              batch
                  ? 'Generate ${math.pow(batchRadius * 2 + 1, 2).toInt()} chunks'
                  : 'Generate chunk',
              invalid.isEmpty ? () => generateChunk(batch: batch) : null,
              primary: true,
            ),
          if ((host.hasEngine || previewLink?.supportsRegions == true) &&
              !batch &&
              !generating)
            action(
              'Generate region 32 × 32',
              invalid.isEmpty ? generateArea : null,
            ),
          if (!batch && generatedArea != null && chunk != null)
            tool(
              regionMode ? 'Show chunk' : 'Show region',
              () => setState(() => regionMode = !regionMode),
            ),
          if (generating) hint('$activity   ${watch.elapsed.inSeconds}s'),
        ]),
        if (generating)
          ProgressBar(
            value: fraction ?? 0,
            indeterminate: fraction == null,
            height: 4,
          ),
        if (viewError.isNotEmpty)
          label(viewError, wrap: true, selectable: true),
        if (regionMode && generatedArea != null && !batch)
          regionalView(
            generatedArea!.$1,
            math.max(250.0, height - 260),
            generatedArea!.$2,
            pack.key,
          )
        else if (current != null) ...[
          chunkView(current, math.max(250.0, height - 320), pack.key),
          heading(
            'Chunk ${current.x}, ${current.z}  ·  Seed ${current.seed}  ·  ${current.height} levels  ·  ${current.palette.length} blocks',
          ),
          bar([
            for (final key in current.palette)
              _Press(
                key,
                () => inspectBlock(key),
                height: 32,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    blockIcon(key, 26),
                    label(
                      key.split('[').first.replaceFirst('minecraft:', ''),
                      size: 12,
                    ),
                  ],
                ),
              ),
          ]),
        ] else ...[
          if (world != null)
            Image.memory(
              world!.image,
              alt: 'Last map',
              height: math.max(180.0, height - 244),
              fillWidth: true,
            ),
          hint(
            batch
                ? 'Iris generates a square around the chosen chunk. The temporary world is discarded when you close or edit the draft.'
                : 'Iris copies this draft into a temporary world and generates the selected chunk. You can continue editing while the engine loads.',
          ),
        ],
      ],
    ]);
    return inset(scroll(inset(ui, x: 16, y: 14), height, id: view), x: 0, y: 0);
  }
}
