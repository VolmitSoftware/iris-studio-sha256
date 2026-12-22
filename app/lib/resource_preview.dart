part of 'studio.dart';

extension _PreviewPane on _Studio {
  Widget resourcePreview(double height, {bool small = false}) =>
      _ResourcePreview(
        this,
        pack,
        path,
        seed,
        height,
        small,
        key: ValueKey('preview/$path/$small'),
      );
}

class _ResourcePreview extends StatefulWidget {
  final _Studio app;
  final Pack source;
  final String path;
  final int seed;
  final double height;
  final bool small;
  final bool detached, embedded;
  final String? previewRegion;
  const _ResourcePreview(
    this.app,
    this.source,
    this.path,
    this.seed,
    this.height,
    this.small, {
    this.detached = false,
    this.embedded = false,
    this.previewRegion,
    super.key,
  });
  @override
  State<_ResourcePreview> createState() =>
      path.startsWith('dimensions/') || path.startsWith('regions/') || path.startsWith('biomes/')
      ? _GeographyPreviewState()
      : _ResourcePreviewState();
}

class _ResourcePreviewState extends State<_ResourcePreview> {
  Timer? pending;
  ResourceImage? image;
  Pixels? objectFrame;
  String? problem;
  bool alternate = false;
  int turn = 0, fit = 0, variation = 0;
  _FieldArea? area;
  Object? noiseKey;
  LiveNoise? noise;
  NoiseInputs? inputs;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    queue();
  }

  @override
  void didUpdateWidget(_ResourcePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source && noise?.error != null) inputs = null;
    if (oldWidget.source != widget.source &&
            inputs?.matches(widget.source, widget.path) != true ||
        oldWidget.seed != widget.seed ||
        oldWidget.path != widget.path) {
      queue(delay: 180);
    }
  }

  @override
  void dispose() {
    pending?.cancel();
    noise?.dispose();
    super.dispose();
  }

  void queue({int delay = 0}) {
    pending?.cancel();
    final revision = ++generation;
    bool active() => mounted && generation == revision;
    final path = widget.path;
    if ((path.startsWith('generators/') || path.startsWith('expressions/')) &&
        widget.source.files.containsKey(path)) {
      if (inputs?.matches(widget.source, path) != true) {
        inputs = NoiseInputs(widget.app.inspector.index(widget.source), path);
      }
      if (noise == null && widget.app.host.hasEngine) {
        final worker = widget.app.host.createNoiseWorker();
        if (worker != null) noise = LiveNoise(worker, () => queue());
      }
      noise?.follow(widget.source, widget.seed + variation, NoiseRequest(
        path, size: widget.small ? 224 : 512,
        x: area?.x ?? 0, z: area?.z ?? 0, span: area?.span ?? 512,
      ), inputs: inputs);
    } else {
      inputs = null;
      noise?.dispose();
      noise = null;
    }
    pending = Timer(Duration(milliseconds: delay), () async {
      if (!active()) return;
      try {
        final app = widget.app;
        if (!widget.source.files.containsKey(widget.path)) {
          throw const FormatException(
            'Resource removed. Undo the deletion to restore this preview.',
          );
        }
        final key = (inputs ?? widget.source, widget.path, widget.seed, variation, area, widget.small);
        var samples = noise?.grid ?? (key == noiseKey ? image?.samples : null);
        if (inputs != null && (samples == null || samples.size == 96 && noise?.pending != true)) {
          final sketch = NoiseSketch(widget.source, app.noiseAtlas, widget.seed + variation);
          final request = NoiseRequest(path, size: noise?.pending == true ? 96 : widget.small ? 224 : 512,
            x: area?.x ?? 0, z: area?.z ?? 0, span: area?.span ?? 512);
          samples = await sketch.refine(request, active);
          if (!active()) return;
        }
        final result = ResourceRenderer(
          widget.source,
          app.widget.atlas,
          app.noiseAtlas,
          widget.seed + variation,
          turn: turn,
          alternate: alternate,
          small: widget.small,
          interactiveObjects: true,
          area: area,
          cachedNoise: samples,
          exactNoise: noise?.grid != null,
        ).render(widget.path);
        noiseKey = key;
        image = result;
        problem = null;
      } on FormatException catch (e) {
        problem = e.message;
      } catch (_) {
        problem = 'Check the values and linked files for this resource.';
      }
      if (problem != null) {
        image = null;
        if (noise?.pending == true) {
          problem = null;
        } else {
          problem = noise?.error ?? problem;
        }
      }
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, current = image, small = widget.small;
    final detached = widget.detached;
    final height = math.max(1.0, widget.height - (detached ? 35 : 76));
    final paint = StudioColors(context.isDark);
    final name = 'Preview of ${widget.path}';
    return stack([
      Container(
        height: detached ? 34 : 38,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Expanded(
              child: label(
                detached
                    ? widget.path
                    : current?.title ?? 'Preview',
                bold: true,
                size: 12,
              ),
            ),
            if (!small) ...[
              if (noise != null)
                Tooltip(
                  message: noise!.error ?? (noise!.pending
                      ? 'Sampling with Iris…'
                      : 'Sampled by the bundled Iris engine'),
                  child: label(noise!.error != null ? 'Sketch' :
                    noise!.pending ? 'Iris…' : 'Iris', size: 11, muted: true),
                ),
              if (widget.embedded && app.history?.current == widget.source)
                tool(
                  'Save as template',
                  () => app.saveTemplate(widget.path),
                  icon: ArcaneIcon.save,
                ),
              if (current?.alternate case final mode?)
                tool(mode, () {
                  alternate = !alternate;
                  queue();
                }),
              if (current != null && _varies(widget.path))
                tool('Next sample', () {
                  variation++;
                  queue();
                }, icon: ArcaneIcon.repeat),
              tool(
                'Fit preview',
                () {
                  app.resourceCameras.remove(widget.path);
                  setState(() => fit++);
                  if (area != null) {
                    area = null;
                    queue();
                  }
                },
                icon: ArcaneIcon.maximize,
                tip:
                    'Fit preview · Scroll to zoom · Left drag or arrows to pan${current?.object != null || current?.volume != null ? " · Right drag to rotate" : ""}',
              ),
              if (current != null && current.samples?.size != 96)
                tool(
                  'Save preview PNG',
                  () => app.run(() async {
                    final frame = objectFrame;
                    final interactive =
                        current.object != null || current.volume != null;
                    if (interactive && frame == null) return;
                    await app.host.save(
                      '${loadKey(widget.path).split("/").last}-preview.png',
                      interactive ? frame!.png() : current.png,
                    );
                  }),
                  icon: ArcaneIcon.download,
                ),
            ] else ...[
              tool(
                'Expand preview',
                () => app.setState(() => app.pane = 'Preview'),
                icon: ArcaneIcon.maximize,
              ),
            ],
            if (detached)
              tool(
                'Dock Preview',
                () => app.dock(widget.path),
                icon: ArcaneIcon.panelRight,
              )
            else if (!widget.embedded && !app.previewDetached)
              app.detachTool('Preview'),
          ],
        ),
      ),
      if (detached) app.rule(),
      Container(
        height: height,
        margin: EdgeInsets.symmetric(horizontal: detached ? 0 : 10),
        decoration: BoxDecoration(color: paint.editor, borderRadius: Radius.xs),
        child: current == null
            ? _RegionLoader(
                problem ?? 'Rendering…',
                height,
                failed: problem != null,
              )
            : current.object != null || current.volume != null
            ? _TerrainView(
                area: current.volume,
                savedCamera: app.resourceCameras[widget.path],
                saveCamera: (camera) =>
                    app.resourceCameras[widget.path] = camera,
                key: ValueKey((widget.path, fit, alternate)),
                model: current.object,
                atlas: app.widget.atlas,
                height: height,
                caption: name,
                example: false,
                minimal: true,
                capture: (frame) => objectFrame = frame,
                save: (bytes) => app.run(
                  () => app.host.save(
                    '${loadKey(widget.path).split("/").last}-preview.png',
                    bytes,
                  ),
                ),
              )
            : current.field != null
            ? LayoutBuilder(
                builder: (_, bounds) => _FieldView(
                  current.png,
                  name,
                  bounds.maxWidth,
                  height,
                  current.field!,
                  (next) {
                    area = next;
                    queue();
                  },
                  overscan: 1.3,
                  key: ValueKey(fit),
                ),
              )
            : TerrainFrame.png(
                current.png,
                height,
                name,
                (widget.path, fit),
                rotate: current.rotate
                    ? (d) {
                        turn = (turn + d) % 4;
                        queue();
                      }
                    : null,
              ).widget(),
      ),
      if (current != null && !detached)
        inset(
          Tooltip(
            message: current.caption,
            child: label(
              '${current.caption}${!small && _varies(widget.path) ? "   ·   Seed ${widget.seed + variation}" : ""}',
              muted: true,
              size: 12,
            ),
          ),
        ),
    ], gap: 0);
  }
}

bool _varies(String path) => const {
  'generators',
  'procedural',
  'jigsaw-pools',
  'structures',
  'caves',
  'snippet/generator',
  'snippet/generator-layer',
  'snippet/style',
  'snippet/decorator',
  'snippet/terrain-3d',
  'snippet/object-placer',
  'snippet/procedural-objects',
}.contains(Schemas.forPath(path));
