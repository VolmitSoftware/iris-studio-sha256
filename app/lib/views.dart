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
  _View('Generation', 'Iris checks', 'world-3d', ''),
  _View('Diagnostics', 'Object Load', 'profiler', 'F6'),
  _View('Diagnostics', 'Decorator Load', 'profiler', 'F7'),
  _View('Diagnostics', 'Layer Load', 'profiler', 'F8'),
];
const _tiles = mapLayers;
const _mapMargin = 1.35;

extension _World on _Studio {
  void switchWorkspace(bool views) {
    if (views == sideViews) return;
    final keepMenu = narrow && mobileMenu;
    if (views) {
      final previous = lastToolFile;
      showView(view);
      if (tab == 'Tool' && previous != null && previous != path &&
          toolFiles.contains(previous)) {
        selectToolFile(previous);
      }
    } else {
      final recent = recentEditors.where(pack.files.containsKey).lastOrNull;
      returnToEditor(recent ?? pack.dimension);
    }
    if (keepMenu) setState(() => mobileMenu = true);
  }

  Widget sidebar(double w, double h) {
    Widget mode(String name, bool views) {
      final selected = sideViews == views;
      return Expanded(
        child: _Press(
          name,
          () => switchWorkspace(views),
          height: _editorHeader,
          fill: true,
          tab: true,
          active: selected,
          padding: 0,
          child: Center(child: label(name, bold: selected, muted: !selected)),
        ),
      );
    }
    return stack([
      Container(
        color: paint.editor,
        child: Row(children: [
          mode('Views', true),
          Container(width: 1, height: _editorHeader, color: paint.border),
          mode('Pack', false),
        ]),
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
                  trailing: item.key.isEmpty ? null : keycap(item.key),
                  active:
                      item.name == view &&
                      ['Maps', 'References', 'Tool'].contains(tab),
                ),
              ],
            ], gap: 0),
            x: 6,
            y: 4,
          ),
          h - _editorRow,
          id: 'views',
          name: 'Studio views',
        )
      else
        browser(w, h - _editorRow),
    ], gap: 0);
  }

  void showView(String name, {bool followRivers = true}) {
    if(name=='3D world' && windows.containsKey(_worldWindow)) dock(_worldWindow);
    if (followRivers && view == 'Rivers' &&
        (name == '3D world' || name == 'Cave explorer') &&
        world?.request.layer == 'RIVER') {
      if (name == 'Cave explorer') {
        if (windows.containsKey(_caveWindow)) dock(_caveWindow);
        caveUI.region = true;
      }
      final (x,z) = world!.regionAt(measured?.box);
      targetMapRegion(x,z);
    }
    rememberEditor();
    if (name == 'Pack references') {
      setState(() {
        view = name;
        tab = 'References';
        mobileMenu = false;
        referenceQuery = '';
      });
      return;
    }
    if (name == 'Views' && !_tiles.containsKey(view)) name = 'Biomes';
    setState(() {
      mobileMenu = false;
      if (view != name) {
        measured=null;
        highlighted = regionPreview = null;
        expandedRegions.clear();
      }
      if (name == 'Rivers' && (view == '3D world' ||
          view == 'Cave explorer' && caveUI.region ||
          mapX == 0 && mapZ == 0 && mapScale == 4 && view != 'Hydrology')) {
        centerRivers();
      }
      view = name;
      tab = 'Maps';
      viewError = '';
      message = '';
      hover = '';
    });
    if (_tiles.containsKey(name)) {
      final cached = world;
      final newWater = pendingWaterMap;
      if (newWater || cached == null ||
          !cached.complete ||
          worldSeed != seed ||
          cached.exact != canRenderMaps ||
          !cached.request.matches(mapRequest(_tiles[name]!))) {
        renderMap(force: newWater);
      }
    } else if (name == '3D world' || name == 'Pregeneration' || name == 'Iris checks') {
      if (generating) setState(cancelGeneration);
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

  bool get _waterView => view == 'Rivers' || view == 'Hydrology';
  double get _maxMapScale => _waterView ? 16 : 64;
  bool get _nativeMap => host.hasEngine && (useBundledMaps || _waterView);
  bool get canRenderMaps => _nativeMap || previewLink?.supportsMaps == true;

  Future<WorldMap> sampleMap(MapRequest request, Report report) async {
    final source = pack, targetSeed = seed, link = previewLink;
    if (_nativeMap) {
      return host.map(source, targetSeed, request, report: report);
    }
    if (link != null && link.supportsMaps) {
      report('Rendering $view on desktop');
      return link.map(source, targetSeed, request);
    }
    report('Drawing assignment sketch');
    final revision = _requestId;
    await Future<void>.delayed(Duration.zero);
    if (usesTerrainGrid(source, request)) {
      return estimateTerrainMap(source,targetSeed,request,
          ()=>mounted && revision==_requestId && history?.current==source,
          noise:noiseAtlas, pools:explorer?.poolsFor(source,targetSeed));
    }
    return host.localMap(source,targetSeed,request) ?? sketch(source, request, targetSeed);
  }

  MapRequest mapRequest(String type) {
    final side = showSide && !narrow ? panelWidth : 0.0;
    final width = math.max(1.0,winWidth - inspectorWidth(winWidth) - side);
    final height = math.max(1.0, winHeight - 64);
    final size = math.max(height, width)*_mapMargin;
    return MapRequest(
      type,
      visibleWidth: type == 'RIVER' ? 1 : width / size,
      visibleHeight: type == 'RIVER' ? 1 : height / size,
      region: view == 'Regions' ? regionPreview : null,
      highlight: highlighted,
      x: mapX,
      z: mapZ,
      scale: mapScale.clamp(.25, _maxMapScale),
      size: type == 'RIVER' ? 512 : canRenderMaps ? 640 : 448,
      shading: shading,
      borders: borders,
      water: water,
      display: ['BIOME', 'REGION'].contains(type) ? display : 'PICKS',
    );
  }

  bool get pendingWaterMap {
    final terrain = explorer;
    return tab == 'Maps' && history != null &&
        (view == 'Rivers' || view == 'Biomes' && water && display == 'PICKS' &&
            (terrain?.exact != true || _nativeMap)) &&
        terrain != null && terrain.waterChanged &&
        terrain.input?.pack == pack && terrain.input?.seed == seed;
  }

  void renderMap({bool force=false}) {
    final type = _tiles[view];
    if (type == null || history == null) return;
    if (pendingWaterMap) {
      explorer!.waterChanged = false;
      // Drop every highlighted copy, including the other water-bearing
      // layer. A late region can finish while its surface map is visible.
      for (final cache in mapCache.values) {
        cache.removeWhere((frame) => frame.request.layer == 'RIVER' ||
            frame.request.layer == 'BIOME' && frame.request.water);
      }
      force = true;
    }
    mapScale = mapScale.clamp(.25, _maxMapScale);
    final request = mapRequest(type);
    final previous=world?.request;
    if(previous==null || previous.x!=request.x || previous.z!=request.z ||
        previous.scale!=request.scale || previous.size!=request.size ||
        previous.layer!=request.layer || previous.region!=request.region) {
      measured=null;
    }
    final targetSeed = seed;
    final key=(pack,seed,canRenderMaps);
    final cache=mapCache[key]??<WorldMap>[];
    final hit=cache.where((v)=>v.request.matches(request)).firstOrNull;
    void show(WorldMap map) {
      world=map;
      worldSeed=targetSeed;
      if(measured!=null) measured=map.measure(measured!.box);
      hover='';
      if (map.complete) host.mapReady(map);
    }
    if(hit!=null && !force && previewLink==null) {
      if(generating) cancelGeneration();
      setState(()=>show(hit));
      return;
    }
    if (world?.request.layer != type ||
        world?.request.region != request.region ||
        worldSeed != seed) {
      world = null;
      hover = '';
    }
    // Keep the first frame useful while the desktop engine validates and
    // stages a large pack. The map labels distinguish the sketch from Iris.
    if (world == null && canRenderMaps && type != 'RIVER') {
      try {
        world = sketch(
          pack,
          MapRequest(
            type,
            x: mapX,
            z: mapZ,
            size: 320,
            scale: mapScale * 2,
            shading:shading,borders:borders,water:water,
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
    generateView<WorldMap>((report) async {
      final id = _requestId;
      final source = pack;
      return followWater(
        sample: () => sampleMap(request, report),
        active: () => mounted && _requestId == id && history?.current == source,
        progressive: _nativeMap,
        partial: (frame) => setState(() => show(frame)),
      );
    }, (map) {
      if(previewLink==null && map.complete){
        mapCache.clear();
        cache.remove(hit);
        cache.add(map);
        if(cache.length>8) cache.removeAt(0);
        mapCache[key]=cache;
      }
      show(map);
    });
  }

  List<Widget> mapOverlays({bool immediate = true}) {
    Widget toggle(String key, String name, IconData icon, bool active, String tip) =>
        tool(name, () => toggleOverlay(key, immediate: immediate),
          icon: icon, active: active, tip: '$name ($key) · $tip');
    return [
      toggle('G', 'Grid', ArcaneIcon.hash, grid, 'Show block coordinates at the current scale'),
      toggle('S', 'Shading', ArcaneIcon.contrastIcon, shading, 'Light slopes from the northwest. Flat ground stays unchanged.'),
      toggle('B', 'Borders', ArcaneIcon.squareDashed, borders, 'Outline boundaries between regions'),
      if (view == 'Biomes')
        toggle('W', 'Water', ArcaneIcon.waves, water, 'Show water over biome colors'),
    ];
  }

  void toggleOverlay(String key, {bool immediate = true}) {
    if (key == 'G') {
      setState(() => grid = !grid);
      return;
    }
    setState(() {
    if (key == 'S') shading = !shading;
    if (key == 'B') borders = !borders;
    if (key == 'W') water = !water;
    });
    if (immediate) renderMap();
  }

  void centerRivers() {
    mapX = (cx - cx % 32) * 16 + 256;
    mapZ = (cz - cz % 32) * 16 + 256;
    mapScale = 1;
    highlighted = null;
    measured = null;
  }

  void targetMapRegion(int x,int z) {
    cx = x * 32;
    cz = z * 32;
    numbers.remove('Region X');
    numbers.remove('Region Z');
    explorer?.terrainSlice = null;
  }

  void inspectRiverRegion(WorldMap map, MapBounds? bounds) {
    final (x,z) = map.regionAt(bounds);
    openMapRegion(x,z);
  }

  void openMapRegion(int x, int z) {
    targetMapRegion(x,z);
    closePanel();
    showView('3D world', followRivers: false);
  }

  void resetMap() {
    mapScale = 4;
    mapX = mapZ = 0;
    if (view == 'Rivers') centerRivers();
    renderMap();
  }

  void zoom(double factor) {
    mapScale = (mapScale * factor).clamp(.25, _maxMapScale);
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
              max: _maxMapScale,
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
            ...mapOverlays(immediate: false),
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
            if (world?.complete == true && !generating)
              action(
                'Save map',
                () => run(() async {
                  await host.save('${pack.key}-$view.png', mapPixels(world!));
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
            'Drag to measure an area. Right-click to clear. Middle-drag or use arrows to pan. Scroll to zoom.',
          ),
        ]),
        h,
      ),
    );
  }

  Widget worldView(double totalWidth, double h) {
    if (view == '3D world') {
      return scroll(regionExplorer(totalWidth,h),h,id:'world-region');
    }
    if (!_tiles.containsKey(view)) return generation(totalWidth, h);
    final inspector = inspectorWidth(totalWidth);
    final w = totalWidth - inspector;
    final map = world;
    final left = showSide && !narrow ? panelWidth : 0.0;
    final width = math.max(1.0,w - left);
    final measuredNow = measured;
    // At one block per pixel, Rivers shows every column of the same MCA
    // region as the world viewer. The legend measures that full square.
    final river = view == 'Rivers';
    final mapWidth = river ? math.min(width,h) : width;
    final mapHeight = river ? mapWidth : h;
    return Stack(
      clipOverflow: true,
      children: [
        SizedBox(width: totalWidth, height: h),
        if (map != null)
          Positioned(left:left+(width-mapWidth)/2,top:(h-mapHeight)/2,width:mapWidth,height:mapHeight,
            child:_FieldView(mapPixels(map),'$view map',mapWidth,mapHeight,(
              x:map.request.x,z:map.request.z,span:map.request.scale*map.request.size),
              (area){
                mapX=area.x;
                mapZ=area.z;
                mapScale=(area.span/map.request.size).clamp(.25,_maxMapScale);
                renderMap();
              },
              size:map.request.size,grid:grid,overscan:river ? 1 : _mapMargin,
              minSpan:map.request.size*.25,maxSpan:map.request.size*_maxMapScale,
              select:(box){
                setState((){
                  measured=box==null ? null : map.measure(box);
                  if(box!=null) legend=true;
                });
                if(box!=null && inspectorWidth(totalWidth)==0){
                  panel('Selection',(_,height)=>mapInspector(map,height));
                }
              },
              selection:measuredNow?.box,
              pick:(point) {
                final pick=map.at(point.x.floor(),point.z.floor());
                if(pick!=null && pick.path.startsWith('water/')){
                  highlight(pick.path);
                } else if(pick!=null && pack.files.containsKey(pick.path)){
                  openResource(pick.path);
                }
              },
              hover:(point){
                if(hoverFrame?.isActive==true) return;
                hoverFrame=Timer(const Duration(milliseconds:64),(){});
                final r=map.request;
                final i=point.x.floor(),j=point.z.floor();
                final x=(r.x+(point.x-r.size/2)*r.scale).floor();
                final z=(r.z+(point.z-r.size/2)*r.scale).floor();
                final y= i<r.size && j<r.size && map.heights!=null ? map.heights![j*r.size+i] : null;
                final pos='${map.describe(i,j)}   X $x   Z $z${y==null ? "" : "   Y $y"}';
                if(hover!=pos) setState(()=>hover=pos);
              },
            ),
          ),
        if (map == null && generating && river)
          Positioned(left:left,top:0,width:width,height:h,
            child:Center(child:stack([
              _RegionLoader(activity,100),
              Center(child:tool('Cancel', () => setState(cancelGeneration))),
            ])))
        else if (map == null || viewError.isNotEmpty)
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
                  tool('Position', mapPosition, icon: ArcaneIcon.crosshair,tip:'Map position and seed'),
                  if (width > 350)
                    tool('Legend', () {
                      if (inspector == 0 &&
                          (narrow || totalWidth - left < 610)) {
                        panel('Map legend', (w, h) => mapInspector(map, h));
                      } else {
                        setState(() => legend = !legend);
                      }
                    }, active: inspector > 0,icon:ArcaneIcon.panelRight),
                  if (totalWidth<940 && width>450) tool('Refresh', () => renderMap(force:true),icon:ArcaneIcon.refreshCw),
                  if (!_waterView && host.hasEngine && width>390) tool('Use bundled Iris',(){
                    useBundledMaps=!useBundledMaps;
                    mapScale*=useBundledMaps ? 448/640 : 640/448;
                    mapScale=mapScale.clamp(.25,64.0);
                    renderMap();
                  },active:useBundledMaps,icon:ArcaneIcon.cpu,
                    tip:'Use bundled Iris for local map samples. No server required.'),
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
          if (!map.exact || previewLink != null || river && !map.complete)
            Positioned(
              left: left + 6,
              top: 6,
              child: island(
                inset(
                  label(
                    river && !map.complete
                        ? (generating ? 'Planning water…' : 'Partial coverage')
                        : map.exact
                        ? 'Iris · Desktop'
                        : canRenderMaps
                        ? (generating
                              ? 'Draft sketch  ·  Loading Iris…'
                              : 'Draft sketch')
                        : 'Local sketch',
                    size: 12,
                  ),
                  x: 5,
                  y: 3,
                ),
              ),
            ),
          if (inspector > 0) ...[
            Positioned(right:inspector-6,top:0,width:6,height:h,
              child:paneDivider('Legend',inspector,h,240,totalWidth-left-350)),
            Positioned(
              right: 0,
              top: 0,
              width: inspector-6,
              height: h,
              child: mapInspector(map, h),
            ),
          ],
        ],
      ],
    );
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
            'Open the same project ZIP in Studio desktop. Choose Share preview in a preview toolbar, Position or Iris checks. Paste the one-use code here.',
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
                        waterUI.link = null;
                        closePanel();
                        if (tab != 'Maps') return;
                        if (_tiles.containsKey(view)) {
                          renderMap();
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
