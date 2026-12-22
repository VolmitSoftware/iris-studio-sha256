part of 'studio.dart';

class _NoiseState {
  String file = '', section = 'Layer', note = '', error = '', cacheKey = '';
  bool solo = false, exact = false, relief = false, fit = false;
  int x = 0, z = 0, turn = 0, seed = 1337;
  double span = 512, elevation = 1;
  Pack? source;
  NoiseInputs? inputs;
  bool get provisional => !exact && grid?.size == 96;
  bool connecting = false, measuring = false;
  MapBounds? selection;
  (int, int)? point;
  String? sampleError;
  NoiseStats? stats;
  Object? _extent, _statsKey;
  late final _thumbnails = <String, Uint8List?>{};
  Object? _thumbnailKey;

  Uint8List? thumbnail(List<int> node, NoiseGraph graph, NoiseAtlas atlas) {
    final data = source;
    if (data == null) return null;
    final next = (inputs, file, seed, x, z, span, palette, fit);
    if (_thumbnailKey != next) {
      _thumbnailKey = next;
      _thumbnails.clear();
    }
    return _thumbnails.putIfAbsent(node.join('.'), () {
      try {
        final grid = NoiseSketch(
          data,
          atlas,
          seed,
        ).sample(request(36), solo: node, override: graph.doc);
        return (fit ? grid.fitted() : grid).image(colours: palette);
      } on FormatException {
        return null;
      }
    });
  }

  List<int> node = [0];
  NoiseColours palette = NoiseColours.terrain;
  NoiseGrid? grid;
  Object? renderKey;
  Uint8List? png, histogram;
  void reset() {
    x = z = turn = 0;
    span = 512;
    elevation = 1;
    fit = false;
    selection = null;
    point = null;
    note = '';
  }

  String get key => '$file/$x/$z/$span/$seed/${solo ? node : "all"}';
  NoiseRequest request(int size) =>
      NoiseRequest(file, x: x, z: z, span: span, size: size);
  void selectFile(String path) {
    if (path != file) {
      file = path;
      node = [0];
      solo = false;
      section = 'Layer';
    }
  }

  void load(String path, ResourceIndex index, NoiseAtlas atlas) {
    final pack = index.pack;
    selectFile(path);
    final changed = source == null || inputs?.matches(pack, path) != true ||
        sampleError != null && source != pack;
    if (changed) inputs = NoiseInputs(index, path);
    source = pack;
    if (changed || key != cacheKey) {
      connecting = false;
      cacheKey = key;
      error = note = '';
      sampleError = null;
      exact = false;
      try {
        grid = NoiseSketch(
          pack,
          atlas,
          seed,
        ).sample(request(96), solo: solo ? node : null);
      } on FormatException catch (e) {
        grid = null;
        error = e.message;
      }
    }
    final extent = (path, x, z, span);
    if (_extent != extent) point = null;
    if (_extent != extent || relief || !measuring) selection = null;
    _extent = extent;
    final statistics = (grid, palette, selection);
    if (_statsKey != statistics) {
      final field = grid;
      // Selections and cursor coordinates stay on a fixed 512-cell grid
      // when a quick sketch is replaced by a full or paired sample.
      final box = selection;
      stats = field == null || box == null
          ? field?.stats
          : NoiseStats(
              field,
              MapBounds(
                box.x0 * field.size ~/ 512,
                box.z0 * field.size ~/ 512,
                (box.x1 * field.size / 512).ceil(),
                (box.z1 * field.size / 512).ceil(),
              ),
            );
      histogram = stats?.distribution(palette);
      _statsKey = statistics;
    }
    final next = (grid, palette, relief, turn % 4, elevation, fit);
    if (next != renderKey) {
      png = (fit ? grid?.fitted() : grid)?.image(
        colours: palette,
        relief: relief,
        turn: turn,
        elevation: elevation,
      );
      renderKey = next;
    }
  }
}

/// The mounted canvas owns the worker. Detaching a preview removes this
/// canvas, leaving only the independent sampler in the new window.
class _NoiseCanvas extends StatefulWidget {
  final _Studio app;
  final _NoiseState ui;
  final Widget child;
  const _NoiseCanvas(this.app, this.ui, this.child);
  @override
  State<_NoiseCanvas> createState() => _NoiseCanvasState();
}

class _NoiseCanvasState extends State<_NoiseCanvas> {
  LiveNoise? live;
  Object? refining;

  void refine() {
    final app = widget.app, ui = widget.ui;
    final key = (ui, ui.inputs, ui.cacheKey, ui.grid);
    if (refining == key || !ui.provisional) return;
    refining = key;
    final source = ui.source!, request = ui.request(512);
    final sketch = NoiseSketch(source, app.noiseAtlas, ui.seed);
    final solo = ui.solo ? List<int>.of(ui.node) : null;
    bool active() =>
        mounted &&
        app.mounted &&
        refining == key &&
        widget.ui == ui &&
        ui.provisional &&
        ui.key == key.$3 &&
        ui.inputs == key.$2 &&
        app.history != null &&
        ui.inputs!.matches(app.pack, ui.file);
    Future<void>.delayed(const Duration(milliseconds: 75), () async {
      if (!active()) return;
      try {
        final grid = await sketch.refine(request, active, solo: solo);
        if (grid != null && active()) app.setState(() => ui.grid = grid);
      } on FormatException catch (e) {
        if (active()) {
          app.setState(() {
            ui.grid = null;
            ui.error = e.message;
          });
        }
      }
    });
  }

  void follow() {
    final app = widget.app, ui = widget.ui;
    if (ui.solo || !app.host.hasEngine) {
      live?.dispose();
      live = null;
      refine();
      return;
    }
    if (ui.exact) return;
    if (ui.sampleError != null) {
      refine();
      return;
    }
    if (live == null) {
      final worker = app.host.createNoiseWorker();
      if (worker == null) {
        refine();
        return;
      }
      live = LiveNoise(worker, refresh);
    }
    refining = null;
    live!.follow(app.pack, ui.seed, ui.request(512), inputs: ui.inputs);
  }

  void refresh() {
    final app = widget.app, ui = widget.ui;
    if (!mounted ||
        !app.mounted ||
        app.history == null ||
        ui.inputs?.matches(app.pack, ui.file) != true ||
        ui.solo ||
        ui.key != ui.cacheKey) {
      return;
    }
    app.setState(() {
      ui.sampleError = live!.error;
      if (live!.grid case final grid?) {
        ui.grid = grid;
        ui.exact = true;
        ui.error = '';
      }
    });
  }

  @override
  void initState() {
    super.initState();
    follow();
  }

  @override
  void didUpdateWidget(_NoiseCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ui != widget.ui) {
      live?.dispose();
      live = null;
      refining = null;
    }
    follow();
  }

  @override
  void dispose() {
    live?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

extension _NoiseEditor on _Studio {
  void sampleNoise() {
    final ui = noiseUI;
    setState(() => ui.solo = false);
    ui.load(path, index, noiseAtlas);
    final key = ui.key, request = ui.request(480), source = pack;
    generateView<Float32List>(
      (report) => renderTool(
        NoiseTool(ui.seed, request),
        report,
        () => host.noise(pack, ui.seed, request, report: report),
      ),
      (values) {
        if (source != pack || key != ui.key || path != request.path) return;
        ui.grid = NoiseGrid(values, request.size);
        ui.exact = true;
        ui.sampleError = null;
        ui.error = ui.note = '';
      },
    );
  }

  void chooseNoise(String selected, void Function(String) update) {
    var filter = '';
    final names = noiseAtlas.names;
    panel('Noise styles', (w, h) {
      final list = names
          .where((s) => s.toLowerCase().contains(filter.toLowerCase()))
          .toList();
      return stack([
        searchBox(
          'Search noise styles',
          filter,
          (s) => setState(() => filter = s),
          autofocus: true,
        ),
        hint('${list.length} styles · Iris samples at seed 1337'),
        ListView.builder(
          key: ValueKey('noise-$filter'),
          height: math.max(1, h - 73),
          itemExtent: 64,
          itemCount: list.length,
          itemBuilder: (_, i) {
            final style = list[i];
            return rowItem(
              style,
              () {
                closePanel();
                update(style);
              },
              leading: Image.memory(
                noiseAtlas.icon(style),
                width: 57,
                height: 57,
                alt: style,
              ),
              height: 64,
              active: style == selected,
            );
          },
        ),
      ], gap: 6);
    });
  }

  void buildNoise(String template) {
    final ui = noiseUI;
    mutate((d) {
      NoiseGraph(d).replace(template);
      ui.node = [0];
      ui.section = 'Layer';
      ui.solo = false;
    });
  }

  void noiseBand() {
    final key = loadKey(path);
    selectAsset('Use $key in a biome', index.byType['biomes'] ?? [], '', (
      file,
    ) {
      final doc = pack.read(file);
      final source = doc['generators'];
      if (source != null && source is! List) {
        setState(
          () => message = 'Open the biome settings to edit its generators.',
        );
        return;
      }
      final links = source is List ? source : [];
      final pos = links.indexWhere((e) => e is Map && e['generator'] == key);
      final existing = pos < 0 ? {} : links[pos] as Map;
      var low = existing['min'] is int ? existing['min'] as int : 4;
      var high = existing['max'] is int ? existing['max'] as int : 42;
      final water = pack.read(pack.dimension)['fluidHeight'];
      final sea = water is num ? water : 63;
      panel(
        'Terrain band',
        (w, h) => scroll(
          stack([
            heading(loadKey(file)),
            hint(
              'The range controls the height of $key relative to sea level. Other generator groups can add height.',
            ),
            inspectorField(
              'Minimum offset',
              low,
              (v) => setState(() => low = v),
            ),
            inspectorField(
              'Maximum offset',
              high,
              (v) => setState(() => high = v),
            ),
            hint(
              low > high
                  ? 'The minimum must be at or below the maximum.'
                  : 'Y ${sea + low} to ${sea + high} at sea level $sea',
            ),
            bar([
              action(
                pos < 0 ? 'Add terrain band' : 'Update terrain band',
                low > high
                    ? null
                    : () {
                        closePanel();
                        mutate((biome) {
                          final entries = biome.putIfAbsent(
                            'generators',
                            () => <dynamic>[],
                          ) as List;
                          final band = <String, dynamic>{
                            ...existing,
                            'generator': key,
                            'min': low,
                            'max': high,
                          };
                          if (pos < 0) {
                            entries.add(band);
                          } else {
                            entries[pos] = band;
                          }
                        }, resource: file);
                      },
                primary: true,
              ),
              tool('Open biome', () => openResource(file)),
            ]),
          ]),
          h,
        ),
      );
    });
  }

  Widget noiseViewport(_NoiseState ui, double h, {bool detached = false}) {
    final data = ui.grid!, png = ui.png!;
    if (ui.point case (final u, final v)) {
      final i = u * data.size ~/ 512, j = v * data.size ~/ 512;
      final sx = ui.x + (i - data.size ~/ 2) * ui.span / data.size;
      final sz = ui.z + (j - data.size ~/ 2) * ui.span / data.size;
      ui.note =
          'X ${sx.toStringAsFixed(1)}   Z ${sz.toStringAsFixed(1)}   value ${data.at(i, j).toStringAsFixed(5)}';
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth;
        final height = detached
            ? h
            : math.min(width * .88, math.max(210.0, h * .55));
        if (ui.relief) {
          return TerrainFrame.png(
            png,
            height,
            'Noise terrain',
            ui.file,
            rotate: (d) => setState(() => ui.turn = (ui.turn + d) % 4),
          ).widget();
        }
        return _FieldView(
          png,
          'Noise samples',
          width,
          height,
          (x: ui.x, z: ui.z, span: ui.span),
          (area) => setState(() {
            ui.x = area.x;
            ui.z = area.z;
            ui.span = area.span;
          }),
          size: 512,
          overscan: 1.25,
          key: ValueKey(ui.file),
          selection: ui.selection,
          select: ui.measuring
              ? (box) => setState(() {
                  ui.selection = box;
                  ui.point = null;
                  ui.note = '';
                })
              : null,
          pick: (p) => setState(
            () => ui.point = (
              p.x.floor().clamp(0, 511),
              p.z.floor().clamp(0, 511),
            ),
          ),
        );
      },
    );
  }

  Widget detachedNoise(_NoiseState ui, double h) {
    ui.load(ui.file, index, noiseAtlas);
    final height = math.max(1.0, h - 35);
    final error = ui.sampleError ?? ui.error;
    final pending =
        host.hasEngine && !ui.exact && !ui.solo && ui.sampleError == null;
    final status = ui.exact
        ? 'Iris'
        : pending
        ? 'Iris…'
        : ui.solo
        ? 'Solo'
        : ui.provisional
        ? 'Refining…'
        : 'Sketch';
    final surface = ui.png != null
        ? noiseViewport(ui, height, detached: true)
        : _RegionLoader(
            pending ? 'Sampling with Iris…' : error,
            height,
            failed: !pending,
          );
    final stats = ui.stats;
    final measurement = ui.selection != null && stats != null
        ? '${stats.box.samples} selected · Mean ${stats.mean.toStringAsFixed(4)}'
        : ui.note;
    return _NoiseCanvas(
      this,
      ui,
      stack([
        Container(
          height: 34,
          color: paint.panel,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            spacing: 5,
            children: [
              Expanded(
                child: Tooltip(
                  message:
                      '${ui.file} · Seed ${ui.seed} · X ${ui.x} · Z ${ui.z} · ${ui.span.round()} blocks',
                  child: label(
                    measurement.isEmpty ? ui.file : measurement,
                    size: 12,
                    bold: true,
                  ),
                ),
              ),
              Tooltip(
                message: error.isNotEmpty && !pending
                    ? error
                    : 'Seed ${ui.seed}',
                child: label(status, muted: true, size: 11),
              ),
              tool(
                ui.relief ? '2D' : '3D',
                () => setState(() => ui.relief = !ui.relief),
              ),
              if (!ui.relief) measureNoise(ui),
              tool(
                'Reset view',
                () => setState(ui.reset),
                icon: ArcaneIcon.rotateCcw,
              ),
              if (!ui.provisional && ui.png != null)
                tool(
                  'Save noise image',
                  () => run(() async {
                    await host.save(
                      '${loadKey(ui.file).split("/").last}-noise.png',
                      ui.png!,
                    );
                  }),
                  icon: ArcaneIcon.download,
                ),
              tool(
                'Dock Preview',
                () => dock(ui.file),
                icon: ArcaneIcon.panelRight,
              ),
            ],
          ),
        ),
        rule(),
        surface,
      ], gap: 0),
    );
  }

  Widget measureNoise(_NoiseState ui) => tool(
    'Measure area',
    () => setState(() => ui.measuring = !ui.measuring),
    icon: ArcaneIcon.squareDashed,
    active: ui.measuring,
    tip: 'Measure a rectangle · Left-drag to select · Middle-drag to pan · Right-click to clear',
  );

  Widget noiseCanvas(double h) {
    final ui = noiseUI, data = ui.grid, png = ui.png, stats = ui.stats;
    final automatic = host.hasEngine && !ui.solo;
    final sampling = automatic && !ui.exact && ui.sampleError == null;
    return stack([
      inset(
        previewToolbar([
          if (canSampleTools && (!host.hasEngine || ui.sampleError != null))
            action(
              'Sample with Iris',
              generating ? null : sampleNoise,
              primary: true,
            ),
          for (final p in NoiseColours.values)
            tool(
              p.title,
              () => setState(() => ui.palette = p),
              active: ui.palette == p,
            ),
          for (final r in [false, true])
            tool(
              r ? '3D' : '2D',
              () => setState(() => ui.relief = r),
              active: ui.relief == r,
            ),
          tool(
            'Fit range',
            () => setState(() => ui.fit = !ui.fit),
            active: ui.fit,
            icon: ArcaneIcon.scan,
            tip: 'Stretch the sampled range for display only',
          ),
          if (!ui.relief) measureNoise(ui),
          tool(
            'Reset view',
            () => setState(ui.reset),
            icon: ArcaneIcon.rotateCcw,
          ),
          if (!ui.provisional && data != null && data.invalid == 0)
            tool('Create heightmap', imageFromNoise),
          if (!ui.provisional && png != null)
            tool(
              'Save noise image',
              () => run(() async {
                await host.save(
                  '${loadKey(path).split("/").last}-noise.png',
                  png,
                );
              }),
              icon: ArcaneIcon.download,
            ),
        ]),
        x: 8,
        y: 4,
      ),
      if (viewError.isNotEmpty) inset(hint(viewError)),
      if (ui.sampleError case final error?) inset(hint('Iris · $error')),
      if (sampling && data == null)
        _RegionLoader(
          'Sampling with Iris…',
          math.max(210.0, h * .55),
          failed: false,
        )
      else if (ui.error.isNotEmpty && ui.sampleError == null)
        inset(hint(ui.error)),
      if (png != null && data != null && stats != null) ...[
        noiseViewport(ui, h),
        inset(
          stack([
            if (ui.histogram != null)
              Image.memory(
                ui.histogram!,
                alt: 'Samples from zero to one',
                height: 32,
                fillWidth: true,
              ),
            bar([
              label(
                ui.exact
                    ? 'Iris'
                    : ui.solo
                    ? 'Layer sketch'
                    : sampling
                    ? 'Sketch · Sampling with Iris…'
                    : ui.provisional
                    ? 'Refining sketch…'
                    : 'Sketch',
                bold: true,
                size: 12,
              ),
              if (ui.selection != null)
                label(
                  '${stats.box.samples} selected',
                  size: 12,
                  color: paint.link,
                ),
              if (stats.count > 0) ...[
                hint(
                  '${stats.min.toStringAsFixed(4)} – ${stats.max.toStringAsFixed(4)}',
                ),
                hint('Mean ${stats.mean.toStringAsFixed(4)}'),
              ],
              hint('${stats.clipped} clipped   ${stats.invalid} invalid'),
              hint('X ${ui.x}   Z ${ui.z}   ${ui.span.round()} blocks'),
            ], gap: 12),
            label(
              'Grid   ${data.size} × ${data.size}    Seed   ${ui.seed}    Step   ${(ui.span / data.size).toStringAsPrecision(4)} blocks',
              mono: true,
              muted: true,
              size: 11,
              wrap: true,
            ),
            if (ui.measuring && !ui.relief)
              hint(
                'Left-drag to measure · Middle-drag to pan · Right-click to clear',
              ),
            if (ui.note.isNotEmpty)
              label(ui.note, mono: true, size: 12, wrap: true),
            if (ui.fit)
              hint(
                'Display fitted to the measured range. Values and histogram use the original scale.',
              ),
            if (!ui.exact && !sampling && fileType != 'expressions')
              hint(
                ui.solo
                    ? 'Turn off Solo to see the combined field.'
                    : 'Sketch from cached style samples.',
              ),
          ], gap: 4),
          x: 10,
          y: 5,
        ),
      ],
    ], gap: 0);
  }

  Widget noiseControls(NoiseGraph graph) {
    final ui = noiseUI, doc = graph.doc;
    final indices = ui.node;
    final layer = graph.at(indices);
    final nodes = graph.nodes().toList();
    final trail = NoiseGraph.trail(indices);
    void onLayer(void Function(Json) write) =>
        mutate((d) => write(NoiseGraph(d).at(indices)));
    void field(String key, dynamic value) => onLayer((d) => d[key] = value);
    void styleEdit(void Function(Json) write) => onLayer((d) {
      final style = d.putIfAbsent(
        'style',
        () => <String, dynamic>{'style': 'IRIS'},
      );
      if (style is! Json) {
        throw const FormatException('Open the linked style first.');
      }
      write(style);
    });
    void source(String key, String value) => styleEdit((d) {
      d
        ..remove('expression')
        ..remove('imageMap');
      d[key] = value;
    });
    void add(bool child) => chooseNoise(
      '',
      (style) => mutate((d) {
        final g = NoiseGraph(d);
        ui.node = g.add(child ? indices : [], {
          'style': {'style': style},
          'seed': 311 + nodes.length,
        });
        ui.section = 'Layer';
      }),
    );
    void move(int delta, {bool remove = false, bool copy = false}) =>
        mutate((d) {
          ui.node = NoiseGraph(d)
              .move(indices, delta, duplicate: copy, remove: remove);
        });
    final style = layer is Json ? layer['style'] : null;
    final id = style is Json ? style['style'] ?? 'FLAT' : 'IRIS';
    final parent = indices.isEmpty
        ? <int>[]
        : indices.sublist(0, indices.length - 1);
    final siblings = graph.at(parent);
    final rows = siblings is Map
        ? siblings[parent.isEmpty ? 'composite' : 'fracture']
        : null;
    final count = rows is List ? rows.length : 0;
    final interp = doc['interpolator'];
    final method = interp is Json
        ? interp['function'] ?? 'BILINEAR_STARCAST_6'
        : 'BILINEAR_STARCAST_6';
    final generator = widget.schemas.root('generators');
    final interpolation = widget.schemas.resolve(
      'generators',
      widget.schemas.property(generator, 'interpolator'),
    );
    final methods = widget.schemas.resolve(
      'generators',
      widget.schemas.property(interpolation, 'function'),
    )['enum'];
    void interpEdit(String k, dynamic v) => mutate((d) {
      final data = d.putIfAbsent(
        'interpolator',
        () => <String, dynamic>{
          'function': 'BILINEAR_STARCAST_6',
          'horizontalScale': 7,
        },
      );
      data[k] = v;
    });
    return stack([
      bar([
        for (final option in ['Layer', 'Output', 'View'])
          tool(
            option,
            () => setState(() {
              ui.section = option;
              ui.connecting = false;
            }),
            tab: true,
            active: ui.section == option,
          ),
      ], gap: 2),
      if (ui.section == 'View')
        previewGridFields()
      else if (ui.section == 'Output') ...[
        heading('Composite output'),
        enumRow(
          'combine',
          doc['multiplicitive'] == true ? 'Multiply' : 'Average',
          ['Average', 'Multiply'],
          (v) => mutate((d) => d['multiplicitive'] = v == 'Multiply'),
        ),
        for (final field in [
          ('seed', 1, null, null),
          ('zoom', 1, .001, null),
          ('opacity', 1, 0, null),
          ('exponent', 1, .001, null),
          ('surfaceDetail', 1, 0, 1),
          ('offsetX', 0, null, null),
          ('offsetZ', 0, null, null),
        ])
          inspectorField(
            'Generator ${field.$1}',
            doc[field.$1] ?? field.$2,
            (v) => mutate((d) => d[field.$1] = v),
            title: words(field.$1),
            width: 137,
            decimal: field.$1 != 'seed',
            min: field.$3,
            max: field.$4,
          ),
        group('Interpolation'),
        if (interp is String)
          rowItem(interp, () => openResource('$interp.json'))
        else ...[
          if (methods is List)
            enumRow(
              'interpolation',
              method,
              methods.cast<String>(),
              (v) => interpEdit('function', v),
            ),
          inspectorField(
            'Horizontal scale',
            interp is Json ? interp['horizontalScale'] ?? 7 : 7,
            (n) => interpEdit('horizontalScale', n),
            width: 137,
            decimal: true,
            min: 1,
            max: 8192,
          ),
        ],
        group('Cliffs and cells'),
        for (final field in [
          ('cliffHeightMin', 0, 0, 8192),
          ('cliffHeightMax', 0, 0, 8192),
          ('cellFractureHeight', 0, null, null),
          ('cellFractureZoom', 1, .001, null),
          ('cellFractureShuffle', 12, 0, null),
          ('cellPercentSize', .75, 0, 1),
        ])
          inspectorField(
            field.$1,
            doc[field.$1] ?? field.$2,
            (v) => mutate((d) => d[field.$1] = v),
            title: words(field.$1),
            decimal: true,
            min: field.$3,
            max: field.$4,
            width: 137,
          ),
        if (doc['cliffHeightGenerator'] case final String snippet)
          rowItem(
            'Open cliff generator',
            () => openResource('$snippet.json'),
            text: snippet,
          )
        else if (doc['cliffHeightGenerator'] case final Json cliff) ...[
          rowItem(
            'Cliff generator settings',
            () => jump(['cliffHeightGenerator']),
            text: 'Cliff height · ${NoiseGraph.label(cliff)}',
            trailing: ArcaneIcon.pencil(size: IconSize.sm),
          ),
          _Fields(
            this,
            doc,
            trail: ['cliffHeightGenerator'],
            prefix: 'Cliff',
          ).number('zoom', 1, title: 'Cliff zoom', min: .0001, width: 137),
          tool(
            'Reset cliff source',
            () => mutate((d) => d.remove('cliffHeightGenerator')),
          ),
        ] else
          rowItem(
            'Choose cliff source',
            () => chooseNoise(
              'IRIS',
              (name) => mutate((d) {
                d['cliffHeightGenerator'] = {
                  'seed': 0,
                  'style': {'style': name},
                };
              }),
            ),
            leading: ArcaneIcon.plus(size: IconSize.sm),
            tip: 'Vary the step size between cliffHeightMin and cliffHeightMax',
          ),
      ] else ...[
        bar([
          action('Add layer', () => add(false)),
          if (indices.isNotEmpty && layer is Json)
            action('Add fracture', () => add(true)),
        ]),
        if (nodes.isEmpty)
          hint('Choose a layer or start with a noise template.'),
        noiseTree(graph, nodes),
        if (indices.isNotEmpty && layer != null) ...[
          bar([
            tool(
              'Move noise up',
              indices.last == 0 ? null : () => move(-1),
              icon: ArcaneIcon.arrowUp,
            ),
            tool(
              'Move noise down',
              indices.last + 1 >= count ? null : () => move(1),
              icon: ArcaneIcon.arrowDown,
            ),
            tool(
              'Duplicate noise',
              () => move(1, copy: true),
              icon: ArcaneIcon.copy,
            ),
            tool(
              'Remove noise',
              () => move(0, remove: true),
              icon: ArcaneIcon.x,
            ),
            tool(
              'Solo',
              () => setState(() => ui.solo = !ui.solo),
              active: ui.solo,
            ),
            tool('Settings for layer', () => jump(trail)),
          ], gap: 1),
          rule(),
          label(
            settingPointer(trail),
            mono: true,
            size: 12,
            muted: true,
            selectable: true,
            wrap: true,
          ),
          if (layer is! Json)
            rowItem(
              'Open noise snippet',
              () => openResource('$layer.json'),
              text: '$layer',
            )
          else ...[
            if (style is String)
              rowItem(
                'Open style snippet',
                () => openResource('$style.json'),
                text: style,
              )
            else ...[
              rowItem(
                'Choose noise style',
                () => chooseNoise('$id', (s) => source('style', s)),
                text: NoiseGraph.label(layer),
                height: 55,
                leading: noiseAtlas.archive.findFile('$id') == null
                    ? null
                    : Image.memory(
                        noiseAtlas.icon('$id'),
                        alt: 'Style preview',
                        width: 46,
                        height: 46,
                      ),
                trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
              ),
              bar([
                for (final pair in [
                  ('expressions', 'expression', 'Expression'),
                  ('image-maps', 'imageMap', 'Image map'),
                ])
                  tool(
                    pair.$3,
                    () => pickValue(
                      pair.$3,
                      style is Json ? style[pair.$2] ?? '' : '',
                      [
                        for (final f in index.byType[pair.$1] ?? <String>[])
                          _Option(loadKey(f), f, f),
                      ],
                      (s) => source(pair.$2, s),
                      create: () => newResource(
                        type: pair.$1,
                        linked: (next, key) {
                          final root = next.read(path);
                          final data = NoiseGraph(root)
                              .at(indices)
                              .putIfAbsent('style', () => <String, dynamic>{});
                          data
                            ..remove('expression')
                            ..remove('imageMap');
                          data[pair.$2] = key;
                          change(() => history!.edit(next.write(path, root)));
                        },
                      ),
                    ),
                    active: style is Json && style.containsKey(pair.$2),
                  ),
              ]),
              if (style is Json) ...[
                if (style['expression'] is String)
                  tool(
                    'Edit expression',
                    () => openResource(
                      'expressions/${style["expression"]}.json',
                      section: 'Design',
                    ),
                  ),
                if (style['imageMap'] is String)
                  tool(
                    'Edit image map',
                    () => openResource(
                      'image-maps/${style["imageMap"]}.json',
                      section: 'Design',
                    ),
                  ),
              ],
              inspectorField(
                'Style zoom',
                style is Json ? style['zoom'] ?? 1 : 1,
                (v) => styleEdit((d) => d['zoom'] = v),
                decimal: true,
                min: .00001,
              ),
              inspectorField(
                'Style exponent',
                style is Json ? style['exponent'] ?? 1 : 1,
                (v) => styleEdit((d) => d['exponent'] = v),
                decimal: true,
                min: .01562,
                max: 64,
              ),
              inspectorField(
                'Cell frequency',
                style is Json ? style['cellularFrequency'] ?? 0 : 0,
                (v) => styleEdit((d) => d['cellularFrequency'] = v),
                decimal: true,
                min: 0,
              ),
              if (style is Json &&
                  style['cellularFrequency'] is num &&
                  style['cellularFrequency'] > 0)
                inspectorField(
                  'Cell zoom',
                  style['cellularZoom'] ?? 1,
                  (v) => styleEdit((d) => d['cellularZoom'] = v),
                  decimal: true,
                  min: .00001,
                ),
              if (style is Json && style['seed'] is int)
                Row(
                  children: [
                    Expanded(
                      child: inspectorField(
                        'Style seed',
                        style['seed'],
                        (v) => styleEdit((d) => d['seed'] = v),
                      ),
                    ),
                    tool(
                      'Inherit seed',
                      () => styleEdit((d) => d.remove('seed')),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                )
              else
                rowItem(
                  'Set style seed',
                  () => styleEdit((d) => d['seed'] = layer['seed'] ?? 0),
                  leading: ArcaneIcon.plus(size: IconSize.sm),
                  tip: 'Use the same seed on multiple styles to align their patterns',
                ),
              noiseStyleChain(graph, trail),
            ],
            group(
              '${indices.length > 1 ? "Fracture" : "Layer"} ${indices.last + 1}',
            ),
            _switch(
              label: 'Enabled',
              value: layer['enabled'] != false,
              onChanged: (v) => field('enabled', v),
            ),
            for (final f in [
              ('seed', 0, null, null),
              ('zoom', 1, .0001, null),
              ('opacity', 1, 0, 1),
              ('octaves', 1, 1, 16),
              ('exponent', 1, .0001, null),
              ('offsetX', 0, null, null),
              ('offsetZ', 0, null, null),
              ('offsetY', 0, null, null),
            ])
              inspectorField(
                'Layer ${f.$1}',
                layer[f.$1] ?? f.$2,
                (v) => field(f.$1, v),
                title: words(f.$1),
                decimal: !['seed', 'octaves'].contains(f.$1),
                min: f.$3,
                max: f.$4,
              ),
            for (final key in [
              'negative',
              'parametric',
              'bezier',
              'sinCentered',
            ])
              _switch(
                label: words(key),
                value: layer[key] == true,
                onChanged: (v) => field(key, v),
              ),
          ],
        ],
      ],
    ], gap: 6);
  }

  Widget previewGridFields() {
    final ui = noiseUI;
    return stack([
      group('Preview'),
      inspectorField(
        'Preview seed',
        ui.seed,
        (v) => setState(() => ui.seed = v),
      ),
      inspectorField(
        'Center X',
        ui.x,
        (v) => setState(() => ui.x = v),
        min: -30000000,
        max: 30000000,
      ),
      inspectorField(
        'Center Z',
        ui.z,
        (v) => setState(() => ui.z = v),
        min: -30000000,
        max: 30000000,
      ),
      inspectorField(
        'Span in blocks',
        ui.span,
        (v) => setState(() => ui.span = v),
        decimal: true,
        min: 4,
        max: 65536,
      ),
      inspectorField(
        '3D height',
        ui.elevation,
        (v) => setState(() => ui.elevation = v),
        decimal: true,
        min: .01,
        max: 1.08,
      ),
      hint(
        'Scroll to zoom. Pan with the arrow keys or left drag. Right drag rotates the relief. Click a point in 2D to inspect its value.',
      ),
    ], gap: 6);
  }

  Widget expressionInspector(Json doc) {
    void variable() {
      var name = '';
      panel('Add variable', (w, h) {
        final valid =
            RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$').hasMatch(name) &&
            !['x', 'y', 'z', 'pi', 'euler'].contains(name) &&
            !(doc['variables'] is List &&
                (doc['variables'] as List).any(
                  (v) => v is Map && v['name'] == name,
                ));
        return stack([
          TextInput(
            label: 'Variable name',
            value: name,
            onChanged: (v) => setState(() => name = v),
          ),
          if (!valid) hint('Use a unique name starting with a letter.'),
          bar([
            action(
              'Add constant',
              !valid
                  ? null
                  : () {
                      closePanel();
                      mutate(
                        (d) => d
                            .putIfAbsent('variables', () => <dynamic>[])
                            .add({'name': name, 'staticValue': 1}),
                      );
                    },
              primary: true,
            ),
          ]),
        ]);
      });
    }

    void remove(String field, int i) => mutate((d) {
      final list = d[field] as List;
      list.removeAt(i);
      if (list.isEmpty) d.remove(field);
    });
    return stack([
      heading('Expression'),
      hint(
        'In 2D, x and y correspond to world X and Z. A formula can return values outside 0 to 1.',
      ),
      group('Formula templates'),
      bar([
        for (final t in expressionTemplates.entries)
          tool(
            t.key,
            () => mutate((d) => d['expression'] = t.value),
            active: doc['expression'] == t.value,
          ),
      ]),
      for (final field in ['variables', 'functions']) ...[
        Row(
          children: [
            Expanded(child: group(words(field))),
            tool(
              'Add $field',
              field == 'variables'
                  ? variable
                  : () => chooseNoise(
                      '',
                      (style) => mutate((d) {
                        final list =
                            d.putIfAbsent(field, () => <dynamic>[]) as List;
                        var n = 1;
                        while (list.any(
                          (e) => e is Map && e['name'] == 'sample$n',
                        )) {
                          n++;
                        }
                        list.add({
                          'name': 'sample$n',
                          'styleValue': {'style': style},
                          'args': 2,
                        });
                      }),
                    ),
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        if (doc[field] is List)
          for (final (i, v) in (doc[field] as List).indexed) ...[
            Row(
              children: [
                Expanded(
                  child: rowItem(
                    'Open $field $i',
                    () => jump([field, i]),
                    text: v is Json ? '${v["name"]}' : '$v',
                  ),
                ),
                tool(
                  'Remove $field $i',
                  () => remove(field, i),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            if (v is Json && v.containsKey('staticValue'))
              inspectorField(
                'Constant ${v["name"]}',
                v['staticValue'],
                (n) => mutate((d) => d[field][i]['staticValue'] = n),
                title: 'Value',
                decimal: true,
              ),
          ],
      ],
      rule(),
      previewGridFields(),
    ], gap: 7);
  }

  Widget noiseDesigner(double w, double h, Json doc) {
    if (noiseWindows[path] case final detached?) {
      noiseUI = detached;
    } else if (noiseWindows.containsValue(noiseUI)) {
      noiseUI = _NoiseState()..seed = seed;
    }
    final ui = noiseUI;
    final formula = fileType == 'expressions';
    final graph = NoiseGraph(doc);
    ui.selectFile(path);
    if (!formula && (ui.node.isEmpty || graph.at(ui.node) == null)) {
      ui.node = graph.nodes().firstOrNull ?? [];
      ui.solo = false;
    }
    ui.load(path, index, noiseAtlas);
    final targets = index.usedBy[path] ?? [];
    final actions = stack([
      if (formula) ...[
        inspectorField(
          'Formula',
          doc['expression'] ?? '',
          (value) => mutate((d) => d['expression'] = value),
          inline: false,
        ),
        label(
          '${doc["expression"] ?? ""}',
          mono: true,
          wrap: true,
          muted: true,
          size: 12,
        ),
      ] else ...[
        bar([
          heading(
            doc['multiplicitive'] == true
                ? 'Multiply layers'
                : 'Weighted average',
          ),
          action('Use in biome', noiseBand),
          tool(
            'New expression',
            () => newResource(
              type: 'expressions',
              initial: {'expression': expressionTemplates['Rings']},
            ),
          ),
        ]),
        group('Replace layers'),
        bar([
          for (final name in noiseTemplates.keys)
            action(name, () => buildNoise(name)),
        ]),
      ],
      if (targets.isNotEmpty) ...[
        group('Used by ${targets.length}'),
        for (final link in targets.take(12))
          rowItem(
            link.from,
            () => openResource(
              link.from,
              trail: link.trail.take(link.trail.length - 1).toList(),
            ),
            leading: fileIcon(link.from),
          ),
      ],
    ], gap: 5);
    final inspector = formula ? expressionInspector(doc) : noiseControls(graph);
    return splitView(
      w,
      h,
      previewDetached
          ? const SizedBox.shrink()
          : stack([
              _NoiseCanvas(this, ui, noiseCanvas(h)),
              inset(actions),
            ], gap: 0),
      previewDetached ? stack([actions, rule(), inspector]) : inspector,
      width: 344,
      id: 'noise-$path',
    );
  }
}
