part of 'studio.dart';

/// The settled cube from Iris Studio's LoadingAnimation, in the active accent.
class _RegionLoader extends StatelessWidget {
  final String status;
  final double height;
  final bool failed;
  const _RegionLoader(this.status, this.height, {this.failed = false});
  static final _icons = <int, Uint8List>{};
  static Uint8List cube(int color) => _icons.putIfAbsent(color, () {
    final image = im.Image(width: 112, height: 128, numChannels: 4);
    for (int j = 0; j < 128; j++) {
      for (int i = 0; i < 112; i++) {
        final x = (i + .5 - 56) / 55.4256, y = (j + .5 - 64) / 32;
        if (x.abs() > 1 || y.abs() > 2 - x.abs()) continue;
        final light = y <= -x.abs()
            ? 1.0
            : x > 0
            ? .78
            : .6;
        int channel(int shift) => (((color >> shift) & 255) * light).round();
        image.setPixelRgba(i, j, channel(16), channel(8), channel(0), 255);
      }
    }
    return im.encodePng(image);
  });
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 10,
        children: [
          if (height >= 64)
            if (failed)
              ArcaneIcon.triangleAlert(size: IconSize.sm)
            else
              Image.memory(
                cube(StudioColors(context.isDark).palette.accent),
                width: 28,
                height: 32,
                alt: 'Iris',
              ),
          Tooltip(message: status, child: label(status, muted: true, size: 12)),
        ],
      ),
    ),
  );
}

extension _Regions on _Studio {
  Widget _cavityLegend(RegionVolume area, {bool fluidsOnly = false}) => !area.hasOpenings
    ? hint(fluidsOnly
        ? 'No enclosed water or lava in the loaded terrain.'
        : 'No enclosed air or fluid in the loaded terrain.')
    : bar([
        for (final cell in [if (!fluidsOnly) CaveCell.open, CaveCell.water, CaveCell.lava])
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [swatch(cell.rgb), label(cell.title, size: 11)],
          ),
      ]);

  Widget regionExplorer(double width, double height, {bool caves = false}) {
    final session = explorer ??= LiveRegion(host, refresh, noise: noiseAtlas);
    session.follow(pack, seed, cx, cz, link: previewLink);
    final input = session.input!;
    final x = input.x ~/ 32, z = input.z ~/ 32;
    final area = caves ? session.area?.cavities : session.area;
    final name = caves ? _caveWindow : _worldWindow;
    final extraRows = width < 420
        ? 2
        : width < 820
        ? 1
        : 0;
    final viewportHeight = math.max(
      100.0,
      height - 138 - extraRows * 36 - (caves ? 26 : 0),
    );
    void move(int rx, int rz) => setState(() {
      cx = rx.clamp(-58594, 58593) * 32;
      cz = rz.clamp(-58594, 58593) * 32;
      numbers.remove('Region X');
      numbers.remove('Region Z');
    });
    Widget coordinate(
      String name,
      int value,
      void Function(int) write, {
      bool world = false,
    }) => SizedBox(
      width: world ? 176 : 112,
      child: inspectorField(
        name,
        value,
        (v) => write(v as int),
        title: world ? 'Seed' : name.split(' ').last,
        width: world ? 34 : 14,
        min: world ? null : -58594,
        max: world ? null : 58593,
      ),
    );
    return inset(
      stack([
        bar([
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: label('MCA region', bold: true),
          ),
          coordinate('Region X', x, (v) => move(v, z)),
          coordinate('Region Z', z, (v) => move(x, v)),
          coordinate(
            'World seed',
            seed,
            (v) => setState(() {
              seed = v;
              numbers.remove('World seed');
            }),
            world: true,
          ),
          tool('West region', () => move(x - 1, z), icon: ArcaneIcon.arrowLeft),
          tool('North region', () => move(x, z - 1), icon: ArcaneIcon.arrowUp),
          tool(
            'South region',
            () => move(x, z + 1),
            icon: ArcaneIcon.arrowDown,
          ),
          tool(
            'East region',
            () => move(x + 1, z),
            icon: ArcaneIcon.arrowRight,
          ),
          tool('Rivers in this region', () => showView('Rivers'),
              icon: ArcaneIcon.waves),
          tool(
            'Refresh region',
            () => setState(
              () => session.follow(
                pack,
                seed,
                cx,
                cz,
                link: previewLink,
                force: true,
              ),
            ),
            icon: ArcaneIcon.refreshCw,
          ),
          if (host.canDetachRegion) detachTool(name, region: name),
          if (width >= 520) previewConnection(compact: true),
          if (width >= 520)
            tool(
              'Live region',
              toggleLive,
              active: live != null,
              icon: ArcaneIcon.panelRight,
              tip: live == null
                  ? 'Keep a live region beside the editor'
                  : 'Close live region',
            ),
        ], gap: 4),
        rule(),
        if (area != null)
          _TerrainView(
            key: ValueKey((name, caves)),
            area: area,
            live: session,
            atlas: widget.atlas,
            height: viewportHeight,
            caption: '',
            example: false,
            save: (bytes) => run(() async {
              await host.save(
                'r.${area.regionX}.${area.regionZ}${caves ? "-caves" : ""}.png',
                bytes,
              );
            }),
          )
        else
          _RegionLoader(
            session.error ?? session.status,
            viewportHeight + 40,
            failed: session.error != null,
          ),
        if (caves && area != null) _cavityLegend(area),
        Tooltip(
          message: session.error ?? session.status,
          child: label(
            'r.$x.$z   ·   512 × 512 blocks${area == null ? "" : "   ·   ${session.error ?? session.status}"}',
            size: 12,
            muted: true,
          ),
        ),
      ], gap: 8),
    );
  }

  void selectTemplate(Foundation type) {
    templateIndex = type.index;
    galleryRegion = -2;
    galleryBiome = 0;
    gallery.select(0);
    wholeSample = true;
    if (widget.samples != null) unawaited(loadRegion(type));
  }

  Future<void> loadRegion(Foundation type) async {
    final request = ++regionRequest;
    regionError = '';
    if (galleryArea?.$1 == type) return;
    try {
      final bytes = await host.sampleRegion(type.name);
      if (!mounted || request != regionRequest) return;
      final area = RegionVolume.read(bytes);
      if (area.chunks != 32) {
        throw const FormatException('Expected an MCA region');
      }
      setState(() => galleryArea = (type, area));
    } catch (_) {
      if (mounted && request == regionRequest) {
        setState(() => regionError = 'Region unavailable. Showing a chunk.');
      }
    }
  }

  void generateArea() {
    final x = cx, z = cz, source = pack, worldSeed = seed;
    generateView<RegionVolume>(
      (report) async {
        final link = previewLink;
        final raw = link == null
            ? await host.generateRegion(source, worldSeed, x, z, report: report)
            : await link.generateRegion(source, worldSeed, x, z, report);
        final area = RegionVolume.read(raw);
        if (area.chunks != 32 || !area.containsChunk(x, z)) {
          throw const FormatException('Different region returned by Iris');
        }
        return area;
      },
      (area) {
        generatedArea = (area, worldSeed);
        regionMode = true;
      },
    );
  }

  Widget regionalView(
    RegionVolume area,
    double height,
    int worldSeed,
    String name, {
    int? level,
    bool example = false,
  }) => _TerrainView(
    area: area,
    atlas: widget.atlas,
    height: height,
    initial: level,
    example: example,
    caption:
        'Generated by Iris   /   Seed $worldSeed   /   Region ${area.regionX}, ${area.regionZ}   /   512 × 512 blocks',
    save: (bytes) => run(() async {
      await host.save('$name-r.${area.regionX}.${area.regionZ}.png', bytes);
    }),
  );

  Widget chunkView(
    Chunk scene,
    double height,
    String name, {
    int? level,
    bool example = false,
  }) => _TerrainView(
    chunk: scene,
    atlas: widget.atlas,
    height: height,
    initial: level,
    example: example,
    caption: example
        ? 'Generated by Iris   /   Seed ${scene.seed}   /   Chunk ${scene.x}, ${scene.z}'
        : '',
    save: (bytes) => run(() async {
      await host.save('$name-${scene.x}-${scene.z}.png', bytes);
    }),
  );
}

class _TerrainView extends StatefulWidget {
  final Widget? dock;
  final Model? model;
  final bool minimal;
  final String? highlight;
  final LiveRegion? live;
  final bool sideView;
  final SliceCamera? savedCamera;
  final void Function(SliceCamera)? saveCamera;
  final RegionVolume? area;
  final Chunk? chunk;
  final Atlas atlas;
  final double height;
  final String caption;
  final int? initial;
  final bool example;
  final void Function(Uint8List) save;
  final void Function(Pixels)? capture;

  const _TerrainView({
    super.key,
    this.model,
    this.minimal = false,
    this.highlight,
    this.live,
    this.sideView = false,
    this.savedCamera,
    this.saveCamera,
    this.dock,
    this.area,
    this.chunk,
    required this.atlas,
    required this.height,
    required this.caption,
    this.initial,
    required this.example,
    required this.save,
    this.capture,
  }) : assert(model != null || (area == null) != (chunk == null));
  @override
  State<_TerrainView> createState() => _TerrainState();
}

class _TerrainState extends State<_TerrainView> {
  RegionOrbit? orbit;
  RegionWalk? walking;
  bool placing = false;
  String? walkError;
  void enterWalk([double? u, double? v]) {
    final scene = orbit!;
    final prior = scene.anchor;
    OrbitAnchor? hit;
    if (u != null && v != null) {
      scene.grab(u * scene.width, v * scene.height, math.max(1.0, zoom));
      hit = scene.anchor;
      scene.anchor = prior;
      if (identical(hit, prior)) {
        setState(() => walkError = 'Click a visible block');
        return;
      }
    }
    final player = RegionWalk(scene);
    if (!player.spawn(hit: hit)) {
      setState(() => walkError = 'No floor here · Pick another block');
      return;
    }
    stop();
    setState(() {
      walking = player;
      placing = false;
      walkError = null;
    });
  }

  void exitWalk() {
    walking = null;
    camera = null;
    zoom = 1;
    fit++;
    refreshFrame();
  }

  RegionRenderer? region;
  late Pixels frame, base;
  Timer? pending, settle, focusTimer;
  TerrainPatch? patch;
  int focusId = 0;
  ({double w, double h, double dx, double dy, double ratio})? camera;
  int? plane;
  late SliceBox limits = region?.area.limits ?? widget.chunk!.limits;
  late SliceBox bounds = limits.withCut('Y', widget.initial);
  final _bottomHandles = <String>{};
  bool get lower => !section && _bottomHandles.contains(axis);
  set lower(bool value) {
    if (value) {
      _bottomHandles.add(axis);
    } else {
      _bottomHandles.remove(axis);
    }
  }

  int fit = 0;
  double zoom = 1;
  String? input;
  String axis = 'Y';
  bool section = false;
  bool get caves => widget.area?.diagnosticColors != null;
  int get floor => limits.along(axis).$1;
  int get top => limits.along(axis).$2;
  SliceRange get range => bounds.along(axis);
  int get level => section
      ? plane!
      : lower
      ? range.$1
      : range.$2;
  double pointerOffset = 0;
  (String, SliceRange, double)? shifting;
  bool get clipped => bounds != limits;

  void chooseAxis(String direction) {
    if (axis == direction) return;
    axis = direction;
    input = null;
    if (section) {
      plane = sectionStart;
      refreshFrame();
    } else {
      remember();
      setState(() {});
    }
  }

  void surface() {
    if (section) {
      plane = sectionStart;
    } else {
      _bottomHandles.clear();
      bounds = limits;
      orbit?.anchor = null;
      orbit?.pivot = null;
    }
    lower = false;
    input = null;
    refreshFrame();
  }

  void fitSelection() {
    orbit?.anchor = null;
    orbit?.pivot = clipped ? bounds : null;
    zoom = 1;
    camera = null;
    fit++;
    refreshFrame();
  }

  void remember() {
    final live = widget.live;
    if (region == null || live == null && widget.saveCamera == null) return;
    final saved = SliceCamera(
      yaw: orbit?.yaw ?? 0.0,
      pitch: orbit?.pitch ?? 0.0,
      bounds: bounds,
      limits: limits,
      pivot: orbit?.pivot,
      anchor: orbit?.anchor,
      axis: axis,
      section: section,
      level: plane,
      x: region!.area.x,
      z: region!.area.z,
    );
    widget.saveCamera?.call(saved);
    if (live == null) return;
    if (widget.sideView) {
      live.sideCamera = saved;
    } else if (caves) {
      live.caveSlice = saved;
    } else {
      live.terrainSlice = saved;
    }
  }

  @override
  void initState() {
    super.initState();
    reset();
  }

  @override
  void didUpdateWidget(_TerrainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.area != oldWidget.area ||
        widget.model != oldWidget.model ||
        widget.chunk != oldWidget.chunk ||
        widget.atlas != oldWidget.atlas) {
      reset(
        hold:
            widget.model != null ||
            caves ||
            widget.live != null && widget.live == oldWidget.live,
      );
    } else if (widget.initial != oldWidget.initial && widget.initial != null) {
      if (!section) bounds = bounds.withCut('Y', widget.initial);
      refreshFrame();
    } else if (widget.highlight != oldWidget.highlight) {
      orbit?.highlight = widget.highlight;
      stop();
      draw(false);
    }
  }

  void reset({bool hold = false}) {
    stop();
    final model = widget.model;
    final area = model != null
        ? RegionVolume.model(model)
        : widget.area ?? RegionVolume.chunk(widget.chunk!);
    if (hold &&
        region != null &&
        (region!.area.x != area.x || region!.area.z != area.z)) {
      hold = false;
    }
    if (!hold) {
      walking = null;
      placing = false;
      walkError = null;
    }
    region = area.renderer(widget.atlas);
    final next = area.limits;
    final saved =
        widget.savedCamera ??
        (widget.sideView
            ? widget.live?.sideCamera
            : caves
            ? widget.live?.caveSlice
            : widget.live?.terrainSlice);
    SliceBox? pivot;
    if (hold) {
      bounds = bounds.adapt(limits, next);
      pivot = orbit?.pivot?.adapt(limits, next);
    } else {
      zoom = 1;
      camera = null;
      axis = 'Y';
      _bottomHandles.clear();
      section = false;
      plane = null;
      bounds = next.withCut('Y', widget.initial);
      if (saved != null && saved.x == area.x && saved.z == area.z) {
        axis = saved.axis;
        section = saved.section;
        plane = saved.level;
        bounds = saved.bounds.adapt(saved.limits, next);
        pivot = saved.pivot?.adapt(saved.limits, next);
      }
    }
    limits = next;
    if (section) plane = (plane ?? sectionStart).clamp(floor, top);
    input = null;
    final scene = RegionOrbit(region!)
      ..highlight = widget.highlight
      ..pivot = pivot;
    if (hold && orbit != null) {
      scene.anchor = orbit!.anchor;
      scene.yaw = orbit!.yaw;
      scene.pitch = orbit!.pitch;
    } else if (saved != null) {
      if (saved.x == area.x && saved.z == area.z) scene.anchor = saved.anchor;
      scene.yaw = saved.yaw;
      scene.pitch = saved.pitch;
    }
    orbit = scene;
    scene.bounds = bounds;
    if (walking case final previous?) {
      final player = RegionWalk(scene);
      if (player.resume(previous)) walking = player;
    }
    if (walking == null) draw(false);
  }

  void stopFocus() {
    focusTimer?.cancel();
    focusId++;
    patch = null;
  }

  void viewport(
    double w,
    double h,
    double scale,
    double dx,
    double dy,
    double ratio,
  ) {
    if (!mounted) return;
    zoom = scale;
    camera = (w: w, h: h, dx: dx, dy: dy, ratio: ratio);
    focus();
  }

  void focus() {
    final view = camera;
    focusTimer?.cancel();
    final request = ++focusId;
    if (section ||
        view == null ||
        orbit == null ||
        walking != null ||
        settle?.isActive == true ||
        pending != null) {
      return;
    }
    RegionCrop? bounds(bool pad) => RegionCrop.visible(
      base.width,
      base.height,
      view.w,
      view.h,
      zoom,
      view.dx,
      view.dy,
      view.ratio,
      pad: pad,
      modelScale: 1,
    );
    final visible = bounds(false);
    if (visible == null || patch?.bounds.contains(visible) == true) return;
    final crop = bounds(true)!;
    focusTimer = Timer(const Duration(milliseconds: 105), () async {
      bool active() => mounted && focusId == request;
      final pixels = await orbit!.refine(null, crop, active);
      if (!active() || pixels == null) return;
      setState(() => patch = (bounds: crop, pixels: pixels));
    });
  }

  void stop() {
    stopFocus();
    pending?.cancel();
    pending = null;
    settle?.cancel();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  int get sectionStart =>
      axis == 'Y' ? region!.area.busiestLayer : (floor + top) ~/ 2;

  void showSection(bool flat) {
    if (section == flat) return;
    section = flat;
    camera = null;
    zoom = 1;
    lower = false;
    if (section) plane = sectionStart;
    refreshFrame();
  }

  void draw(bool dragging) {
    remember();
    if (section) {
      base = frame = region!.section(axis, level, bounds: bounds);
      if (!dragging) widget.capture?.call(frame);
      return;
    }
    final scene = orbit!;
    scene.bounds = bounds;
    if (widget.chunk case final sample?
        when scene.pivot == null ||
            !clipped ||
            bounds.x == limits.x && bounds.z == limits.z) {
      final peak =
          List.generate(
            256,
            (i) => sample.surface(i, bounds.y.$2),
          ).reduce(math.max) +
          sample.minY;
      scene.pivot = limits.withRange('Y', (peak - 23, peak + 3));
    }
    base = frame = scene.render(moving: dragging);
    if (dragging && zoom >= 3 && camera != null) {
      final c = camera!;
      patch = scene.movingDetail(c.w, c.h, zoom, c.dx, c.dy);
    }
    if (!dragging) widget.capture?.call(frame);
    if (!dragging) focus();
  }

  void refreshFrame() {
    stop();
    setState(() => draw(false));
  }

  Future<void> saveVisible() async {
    if (pending != null || settle?.isActive == true) refreshFrame();
    final view = camera, scene = orbit, image = frame, save = widget.save;
    if (!section && scene != null && view != null && zoom > 1) {
      final crop = RegionCrop.visible(
        image.width, image.height, view.w, view.h, zoom, view.dx, view.dy,
        view.ratio, pad: false, modelScale: 0,
      );
      if (crop != null) {
        // Freeze this camera so a drag during export cannot change a strip
        // halfway through rendering. The region and texture cache stay shared.
        final snapshot = RegionOrbit(scene.region)
          ..yaw = scene.yaw
          ..pitch = scene.pitch
          ..bounds = scene.bounds
          ..pivot = scene.pivot
          ..anchor = scene.anchor
          ..highlight = scene.highlight;
        final pixels = await snapshot.refine(null, crop, () => mounted);
        if (!mounted) return;
        if (pixels != null) {
          save(pixels.png());
          return;
        }
      }
    }
    save(image.png());
  }

  void scrub(double y, {bool typed = false}) {
    if (!typed) input = null;
    final value = y.round().clamp(
      section || lower ? floor : range.$1,
      section || !lower ? top : range.$2,
    );
    if (level == value) return;
    if (section) {
      plane = value;
    } else {
      bounds = bounds.withRange(
        axis,
        lower ? (value, range.$2) : (range.$1, value),
      );
    }
    scheduleSlice();
  }

  void scheduleSlice() {
    stopFocus();
    pending ??= Timer(const Duration(milliseconds: 12), () {
      pending = null;
      setState(() => draw(true));
    });
    settle?.cancel();
    settle = Timer(const Duration(milliseconds: 95), refreshFrame);
  }

  @override
  Widget build(BuildContext context) {
    if (walking case final player?) {
      return LayoutBuilder(
        builder: (_, size) => _WalkView(
          player,
          size.maxWidth,
          widget.height,
          exitWalk,
          (frame) => widget.save(frame.png()),
          widget.dock,
        ),
      );
    }
    final y = level;
    final typed = int.tryParse(input ?? "");
    final example = widget.example;
    final large = widget.chunk == null;
    final bars = widget.height >= 96;
    final canvasHeight = widget.height - (bars ? 28 : 0);
    final paint = StudioColors(context.isDark);
    final terrain = TerrainFrame(
      frame,
      canvasHeight,
      widget.model != null || widget.minimal
          ? widget.caption
          : caves
          ? 'Cave region at $axis $y'
          : large
          ? 'Iris region at $axis $y'
          : 'Iris chunk at $axis $y',
      (
        widget.live ?? (caves ? widget.caption : widget.area ?? widget.chunk),
        fit,
        section ? axis : null,
      ),
      (scale) {
        if (zoom == scale) return;
        zoom = scale;
      },
      widthUnits: section ? base.width : orbit?.width ?? base.width,
      heightUnits: section ? base.height : orbit?.height ?? base.height,
      model: orbit != null,
      orbit: orbit == null || section
          ? null
          : (dx, dy) {
              orbit!.turn(dx, dy, zoom: zoom);
              stopFocus();
              pending ??= Timer(const Duration(milliseconds: 12), () {
                pending = null;
                setState(() => draw(true));
              });
              settle?.cancel();
              settle = Timer(const Duration(milliseconds: 110), refreshFrame);
            },
      viewport: !section ? viewport : null,
      grab: section ? null : orbit?.grab,
      pick: placing ? (u, v) => enterWalk(u, v) : null,
      patch: patch,
    );
    Widget side(String a) => SizedBox(
      width: barWidth(a),
      height: canvasHeight,
      child: stack([
        SizedBox(
          height: 20,
          child: Center(
            child: label(
              a,
              mono: true,
              size: 11,
              bold: true,
              color: bounds.along(a) != limits.along(a)
                  ? paint.link
                  : paint.muted,
            ),
          ),
        ),
        axisBar(a, barWidth(a), canvasHeight - 20, paint),
      ], gap: 0),
    );
    final canvas = stack([
      Row(
        spacing: 3,
        children: [
          if (bars && !section) side('Z'),
          Expanded(
            child: Stack(
              children: [
                terrain.widget(),
                if (placing || walkError != null)
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 6,
                    child: Center(
                      child: Container(
                        color: paint.inset,
                        child: inset(
                          label(
                            walkError ?? 'Click a starting block',
                            size: 11,
                          ),
                          x: 8,
                          y: 4,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (bars) side(section ? axis : 'Y'),
        ],
      ),
      if (bars)
        SizedBox(
          height: 26,
          child: Row(
            spacing: 2,
            children: [
              if (section) ...[
                for (final a in directions)
                  tool(
                    a,
                    () => chooseAxis(a),
                    active: axis == a,
                    height: 24,
                    padding: 6,
                    tip: 'Section across $a',
                  ),
                const Spacer(),
              ] else ...[
                SizedBox(
                  width: barWidth('Z'),
                  child: Center(
                    child: label(
                      'X',
                      size: 11,
                      mono: true,
                      bold: true,
                      color: bounds.x != limits.x ? paint.link : paint.muted,
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, size) => size.maxWidth < 80
                        ? const SizedBox.shrink()
                        : axisBar('X', size.maxWidth, 24, paint),
                  ),
                ),
                if (orbit != null && !caves && widget.model == null &&
                    widget.live?.ready != false) ...[
                  tool(
                    'Walk around',
                    () => enterWalk(),
                    height: 24,
                    padding: 4,
                    icon: ArcaneIcon.footprints,
                    tip: 'Walk from the center · WASD to move · Drag to look',
                  ),
                  tool(
                    'Pick starting block',
                    () => setState(() {
                      placing = !placing;
                      walkError = null;
                    }),
                    active: placing,
                    height: 24,
                    padding: 4,
                    icon: ArcaneIcon.mousePointer,
                    tip: 'Click a block to start walking there',
                  ),
                ],
                if (orbit != null)
                  tool(
                    'Frame selection',
                    fitSelection,
                    icon: ArcaneIcon.focus,
                    height: 24,
                    padding: 4,
                    tip:
                        'Center and fit ${bounds.x.length} × ${bounds.y.length} × ${bounds.z.length} blocks',
                  ),
              ],
              if (widget.minimal && caves)
                tool(
                  section ? '3D' : 'Section',
                  () => showSection(!section),
                  icon: section ? ArcaneIcon.box : ArcaneIcon.scan,
                  tip: section ? 'Return to 3D' : 'Inspect a one-block section',
                  height: 24,
                  padding: 4,
                ),
              tool(
                caves ? 'All' : 'Surface',
                surface,
                icon: ArcaneIcon.rotateCcw,
                height: 24,
                padding: 4,
                tip: section ? 'Reset section' : 'Clear all three cuts',
              ),
              if (widget.model != null && !widget.minimal) ...[
                tool(
                  'Fit object',
                  () {
                    orbit!.reset();
                    fitSelection();
                  },
                  icon: ArcaneIcon.maximize,
                  height: 24,
                  padding: 4,
                ),
                tool(
                  'Save model image',
                  () {
                    if (settle?.isActive == true) refreshFrame();
                    widget.save(frame.png());
                  },
                  icon: ArcaneIcon.download,
                  height: 24,
                  padding: 4,
                ),
              ],
            ],
          ),
        ),
    ], gap: 2);
    if (widget.minimal || widget.model != null) return canvas;
    final detached = widget.dock != null;
    final controls = Row(
      spacing: 6,
      children: [
        if (detached)
          Expanded(
            child: Tooltip(
              message: widget.caption,
              child: label(widget.caption, bold: true, size: 12),
            ),
          ),
        tool(
          'Fit view',
          () {
            zoom = 1;
            stopFocus();
            camera = null;
            if (orbit != null) {
              orbit!.reset();
              orbit!.pivot = clipped ? bounds : null;
              refreshFrame();
            }
            setState(() => fit++);
          },
          icon: ArcaneIcon.maximize,
          tip:
              'Fit view · Scroll to zoom · Left drag to pan${section ? "" : " · Right drag to rotate"}',
        ),
        if (caves) ...[
          for (final flat in [false, true])
            tool(
              flat ? 'Section' : '3D',
              () => showSection(flat),
              active: section == flat,
              padding: 5,
            ),
        ],
        if (!detached) const Spacer(),
        if (!detached && !caves) label('$axis $y', mono: true, size: 11),
        if (!section && clipped && !detached)
          Flexible(
            child: label(
              '${bounds.x.length} × ${bounds.y.length} × ${bounds.z.length}',
              mono: true,
              size: 11,
              muted: true,
            ),
          ),
        tool(
          example
              ? 'Save sample PNG'
              : large
              ? 'Save region PNG'
              : 'Save screenshot',
          widget.live?.ready == false ? null : saveVisible,
          icon: ArcaneIcon.download,
        ),
        ?widget.dock,
      ],
    );
    if (detached) {
      return stack([
        Container(
          height: 34,
          color: StudioColors(context.isDark).panel,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: controls,
        ),
        Container(height: 1, color: StudioColors(context.isDark).divider),
        canvas,
      ], gap: 0);
    }
    return stack([
      canvas,
      SizedBox(height: 32, child: controls),
      if (!example && widget.live == null)
        SizedBox(
          width: 174,
          child: TextInput(
            label: 'Slice at $axis',
            value: input ?? '$y',
            error:
                input != null && (typed == null || typed < floor || typed > top)
                ? 'Enter $floor to $top'
                : null,
            onChanged: (text) {
              final n = int.tryParse(text);
              setState(() => input = text);
              if (n != null && n >= floor && n <= top) {
                scrub(n.toDouble(), typed: true);
              }
            },
          ),
        ),
      if (widget.caption.isNotEmpty)
        hint(
          '${widget.caption}${widget.initial != null && level == widget.initial ? "   /   Roof cut away" : ""}',
        ),
    ], gap: 8);
  }

  static const directions = ['X', 'Y', 'Z'];
  double barWidth(String a) {
    final (min, max) = limits.along(a);
    return math.max(31, 8 + math.max('$min'.length, '$max'.length) * 6.4);
  }

  Widget axisBar(String a, double width, double rail, StudioColors paint) {
    final (min, max) = limits.along(a);
    final (low, high) = section ? (level, level) : bounds.along(a);
    final bottom = !section && _bottomHandles.contains(a);
    final horizontal = a == 'X' && !section;
    final extent = horizontal ? width : rail;
    final margin = horizontal
        ? math.min(width * .24, barWidth(a) / 2 + 2)
        : 12.0;
    final spacing = (extent - 2 * margin) / math.max(1, max - min);
    final stride = math.max(1, (5 / spacing).ceil());
    double at(int layer) => margin + (max - layer) * spacing;
    final upper = at(high), under = at(low);
    // Leave a visible blue grip even when both handles point at one block.
    final gap = horizontal ? math.min(extent / 2, margin * 2 + 6) : 23.0;
    final close = !section && under - upper < gap;
    final above = close
        ? ((upper + under - gap) / 2).clamp(gap / 2, extent - gap * 1.5)
        : upper;
    final below = close ? above + gap : under;
    void activate(bool end) {
      if (axis == a && lower == end) return;
      setState(() {
        axis = a;
        lower = end;
        input = null;
      });
    }

    void select(int layer) {
      activate(_bottomHandles.contains(a));
      scrub(layer.toDouble());
    }

    void move(double x, double dy) => select(
      (max - ((horizontal ? width - x : dy) - pointerOffset - margin) / spacing)
          .round()
          .clamp(min, max),
    );
    void start(double x, double y) {
      final dy = horizontal ? width - x : y;
      final onHandle =
          (dy - above).abs() <= gap / 2 || (dy - below).abs() <= gap / 2;
      final end =
          !section &&
          (onHandle ? (dy - below).abs() < (dy - above).abs() : bottom);
      activate(end);
      pointerOffset = onHandle ? dy - (end ? under : upper) : 0;
      if (!onHandle) move(x, y);
    }

    void shift(double x, double y, bool begin) {
      final position = horizontal ? width - x : y;
      if (begin) {
        shifting = null;
        if (position < above - gap / 2 || position > below + gap / 2) return;
        activate(bottom);
        shifting = (a, (low, high), position);
        return;
      }
      final drag = shifting;
      if (drag == null || drag.$1 != a) return;
      final original = drag.$2;
      final delta = ((drag.$3 - position) / spacing).round().clamp(
        min - original.$1,
        max - original.$2,
      );
      final next = original.shift(delta);
      if (bounds.along(a) == next) return;
      input = null;
      bounds = bounds.withRange(a, next);
      scheduleSlice();
    }

    final name = caves
        ? 'Cave region slice'
        : widget.model != null
        ? 'Object layer'
        : widget.example
        ? 'Sample slice'
        : widget.chunk != null
        ? 'Chunk slice'
        : 'Region slice';
    final middle = (width / 2).floorToDouble();
    return Tooltip(
      message: section
          ? '$a section $level'
          : '$a · $low to $high · ${high == low ? "1 block" : "${high - low + 1} blocks"} · Middle-drag to move both ends · Space switches ends · ${horizontal ? "← →" : "↑ ↓"} move one · Shift moves eight',
      child: SizedBox(
        width: width,
        height: rail,
        child: Stack(
          children: [
            if (horizontal) ...[
              Positioned(
                left: margin,
                right: margin,
                top: 12,
                height: 1,
                child: Container(color: paint.border),
              ),
              for (int layer = min; layer <= max; layer += stride)
                Positioned(
                  right: at(layer),
                  top: layer % (stride * 5) == 0 ? 6 : 9,
                  height: layer % (stride * 5) == 0 ? 13 : 7,
                  width: 1,
                  child: Container(color: paint.border),
                ),
              Positioned(
                right: above,
                top: 10,
                width: math.max(1, below - above),
                height: 4,
                child: Container(color: paint.link),
              ),
              for (final end in [false, true])
                Positioned(
                  right: (end ? below : above) - margin + 1,
                  top: 3,
                  width: margin * 2 - 2,
                  height: 18,
                  child: Container(
                    decoration: BoxDecoration(
                      color: axis == a && bottom == end
                          ? paint.selected
                          : paint.inset,
                      borderRadius: Radius.xs,
                    ),
                    child: Center(
                      child: label(
                        '${end ? low : high}',
                        mono: true,
                        size: 10,
                        color: bottom == end ? paint.link : null,
                      ),
                    ),
                  ),
                ),
            ] else ...[
              Positioned(
                left: middle,
                top: 12,
                bottom: 12,
                width: 1,
                child: Container(color: paint.border),
              ),
              for (int layer = min; layer <= max; layer += stride)
                Positioned(
                  left: middle - (layer % (stride * 5) == 0 ? 6 : 3),
                  top: at(layer),
                  height: 1,
                  width: layer % (stride * 5) == 0 ? 13 : 7,
                  child: Container(color: paint.border),
                ),
              Positioned(
                left: middle - 2,
                top: above,
                height: math.max(1, below - above),
                width: 4,
                child: Container(color: paint.link),
              ),
              for (final end in [false, if (!section) true]) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  top: (end ? below : above) - 8,
                  height: 16,
                  child: Container(
                    decoration: BoxDecoration(
                      color: axis == a && bottom == end
                          ? paint.selected
                          : paint.inset,
                      borderRadius: Radius.xs,
                    ),
                    child: Center(
                      child: label('${end ? low : high}', mono: true, size: 10),
                    ),
                  ),
                ),
                Positioned(
                  left: 3,
                  right: 3,
                  top: close
                      ? (end ? below + 7 : above - 8)
                      : (end ? under + 7 : upper - 8),
                  height: 1,
                  child: Container(
                    color: bottom == end ? paint.link : paint.muted,
                  ),
                ),
              ],
            ],
            Positioned.fill(
              child: Surface(
                null,
                width,
                rail,
                a == 'Y' || section ? name : '$a range',
                horizontalLayers: horizontal,
                shiftRange: section ? null : shift,
                layers: (
                  min: min,
                  max: max,
                  value: bottom ? low : high,
                  set: select,
                  description: section
                      ? '$a section $level'
                      : '$a ${bottom ? "minimum" : "maximum"} ${bottom ? low : high}, range $low to $high',
                  swap: section ? null : () => activate(!bottom),
                ),
                pick: start,
                dragStart: start,
                dragUpdate: move,
              ).widget(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Each wizard or hydrology preview owns one Iris session. The surface plan
/// feeds generation, which in turn records underground pools for Rivers.
class _DraftTerrain {
  final bool retain;
  _DraftTerrain({this.retain = false});
  LiveRegion? region;
  Object? _owner;
  void Function()? _listener;
  Timer? _cleanup;

  LiveRegion attach(_Studio app, Object owner, [void Function()? notify]) {
    _cleanup?.cancel();
    _owner = owner;
    _listener = notify;
    return region ??= LiveRegion(
      app.host.createBiomeWorker(), () => _listener?.call(), noise: app.noiseAtlas,
    );
  }

  void detach(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _listener = null;
    if (retain && region?.ready == true) return;
    // A pane can attach in a new window after its original view unmounts.
    _cleanup = Timer(const Duration(milliseconds: 250), release);
  }

  void release() {
    _cleanup?.cancel();
    _owner = null;
    _listener = null;
    region?.dispose();
    region = null;
  }
}

class _DraftWorld extends StatefulWidget {
  final _Studio app;
  final String caption;
  final Pack pack;
  final int seed, rx, rz;
  final int? cut;
  final double height;
  final _WaterState? water;
  final bool cavities;
  final bool detached;
  const _DraftWorld(
    this.app,
    this.pack,
    this.seed,
    this.rx,
    this.rz,
    this.cut, {
    this.water,
    this.cavities = false,
    this.caption = 'Review region',
    this.height = 355,
    this.detached = false,
    super.key,
  });
  @override
  State<_DraftWorld> createState() => _DraftWorldState();
}

class _DraftWorldState extends State<_DraftWorld> {
  late final LiveRegion region;
  late final session = widget.water?.terrain ?? widget.app.wizardUI.terrain;

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    region = session.attach(widget.app, this, refresh);
  }

  @override
  void dispose() {
    session.detach(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    void follow({bool force = false}) => region.follow(
      widget.pack,
      widget.seed,
      widget.rx * 32,
      widget.rz * 32,
      force: force,
    );
    follow();
    final water = widget.water;
    final fluidsOnly = widget.cavities && water?.fluidsOnly == true;
    final area = fluidsOnly
        ? region.area?.caveFluids
        : widget.cavities ? region.area?.cavities : region.area;
    final cameraKey = widget.cavities ? 'Region caves' : '3D';
    final name = water == null ? widget.caption
        : widget.cavities ? 'Hydrology caves' : 'Hydrology terrain';
    final location = 'Region ${widget.rx}, ${widget.rz}   ·   512 × 512 blocks   ·   Seed ${widget.seed}';
    return stack([
      if (area == null)
        _RegionLoader(
          region.error ?? region.status,
          widget.height,
          failed: region.error != null,
        )
      else ...[
        _TerrainView(
          key: ValueKey(widget.cavities),
          area: area,
          live: region,
          atlas: app.widget.atlas,
          height: widget.height,
          caption: name,
          savedCamera: water?.cameras[cameraKey],
          saveCamera: water == null ? null : (value) => water.cameras[cameraKey] = value,
          capture: water == null ? null : (frame) {
            if (region.ready && region.error == null) water.frame = frame;
          },
          example: false,
          minimal: true,
          initial: widget.cut,
          save: (bytes) => app.run(() async {
            await app.host.save(water?.imageName ?? 'review.png', bytes);
          }),
        ),
        if (widget.cavities && !widget.detached)
          app._cavityLegend(area, fluidsOnly: fluidsOnly),
        if (!widget.detached || region.error != null) hint(region.error ?? region.status),
      ],
      if (region.error != null)
        action('Retry region', () => setState(() => follow(force: true))),
      if (!widget.detached) hint(location),
    ], gap: 6);
  }
}
