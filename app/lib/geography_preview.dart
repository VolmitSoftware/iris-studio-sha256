part of 'studio.dart';

extension _GeographyWindows on _Studio {
  void closeGeographyPreviews() {
    for (final preview in geographyPreviews.values) {
      preview.dispose();
    }
    geographyPreviews.clear();
  }
}

class _GeographyPreviewState extends State<_ResourcePreview> {
  late final preview = widget.app.geographyPreviews.putIfAbsent(
    widget.path,
    () => LiveGeography(
      widget.app.host.createBiomeWorker(),
      widget.path,
      widget.app.cx,
      widget.app.cz,
      noise: widget.app.noiseAtlas,
    ),
  );
  bool get layers => preview.layer == GeographyLayer.layers;
  String get cameraKey => layers ? '${widget.path}/layers' : widget.path;
  int fit = 0;
  bool measure = false;
  bool? materialOverride;
  Uint8List pixels(WorldMap frame) =>
      showSurfaceMaterials(frame, materialOverride)
      ? waterMaterialImage(frame, widget.app.widget.atlas)
      : frame.image;
  MapStats? selection;
  WorldMap? measuredFrame;
  Pixels? capture;

  @override
  void initState() {
    super.initState();
    preview.listeners.add(refresh);
    preview.follow(widget.source, widget.seed, region: widget.previewRegion);
  }

  @override
  void didUpdateWidget(_ResourcePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    preview.follow(widget.source, widget.seed, region: widget.previewRegion);
  }

  void refresh() {
    if (!mounted) return;
    final frame = preview.frame;
    if (measuredFrame != frame) {
      if (selection != null &&
          frame != null &&
          measuredFrame?.request.matches(frame.request) == true) {
        selection = frame.measure(selection!.box);
      } else {
        selection = null;
      }
      measuredFrame = frame;
    }
    setState(() {});
  }

  @override
  void dispose() {
    final owner = widget.app, path = widget.path;
    preview.listeners.remove(refresh);
    // The dock and the native/DOM popout mount in different frame callbacks.
    // Hand the active worker and its generated chunks to the new surface.
    Timer(const Duration(milliseconds: 250), () {
      if (preview.listeners.isEmpty &&
          owner.geographyPreviews[path] == preview) {
        owner.geographyPreviews.remove(path);
        preview.dispose();
      }
    });
    super.dispose();
  }

  String get summary {
    if (preview.error != null) return preview.error!;
    final frame = preview.frame;
    final rivers = preview.layer == GeographyLayer.rivers;
    final stats = selection ?? (rivers ? frame?.visible : null);
    if (stats != null) {
      final blocks =
          rivers &&
          frame != null &&
          showSurfaceMaterials(frame, materialOverride);
      final detail = stats.levels.isNotEmpty
          ? 'Mean Y ${stats.mean.toStringAsFixed(1)}'
          : blocks && stats.materials.isNotEmpty
          ? stats.materials.entries
                .map((entry) {
                  final name = words(
                    entry.key.split('[').first.replaceFirst('minecraft:', ''),
                  );
                  return '$name ${_percent(entry.value / stats.box.samples)}';
                })
                .join('   ')
          : stats.shares.isEmpty && rivers
          ? preview.frame?.complete == true
                ? '0% planned water'
                : 'Planning water…'
          : stats.shares
                .map((s) => '${s.subject.name} ${_percent(s.fraction)}')
                .join('   ');
      if (selection != null) {
        return 'Selection · ${stats.box.samples} samples   $detail   ·   ${preview.status}';
      }
      return '${preview.status}   ·   $detail   ·   X ${frame!.request.x}   Z ${frame.request.z}   ·   Seed ${preview.seed + preview.variation}';
    }
    final location = preview.in3D
        ? 'r.${preview.rx}.${preview.rz} · 512 × 512'
        : 'X ${preview.area.x}   Z ${preview.area.z} · ${preview.area.span.round()} blocks';
    final seed = 'Seed ${preview.seed + preview.variation}';
    if (layers) return '${preview.status}   ·   $seed';
    if (preview.biome && preview.in3D) {
      return '$location   ·   ${preview.status}   ·   $seed';
    }
    return '${preview.status}   $location   ·   $seed';
  }

  void select(GeographyLayer layer) {
    if (layer == preview.layer && !preview.retryable) return;
    capture = null;
    final box = selection?.box;
    selection = null;
    preview.select(layer, selection: box);
  }

  void reset() {
    if (preview.in3D || layers) {
      widget.app.resourceCameras.remove(cameraKey);
      if (!layers) preview.terrain.terrainSlice = null;
    } else {
      final x = widget.app.cx, z = widget.app.cz;
      preview.move((
        x: (x - x % 32) * 16 + 256,
        z: (z - z % 32) * 16 + 256,
        span: 512.0,
      ));
    }
    setState(() {
      selection = null;
      fit++;
    });
  }

  void save() {
    final app = widget.app;
    final frame = preview.frame;
    final image = preview.in3D || layers
        ? capture?.png()
        : frame == null
        ? null
        : pixels(frame);
    if (image == null) return;
    final key = loadKey(widget.path).split('/').last;
    app.run(() async {
      await app.host.save('$key-${preview.layer.name}.png', image);
    });
  }

  Widget toolbar(double width) {
    final app = widget.app;
    final small = widget.small || width < 295;
    final loading = preview.pending;
    final frame = preview.frame;
    final byBlock =
        frame != null && showSurfaceMaterials(frame, materialOverride);
    final (rx, rz) = preview.target(selection?.box);
    final title = widget.detached
        ? selection == null
              ? widget.path
              : summary
        : preview.layer.title;
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: '${widget.path}   ·   $summary',
            child: label(title, size: 12, bold: true),
          ),
        ),
        if (preview.biome &&
            widget.embedded &&
            !small &&
            app.history?.current == widget.source)
          tool(
            'Save as template',
            () => app.saveTemplate(widget.path),
            icon: ArcaneIcon.save,
          ),
        for (final layer in preview.availableLayers)
          _Press(
            'Preview ${layer.title}',
            () => select(layer),
            active: layer == preview.layer,
            padding: 4,
            tip: layer == preview.layer && preview.retryable
                ? 'Retry ${layer.title}'
                : layer == GeographyLayer.terrain
                ? 'Open 3D terrain at r.$rx.$rz · Selection or map center'
                : layer.title,
            child: app.art(layer.icon),
          ),
        if (!small && frame?.waterMaterials != null)
          tool(
            byBlock ? 'Show water features' : 'Show surface materials',
            () => setState(() => materialOverride = !byBlock),
            active: byBlock,
            icon: ArcaneIcon.palette,
            padding: 4,
          ),
        if (!small && !preview.in3D && !layers)
          tool(
            'Measure preview',
            () => setState(() {
              measure = !measure;
              selection = null;
            }),
            active: measure,
            icon: ArcaneIcon.squareDashed,
            tip: 'Left-drag to measure · Middle-drag to pan · Right-click to clear',
          ),
        if (!small && width >= 380)
          tool('Next sample', preview.nextSeed, icon: ArcaneIcon.repeat),
        tool('Fit preview', reset, icon: ArcaneIcon.maximize, padding: 4),
        if (!small)
          tool(
            'Save preview PNG',
            loading || preview.retryable ? null : save,
            icon: ArcaneIcon.download,
            padding: 4,
          ),
        if (widget.small)
          tool(
            'Expand preview',
            () => app.setState(() => app.pane = 'Preview'),
            icon: ArcaneIcon.scan,
            padding: 4,
          ),
        if (widget.detached)
          tool(
            'Dock Preview',
            () => app.dock(widget.path),
            icon: ArcaneIcon.panelRight,
            padding: 4,
          )
        else if (!widget.embedded && !app.previewDetached)
          app.detachTool('Preview'),
      ],
    );
  }

  Widget surface(double width, double height) {
    final app = widget.app;
    final name = 'Preview of ${widget.path}';
    if ((preview.in3D && preview.terrain.area != null ||
            layers && preview.materialLayers != null) &&
        preview.error == null) {
      final camera = cameraKey;
      return _TerrainView(
        key: ValueKey((camera, fit)),
        area: layers ? null : preview.terrain.area,
        model: preview.materialLayers,
        live: layers ? null : preview.terrain,
        initial: layers ? null : preview.roofCut,
        savedCamera: app.resourceCameras[camera],
        saveCamera: (value) => app.resourceCameras[camera] = value,
        atlas: app.widget.atlas,
        height: height,
        caption: name,
        example: false,
        minimal: true,
        capture: (frame) => capture = frame,
        save: (bytes) => app.run(
          () => app.host.save(
            '${loadKey(widget.path).split('/').last}-${preview.layer.name}.png',
            bytes,
          ),
        ),
      );
    }
    final frame = preview.frame;
    if (frame == null || preview.error != null) {
      return _RegionLoader(
        preview.error ?? preview.status,
        height,
        failed: preview.error != null,
      );
    }
    final side = math.min(width, height);
    final request = frame.request;
    return Center(
      child: _FieldView(
        pixels(frame),
        name,
        side,
        side,
        (x: request.x, z: request.z, span: request.scale * request.size),
        preview.move,
        key: ValueKey((fit, preview.layer)),
        size: request.size,
        grid: app.grid && !widget.small,
        minSpan: 128,
        maxSpan: preview.layer == GeographyLayer.rivers ? 8192 : 32768,
        selection: selection?.box,
        select: measure
            ? (box) => setState(() {
                measuredFrame = frame;
                selection = box == null ? null : frame.measure(box);
              })
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, detached = widget.detached;
    final height = math.max(1.0, widget.height - (detached ? 35 : 64));
    return stack([
      Container(
        height: 34,
        color: app.paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: LayoutBuilder(builder: (_, b) => toolbar(b.maxWidth)),
      ),
      app.rule(),
      Container(
        height: height,
        color: app.paint.editor,
        child: LayoutBuilder(builder: (_, b) => surface(b.maxWidth, height)),
      ),
      if (!detached)
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            child: Tooltip(
              message: summary,
              child: label(summary, muted: true, size: 11),
            ),
          ),
        ),
    ], gap: 0);
  }
}
