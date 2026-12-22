part of 'studio.dart';

/// Draft maps run independently of the main map and any other previews.
/// Keep the previous image and its transform together until its replacement
/// arrives. A selection belongs to the frame that was measured.
class _DraftField extends StatefulWidget {
  final _Studio app;
  final Pack pack;
  final int seed;
  final double height;
  final _WaterState? editor;
  final PreviewLink? link;
  final MapRequest request;
  final int revision;
  final _PlacementState? placement;
  const _DraftField(
    this.app,
    this.pack,
    this.seed,
    this.height,
    this.request, {
    this.editor,
    this.placement,
    this.link,
    this.revision = 0,
    super.key,
  });
  @override
  State<_DraftField> createState() => _DraftFieldState();
}

class _DraftFieldState extends State<_DraftField> {
  MapWorker? worker;
  _DraftTerrain? shared;

  void bindWorker() {
    final app = widget.app;
    if (widget.request.layer == 'RIVER') {
      final session = widget.editor?.terrain ?? app.wizardUI.terrain;
      final current = session.region;
      // Stop unfinished chunk generation before issuing a map request.
      // A completed matching region can answer with its recorded pools.
      if (current != null &&
          current.input != null &&
          (!current.ready ||
              current.input?.pack != widget.pack ||
              current.input?.seed != widget.seed)) {
        session.release();
      }
      final host = session.attach(app, this).host;
      if (!app.host.hasEngine) {
        shared = session;
        return;
      }
      if (host is MapWorker) {
        shared = session;
        worker = host as MapWorker;
        return;
      }
      session.detach(this);
    }
    worker = app.host.createMapWorker();
  }

  void unbindWorker() {
    if (shared case final session?) {
      session.detach(this);
      shared = null;
    } else {
      worker?.cancel();
    }
    worker = null;
  }

  Timer? timer;
  int version = 0;
  String status = '', point = '';
  WorldMap? map;
  MapStats? measurement;
  String? error;
  bool pending = false;
  bool? showMaterials;
  StartChunk? selected;
  Uint8List? markers;
  String get title => switch (widget.request.layer) {
    'HEIGHT' => 'Height map',
    'REGION' => 'Region map',
    'BIOME_LAND' => 'Land biome map',
    'BIOME_SEA' => 'Sea biome map',
    'BIOME' => 'Biome map',
    _ => 'Water map',
  };
  String get retry => widget.placement != null
      ? 'Retry placement preview'
      : widget.request.layer == 'RIVER'
      ? 'Retry water preview'
      : 'Retry map preview';

  @override
  void initState() {
    super.initState();
    bindWorker();
    queue();
  }

  @override
  void didUpdateWidget(_DraftField old) {
    super.didUpdateWidget(old);
    if (widget.placement == null &&
        (widget.editor == null
            ? widget.app.wizardUI.selection == null
            : widget.editor!.measuredRegion == null)) {
      measurement = null;
    }
    if (old.request.layer != widget.request.layer ||
        shared != null &&
            (old.pack != widget.pack || old.seed != widget.seed)) {
      unbindWorker();
      bindWorker();
      pending = false;
    }
    if (old.request.layer != widget.request.layer ||
        old.request.structure != widget.request.structure) {
      map = null;
      measurement = null;
      point = '';
    }
    if (old.pack != widget.pack ||
        old.seed != widget.seed ||
        old.link != widget.link ||
        old.revision != widget.revision ||
        !old.request.matches(widget.request)) {
      queue();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    version++;
    unbindWorker();
    super.dispose();
  }

  void queue() {
    final id = ++version;
    final source = widget.pack,
        seed = widget.seed,
        r = widget.request,
        link = widget.link;
    timer?.cancel();
    // RiverJobs coalesces pans while retaining completed portions of the plan.
    if (pending && r.layer != 'RIVER') worker?.cancel();
    pending = true;
    status = r.structure != null
        ? 'Finding candidate chunks…'
        : r.layer == 'RIVER'
        ? 'Planning surface water…'
        : 'Sampling ${title.toLowerCase()}…';
    error = null;
    bool active() => mounted && id == version;
    void progress(String text, [double? value]) {
      if (active() && value == null && status != text) {
        setState(() => status = text);
      }
    }

    Future<WorldMap> sample() async {
      if (worker != null) return worker!.map(source, seed, r, report: progress);
      if (link != null) return link.map(source, seed, r);
      if (usesTerrainGrid(source, r)) {
        return estimateTerrainMap(
          source,
          seed,
          r,
          active,
          noise: widget.app.noiseAtlas,
          pools: shared?.region?.poolsFor(source, seed),
        );
      }
      return widget.app.host.localMap(source, seed, r) ??
          sketch(source, r, seed);
    }

    void display(WorldMap frame) {
      if (map?.request.matches(r) != true) {
        final box = widget.editor == null && r.structure == null
            ? widget.app.wizardUI.selection
            : null;
        measurement = box == null ? null : frame.measure(box);
        widget.editor?.measuredRegion = null;
        point = '';
      } else if (measurement != null) {
        measurement = frame.measure(measurement!.box);
      }
      if (r.structure != null) {
        selected = null;
        markers = frame.placementImage();
      }
      map = frame;
    }

    timer = Timer(Duration(milliseconds: id == 1 ? 0 : 230), () async {
      try {
        final frame = await followWater(
          sample: sample,
          active: active,
          progressive: worker != null,
          partial: (frame) => setState(() => display(frame)),
        );
        if (!active()) return;
        display(frame);
      } catch (e) {
        if (!active()) return;
        error = e.toString();
      }
      setState(() => pending = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final frame = map, app = widget.app, ui = widget.editor;
    if (frame == null) {
      return stack([
        _RegionLoader(error ?? status, widget.height, failed: error != null),
        if (error != null) action(retry, () => setState(queue)),
      ]);
    }
    if (widget.placement case final placement?) {
      return placementView(frame, placement);
    }
    final byBlock = showSurfaceMaterials(frame, showMaterials);
    final pixels = byBlock ? waterMaterialImage(frame, app.widget.atlas) : frame.image;
    final r = frame.request;
    final stats = measurement ?? frame.visible;
    final rows = stats.shares;
    final levels = stats.levels.keys.toList()..sort();
    final step = levels.isEmpty
        ? 1
        : ((levels.last - levels.first + 1) / 5).ceil();
    final river = r.layer == 'RIVER';
    void inspect(_Coordinate cell) {
      final i = cell.x.floor().clamp(0, r.size - 1),
          j = cell.z.floor().clamp(0, r.size - 1);
      final x = (r.x + (i - r.size / 2) * r.scale).floor();
      final z = (r.z + (j - r.size / 2) * r.scale).floor();
      final name = frame.describe(i, j);
      final y = frame.heights?[j * r.size + i];
      final next = '$name  X $x  Z $z${y == null ? "" : "  Y $y"}';
      if (point != next) setState(() => point = next);
    }

    return stack([
      LayoutBuilder(
        builder: (_, bounds) {
          final side = math.min(bounds.maxWidth, widget.height);
          return Center(
            child: _FieldView(
              pixels,
              title,
              side,
              side,
              (x: r.x, z: r.z, span: r.size * r.scale),
              (area) {
                app.setState(() {
                  if (ui == null) {
                    app.wizardUI.move(area);
                  } else {
                    ui.measuredRegion = null;
                    ui.area = area;
                  }
                });
              },
              size: r.size,
              grid: app.grid,
              minSpan: r.size * .25,
              maxSpan: r.size * 16.0,
              pick: inspect,
              hover: inspect,
              selection: measurement?.box,
              select: (box) => setState(() {
                if (!widget.request.matches(r)) return;
                measurement = box == null ? null : frame.measure(box);
                if (ui == null) {
                  app.setState(() => app.wizardUI.measure(frame, box));
                } else {
                  ui.measuredRegion = box == null ? null : frame.regionAt(box);
                }
              }),
            ),
          );
        },
      ),
      bar([
        hint(
          error ??
              (pending
                  ? status
                  : !frame.complete
                  ? 'Partial coverage'
                  : frame.exact
                  ? 'Iris'
                  : river
                  ? 'Approximate water sketch'
                  : 'Offline estimate'),
        ),
        if (ui == null)
          hint('${(r.size * r.scale).round()} blocks  ·  Seed ${widget.seed}'),
        if (point.isNotEmpty) hint(point),
        if (ui != null && !pending && error == null && frame.complete) ...[
          tool(
            'Save water image',
            () => app.run(() async {
              await app.host.save('${widget.pack.key}-water.png', pixels);
            }),
            icon: ArcaneIcon.download,
          ),
          if (widget.pack == app.pack)
            tool(
              'View in 3D',
              () => app.inspectRiverRegion(frame, measurement?.box),
              icon: ArcaneIcon.box,
              tip: 'Open the region at the selection or map center',
            ),
        ],
        if (error != null || !frame.complete && !pending)
          tool(retry, () => setState(queue), icon: ArcaneIcon.refreshCw),
      ]),
      if (!frame.complete && pending && rows.isNotEmpty)
        hint('Partial coverage'),
      if (measurement != null)
        hint('Selection · ${measurement!.box.samples} samples'),
      if (river && rows.isEmpty && !pending && frame.complete && error == null)
        hint('No planned water here'),
      if (levels.isNotEmpty) ...[
        label(
          'Y ${levels.first} to ${levels.last}   ·   Mean ${stats.mean.toStringAsFixed(1)}',
          size: 12,
          bold: true,
        ),
        for (int y = levels.first; y <= levels.last; y += step)
          app._heightBand(stats, y, math.min(y + step - 1, levels.last)),
      ] else
        bar([
          for (final row in rows)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                if (!byBlock) app.swatch(row.subject.color),
                label(
                  '${row.subject.name}  ${_percent(row.fraction)}',
                  size: 11,
                ),
              ],
            ),
        ], gap: 12),
      if (frame.visible.materials.isNotEmpty)
        app.waterMaterialsBar(stats, byBlock, () => setState(() => showMaterials = !byBlock)),
    ], gap: 5);
  }
}
