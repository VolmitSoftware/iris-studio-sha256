part of 'studio.dart';

// File previews are keyed by pack path. These views have no backing file.
const _liveWindow = 'Live region',
    _caveWindow = 'Region caves',
    _worldWindow = '3D world';

/// Keep detached tools in this editor's widget tree. The host supplies a
/// second view, sharing the same draft, history and texture cache.
extension _Panes on _Studio {
  double paneWidth(String name, double initial, double low, double high) =>
      (paneWidths[name] ?? initial).clamp(low, math.max(low, high));

  Widget paneDivider(
    String name,
    double width,
    double height,
    double low,
    double high, {
    bool left = false,
  }) => Stack(
    children: [
      SizedBox(width: 6, height: height),
      Positioned(
        left: left ? 5 : 0,
        top: 0,
        width: 1,
        height: height,
        child: Container(color: paint.divider),
      ),
      Positioned.fill(
        child: resizeEdge(
          (delta) => setState(() {
            final current = paneWidth(name, width, low, high);
            paneWidths[name] = (current + (left ? delta : -delta)).clamp(
              low,
              math.max(low, high),
            );
          }),
          label: 'Resize $name',
        ),
      ),
    ],
  );

  void dockAll() {
    final open = windows.values.toList();
    windows.clear();
    noiseWindows.clear();
    waterWindows.clear();
    modelWindows.clear();
    for (final window in open) {
      window.close();
    }
  }

  Widget rowDivider(
    String name,
    double size,
    double min,
    double max, {
    bool bottom = false,
  }) => SizedBox(
    height: 6,
    child: Stack(
      children: [
        Positioned(left: 0, right: 0, top: 2, height: 1, child: rule()),
        Positioned.fill(
          child: Surface(
            null,
            0,
            6,
            'Resize $name',
            vertical: true,
            resize: (dy) => setState(() {
              final value = paneWidth(name, size, min, max);
              paneWidths[name] = (value + (bottom ? -dy : dy)).clamp(
                min,
                math.max(min, max),
              );
            }),
          ).widget(),
        ),
      ],
    ),
  );

  String get previewKey {
    if (tab == 'Tool' && view == 'Hydrology') return 'Hydrology/$path';
    final key=modelKey;
    if (key!=null && (modelWindows.containsKey(key) || view=='Palettes' ||
        (fileType=='structures' ? jigUI.textured : jigUI.model))) {
      return key;
    }
    return path;
  }
  bool get previewDetached => windows.containsKey(previewKey);

  void dock(String file) {
    waterWindows.remove(file);
    final monitor=modelWindows.remove(file);
    if(monitor!=null && modelKey==file) currentModel=monitor;
    noiseWindows.remove(file);
    final window = windows.remove(file);
    window?.close();
    if (mounted) setState(() {});
  }

  Widget detachTool(String name, {String? region}) => !host.canDetachRegion
      ? const SizedBox.shrink()
      : tool(
    'Pop out $name',
    () async {
      final file = region ?? previewKey;
      final target = path;
      final water = region==null && view=='Hydrology' && file!=target ? waterUI : null;
      final monitor = region==null && file==modelKey ? toolModel : null;
      final project = draftId;
      if (windows.containsKey(file) ||
          region == null && !pack.files.containsKey(target)) {
        return;
      }
      final window = host.createPaneWindow();
      if (window == null) return;
      window.onClose = () {
        if (mounted && windows[file] == window) {
          setState(() {
            windows.remove(file);
            noiseWindows.remove(file);
            waterWindows.remove(file);
            final closing=modelWindows.remove(file);
            if(closing!=null && modelKey==file) currentModel=closing;
          });
        }
      };
      try {
        if (await window.open(file, 760, (winHeight - 118).clamp(420, 760))) {
          if (!mounted ||
              history == null ||
              project != draftId ||
              file == _liveWindow && live == null ||
              windows.containsKey(file)) {
            window.close();
          } else {
            setState(() {
              windows[file] = window;
              if(water!=null) waterWindows[file]=water;
              if(monitor!=null) modelWindows[file]=monitor;
              if (file.startsWith('generators/') || file.startsWith('expressions/')) {
                noiseWindows[file] = noiseUI.file == file
                    ? noiseUI
                    : (_NoiseState()..seed = seed..selectFile(file));
              }
              if (region == _caveWindow) caveUI.region = false;
              if (tab == 'Resources' && path == file && pane == 'Preview') {
                pane = file.endsWith('.json') ? 'Settings' : 'File';
              }
            });
            if (region == _worldWindow && view == '3D world') {
              switchWorkspace(false);
            }
          }
          return;
        }
      } catch (_) {
        window.close();
      }
      if (mounted) {
        setState(
          () => message = 'Could not open $name. Check window permissions.',
        );
      }
    },
    icon: ArcaneIcon.externalLink,
    padding: 4,
  );

  Iterable<Widget> paneWindows() sync* {
    if (history == null) return;
    // Each view follows a file, even when its editor tab has been closed.
    for (final entry in windows.entries) {
      final file = entry.key, window = entry.value;
      final child = LayoutBuilder(
        builder: (_, bounds) {
          if (bounds.maxWidth < 1 || bounds.maxHeight < 40 || history == null) {
            return const SizedBox.shrink();
          }
          return Container(
            color: paint.editor,
            width: bounds.maxWidth,
            height: bounds.maxHeight,
            child:
                file == _caveWindow ||
                    file == _worldWindow ||
                    file == _liveWindow
                ? detachedTerrain(file, bounds.maxHeight)
                : modelWindows.containsKey(file)
                ? detachedModel(file,bounds.maxHeight)
                : waterWindows.containsKey(file)
                ? detachedWater(file,bounds.maxHeight)
                : noiseWindows.containsKey(file) && pack.files.containsKey(file)
                ? detachedNoise(noiseWindows[file]!, bounds.maxHeight)
                : _ResourcePreview(
                    this,
                    pack,
                    file,
                    seed,
                    bounds.maxHeight,
                    false,
                    detached: true,
                    key: ValueKey(file),
                  ),
          );
        },
      );
      yield Positioned(
        key: ValueKey(window),
        left: 0,
        top: 0,
        width: 0,
        height: 0,
        child: PlatformSlot(
          paneSlot,
          PaneContent(window, child),
          key: ValueKey(window),
          fallback: const SizedBox.shrink(),
        ),
      );
    }
  }

  Widget detachedTerrain(String name, double height) {
    final session = explorer!;
    final cave = name == _caveWindow;
    final area = cave ? session.area?.cavities : session.area;
    final input = session.input!;
    final title =
        '$name   ·   r.${input.x ~/ 32}.${input.z ~/ 32}   ·   ${session.error ?? session.status}';
    final dockButton = tool(
      'Dock $name',
      () => dock(name),
      icon: ArcaneIcon.panelRight,
    );
    if (area == null) {
      return stack([
        Container(
          height: 34,
          color: paint.panel,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Expanded(child: label(name, bold: true, size: 12)),
              dockButton,
            ],
          ),
        ),
        if (height > 132)
          _RegionLoader(
            session.error ?? session.status,
            height - 35,
            failed: session.error != null,
          ),
      ], gap: 0);
    }
    return _TerrainView(
      key: ValueKey(name),
      area: area,
      live: session,
      sideView: name == _liveWindow,
      atlas: widget.atlas,
      height: math.max(1, height - 35),
      caption: title,
      dock: dockButton,
      example: false,
      save: (bytes) => run(() async {
        await host.save(
          'r.${area.regionX}.${area.regionZ}${cave ? "-caves" : ""}.png',
          bytes,
        );
      }),
    );
  }
}
