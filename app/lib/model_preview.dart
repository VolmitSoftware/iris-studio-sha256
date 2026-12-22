part of 'studio.dart';

/// A camera belongs to the author's view. Rebuilding the sample after edits
/// keeps its orientation and clipping planes, including across docking.
class _ModelPreview {
  SliceCamera? camera;
  Pixels? frame;

  Widget show(
    _Studio app,
    Model model,
    String name,
    double height, {
    int? initial,
  }) {
    if (model.voxels.isEmpty) {
      frame = null;
      return SizedBox(
        height: height,
        child: Center(child: hint('No visible blocks in this sample.')),
      );
    }
    return _TerrainView(
      key: ValueKey(this),
      model: model,
      atlas: app.widget.atlas,
      height: height,
      initial: initial,
      caption: name,
      minimal: true,
      example: false,
      savedCamera: camera,
      saveCamera: (value) => camera = value,
      capture: (image) => frame = image,
      save: (bytes) => app.run(() => app.host.save('$name.png', bytes)),
    );
  }

  Future<void> save(_Studio app, String file) async {
    final pixels = frame;
    if (pixels == null) throw const FormatException('No model to save.');
    await app.host.save(file, pixels.png());
  }
}

/// A detached tool follows one file and its chosen layer or assembly step.
/// Its source resolver takes the current pack even when the editor has moved
/// to another file. It must never capture the active editor's mutable state.
class _ModelMonitor extends _ModelPreview {
  final String file;
  _ModelMonitor(this.file);

  String name = '';
  Model? model;
  Pack? source;
  int? seed, cut;
  Model Function(Pack, int)? resolve;
  String? error;

  void bind(
    Pack pack,
    int worldSeed,
    String title,
    Model sample,
    Model Function(Pack, int) load, {
    int? initial,
  }) {
    if (model != sample) frame = null;
    source = pack;
    seed = worldSeed;
    name = title;
    resolve = load;
    model = sample;
    cut = initial;
    error = null;
  }

  Widget preview(_Studio app, double height) {
    if (source != app.pack || seed != app.seed) {
      source = app.pack;
      seed = app.seed;
      frame = null;
      model = null;
      error = null;
      try {
        if (!app.pack.files.containsKey(file)) {
          throw const FormatException(
            'This resource is missing from the draft.',
          );
        }
        model = resolve?.call(app.pack, app.seed);
      } on FormatException catch (e) {
        error = e.message;
      }
    }
    if (model == null) {
      return Center(child: hint(error ?? 'Choose a model to preview.'));
    }
    return show(app, model!, name, height, initial: cut);
  }
}

extension _ToolModels on _Studio {
  String? get modelKey {
    if (tab != 'Tool') return null;
    if (view == 'Palettes') return 'Palettes/$path';
    if (view.startsWith('Jigsaw') &&
        (fileType == 'structures' || fileType == 'jigsaw-pieces')) {
      return 'Jigsaw/$path';
    }
    return null;
  }

  _ModelMonitor get toolModel {
    final name = modelKey;
    if (name != null && modelWindows.containsKey(name)) {
      return modelWindows[name]!;
    }
    if (currentModel?.file != path ||
        modelWindows.containsValue(currentModel)) {
      currentModel = _ModelMonitor(path);
    }
    return currentModel!;
  }

  Widget detachedModel(String key, double height) {
    final monitor = modelWindows[key]!;
    return stack([
      Container(
        height: 34,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            Expanded(
              child: label(
                '${loadKey(monitor.file)}   /   ${monitor.name}',
                bold: true,
                size: 12,
              ),
            ),
            tool(
              'Save preview',
              () => run(
                () => monitor.save(
                  this,
                  '${loadKey(monitor.file).split("/").last}.png',
                ),
              ),
              icon: ArcaneIcon.download,
            ),
            tool('Dock Preview', () => dock(key), icon: ArcaneIcon.panelRight),
          ],
        ),
      ),
      if (height > 80) monitor.preview(this, height - 35),
    ], gap: 0);
  }
}
