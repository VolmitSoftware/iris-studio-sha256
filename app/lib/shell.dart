part of 'studio.dart';

extension _Shell on _Studio {
  Widget shell(double w, double h) {
    final project = history != null && draft == null && choose == null;
    final contentH = math.max(1.0, h - 64);
    final side =
        project &&
            !narrow &&
            showSide &&
            (tab != 'Maps' || !_tiles.containsKey(view))
        ? panelWidth
        : 0.0;
    final inner = w - side;
    final Widget content = switch ((choose != null, draft != null, project)) {
      (true, _, _) => blocks(w, contentH),
      (_, true, _) => wizard(w, contentH),
      (_, _, true) => workspace(inner, contentH),
      _ => welcome(w, contentH),
    };
    return Container(
      width: w,
      height: h,
      color: paint.editor,
      child: Stack(
        clipOverflow: true,
        children: [
          SizedBox(width: w, height: h),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 38,
            child: toolbar(w, project),
          ),
          Positioned(
            left: side,
            top: 38,
            width: inner,
            height: contentH,
            child: content,
          ),
          if (project && (narrow ? mobileMenu : showSide)) ...[
            if (narrow)
              Positioned.fill(
                top: 38,
                bottom: 26,
                child: shade(() => setState(() => mobileMenu = false)),
              ),
            Positioned(
              left: 6,
              top: 44,
              width: panelWidth - 12,
              height: contentH - 12,
              child: island(sidebar(panelWidth - 20, contentH - 20)),
            ),
            if (!narrow)
              Positioned(
                left: panelWidth - 6,
                top: 38,
                width: 6,
                height: contentH,
                child: resizeEdge(
                  (dx) => setState(
                    () => sideWidth = (sideWidth + dx).clamp(200.0, w * .4),
                  ),
                ),
              ),
          ],
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 26,
            child: footer(w, project),
          ),
          if (message.isNotEmpty && dialog == null && drawer.isEmpty)
            Positioned(
              right: 8,
              bottom: 32,
              width: math.min(w - 16, 540),
              child: island(
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: inset(
                        label(message, wrap: true, selectable: true),
                      ),
                    ),
                    tool(
                      'Dismiss',
                      () => setState(() => message = ''),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                ),
                border: true,
              ),
            ),
          if (drawer.isNotEmpty || dialog != null) ...[
            Positioned.fill(child: shade(closePanel)),
            overlay(w, h),
          ],
        ],
      ),
    );
  }

  Widget shade(void Function() fn) => OnGesture.press(
    action: fn,
    child: Container(color: const Color(0x65000000)),
  );
  void closePanel() => setState(() {
    drawer = '';
    dialog = null;
    dialogName = '';
    moveSearch = null;
    message = '';
  });
  void panel(String name, Widget Function(double, double) builder) =>
      setState(() {
        drawer = '';
        dialogName = name;
        dialog = builder;
        message = '';
        mobileMenu = false;
      });

  Widget overlay(double w, double h) {
    final small = drawer == 'Theme' || drawer == 'Menu';
    final width = math.min(
      w - 18,
      small
          ? 240.0
          : drawer == 'Shortcuts'
          ? 500.0
          : 680.0,
    );
    final searching = drawer.isEmpty && dialogName == 'Search everywhere';
    final draftPanel =
        drawer.isEmpty &&
        (dialogName == 'Unsaved draft' || dialogName == 'Saving draft');
    final height = math.min(
      h - 24,
      draftPanel
          ? (dialogName == 'Saving draft' ? 155.0 : 394.0)
          : small
          ? (drawer == 'Theme' ? 148.0 : 358.0)
          : searching
          ? 166.0 + 46 * searchRows.clamp(1, 10)
          : 664.0,
    );
    final inner = width - 26;
    final available = height - 54 - (message.isEmpty ? 0 : 46);
    return Positioned(
      top: small
          ? 38
          : searching
          ? math.min(h * .12, (h - height) / 2)
          : (h - height) / 2,
      left: small ? w - width - 9 : (w - width) / 2,
      width: width,
      height: height,
      child: island(
        stack([
          Row(
            children: [
              Expanded(
                child: inset(
                  heading(drawer.isEmpty ? dialogName : drawer),
                  x: 8,
                  y: 0,
                ),
              ),
              tool('Close', closePanel, icon: ArcaneIcon.x),
            ],
          ),
          rule(),
          if (message.isNotEmpty)
            SizedBox(height: 42, child: scroll(label(message, wrap: true), 42)),
          inset(
            switch (drawer) {
              'Theme' => stack([
                for (final mode in ['Match system', 'Light', 'Dark'])
                  rowItem(
                    mode,
                    () {
                      setState(() => look = mode);
                      unawaited(
                        host.write('appearance', mode).catchError((
                          Object error,
                        ) {
                          if (mounted) {
                            setState(
                              () => message = 'Could not save theme. $error',
                            );
                          }
                        }),
                      );
                      closePanel();
                    },
                    active: mode == look,
                    trailing: mode == look
                        ? ArcaneIcon.check(size: IconSize.sm)
                        : null,
                  ),
              ], gap: 0),
              'Shortcuts' => scroll(
                stack([
                  for (final entry in _views)
                    rowItem(
                      entry.name,
                      () {
                        closePanel();
                        showView(entry.name);
                      },
                      leading: art(entry.icon),
                      trailing: keycap(entry.key),
                    ),
                  hint(
                    'R refreshes the map. G toggles the grid. S toggles shading. B toggles borders and W toggles water.',
                  ),
                  hint(
                    'Use Ctrl or Command with K to search the project, Z to undo, Shift Z to redo, S to open Export, E for world settings and F to find nested settings. Escape closes a panel.',
                  ),
                ], gap: 1),
                available,
              ),
              'Menu' => scroll(
                stack([
                  if (narrow)
                    rowItem(
                      advanced ? 'Switch to Guided' : 'Switch to Advanced',
                      () {
                        closePanel();
                        setState(() => advanced = !advanced);
                      },
                    ),
                  for (final name in [
                    if (session != null) 'Server snapshot',
                    'Search everywhere',
                    'Overview',
                    'Resources',
                    'Views',
                    if (host.hasStudioWindow) studioLabel,
                    'New resource',
                    'History',
                    'Export dimension',
                    'Shortcuts',
                    'Theme',
                    'Projects',
                  ])
                    rowItem(name, () {
                      closePanel();
                      navigate(name);
                    }),
                ], gap: 1),
                available,
              ),
              _ => dialog!(inner, available),
            },
            x: 7,
            y: 0,
          ),
        ], gap: 4),
        border: true,
      ),
    );
  }

  Widget toolbar(double w, bool project) {
    final isMap = project && tab == 'Maps';
    final name = choose != null
        ? 'Blocks'
        : draft != null
        ? 'New dimension'
        : !project
        ? 'Iris Studio'
        : isMap || tab == 'Tool'
        ? view
        : pack.key;
    return Container(
      color: paint.panel,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(
        spacing: 1,
        children: [
          if (project)
            tool(
              'Toggle sidebar',
              () => setState(() {
                if (narrow) {
                  mobileMenu = !mobileMenu;
                } else {
                  showSide = !showSide;
                }
              }),
              icon: ArcaneIcon.panelLeft,
            ),
          if (!project || w >= 600)
            Container(
              constraints: BoxConstraints(
                maxWidth: project ? math.min(200, w * .19) : w * .45,
              ),
              padding: const EdgeInsets.only(left: 6, right: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (!project) art('world-3d', size: 18),
                  Flexible(child: label(name, size: 14, bold: true)),
                ],
              ),
            ),
          if (project && w >= 940 && isMap && _tiles.containsKey(view)) ...[
            tool('Refresh', renderMap, tip: 'Refresh map (R)'),
            tool('Reset zoom', resetMap),
            tool('Grid', () => setState(() => grid = !grid), active: grid),
            divider(),
            tool('Shading', () => toggleOverlay('S'), active: shading),
            tool('Borders', () => toggleOverlay('B'), active: borders),
            if (view == 'Biomes')
              tool('Water', () => toggleOverlay('W'), active: water),
          ] else if (project && !narrow) ...[
            for (final label in ['Overview', 'Resources', 'Views', 'History'])
              tool(
                label,
                () => navigate(label),
                tab: true,
                active: label == tab || label == 'Views' && isMap,
              ),
          ] else if (project) ...[
            tool(
              'Resources',
              () => navigate('Resources'),
              active: tab == 'Resources',
              padding: 6,
            ),
            tool('Views', () => navigate('Views'), active: isMap, padding: 6),
          ],
          const Spacer(),
          if (project) ...[
            if (w >= 360)
              tool(
                'Search everywhere',
                searchProject,
                icon: ArcaneIcon.search,
                tip: 'Search everywhere (Ctrl or Command K)',
              ),
            if (host.hasStudioWindow && w >= 1210)
              tool(
                studioLabel,
                busy ? null : launchStudio,
                tip: 'Open the original Iris Studio inspectors on a temporary copy of this draft',
              ),
            if (isMap && w >= 1050)
              tool('World settings', () => openResource(pack.dimension)),
            tool(
              'Undo',
              history!.canUndo ? () => revision(-1) : null,
              icon: ArcaneIcon.undo2,
            ),
            tool(
              'Redo',
              history!.canRedo ? () => revision(1) : null,
              icon: ArcaneIcon.redo2,
            ),
            if (!narrow)
              tool(
                advanced ? 'Advanced' : 'Guided',
                () => setState(() => advanced = !advanced),
                tip: advanced
                    ? 'Use suggested ranges and presets'
                    : 'Show exact paths and full ranges',
              ),
            if (w > 880)
              tool('Export dimension', () => navigate('Export dimension')),
          ],
          if (!project || w >= 860)
            tool('Theme', () => setState(() => drawer = 'Theme')),
          if (project && w >= 1230)
            tool('Shortcuts', () => setState(() => drawer = 'Shortcuts')),
          if (project)
            tool(
              'Project menu',
              () => setState(() => drawer = 'Menu'),
              icon: ArcaneIcon.ellipsis,
            ),
        ],
      ),
    );
  }

  Widget footer(double w, bool project) => Container(
    color: paint.panel,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      spacing: 10,
      children: [
        if (!generating || w > 620)
          Expanded(
            child: label(
              project ? status : 'Iris Studio',
              muted: true,
              size: 11,
            ),
          ),
        if (generating || busy) ...[
          Expanded(
            flex: 2,
            child: label(
              generating
                  ? '$activity  ·  ${watch.elapsed.inSeconds}s'
                  : 'Opening or saving files…',
              size: 11,
            ),
          ),
          if (w > 620)
            SizedBox(
              width: 120,
              child: ProgressBar(
                value: fraction ?? 0,
                indeterminate: fraction == null,
                height: 4,
                indicatorColor: paint.accent.value,
                trackColor: paint.border.value,
                label: activity,
              ),
            ),
          if (generating)
            tool('Cancel', () => setState(cancelGeneration), height: 22),
        ] else if (project) ...[
          if (previewLink != null || previewShare != null)
            tool('End preview link', disconnectPreview, height: 22),
          if (session != null) tool('Server snapshot', serverPanel, height: 22),
          if (hover.isNotEmpty && tab == 'Maps' && w > 560)
            Expanded(flex: 2, child: label(hover, size: 11)),
          if (draftFailure != null)
            tool('Unsaved', () => recoverDraft(leaving: false), height: 22)
          else if (w > 760)
            label(
              dirty ? 'Saving draft…' : 'Draft saved',
              muted: true,
              size: 11,
            ),
          if (tab == 'Maps' && w > 540)
            label('X $mapX   Z $mapZ', size: 11, mono: true),
          tool('Export', () => navigate('Export dimension'), height: 22),
        ] else if (w > 540)
          label(
            host.hasEngine ? 'Local Iris engine' : 'Offline authoring',
            muted: true,
            size: 11,
          ),
      ],
    ),
  );

  void revision(int delta) => change(() {
    if (delta < 0) {
      history!.undo();
    } else {
      history!.redo();
    }
    crumbs.clear();
    selectedKey = '';
    filter = '';
    drawer = '';
    dialog = null;
  });

  void navigate(String name) {
    rememberEditor();
    if (name == 'Search everywhere') {
      searchProject();
      return;
    }
    if (name == 'Server snapshot') {
      serverPanel();
      return;
    }
    if (name == studioLabel) {
      launchStudio();
      return;
    }
    if (name == 'Views') {
      showView(view);
      return;
    }
    if (name == 'Resources') {
      returnToEditor(file ?? pack.dimension);
      return;
    }
    if (name == 'New resource') {
      newResource();
      return;
    }
    if (name == 'Theme' || name == 'Shortcuts') {
      setState(() => drawer = name);
      return;
    }
    if (name == 'Projects') {
      returnToProjects();
      return;
    }
    setState(() {
      mobileMenu = false;
      message = '';
      sideViews = false;
      tab = name == 'Export dimension' ? 'Export' : name;
    });
  }

  bool shortcut(String key, bool command, bool shift) {
    if (!mounted) return false;
    if (key == 'ESCAPE') {
      if (drawer.isNotEmpty || dialog != null) {
        closePanel();
      } else if (choose != null) {
        setState(() => choose = null);
      } else if (mobileMenu) {
        setState(() => mobileMenu = false);
      } else if (crumbs.isNotEmpty && tab == 'Resources') {
        up();
      } else if (highlighted != null && tab == 'Maps' && !generating) {
        highlight(null);
      } else if (generating) {
        setState(cancelGeneration);
      } else {
        return false;
      }
      return true;
    }
    if (dialogName == 'Search everywhere' &&
        dialog != null &&
        moveSearch != null) {
      final arrow = key.replaceAll(' ', '');
      if (arrow == 'ARROWUP' || arrow == 'ARROWDOWN') {
        moveSearch!(arrow == 'ARROWUP' ? -1 : 1);
        return true;
      }
    }
    if (history == null ||
        draft != null ||
        choose != null ||
        drawer.isNotEmpty ||
        dialog != null) {
      return false;
    }
    if (command) {
      if (key == 'K') {
        searchProject();
        return true;
      }
      if (key == 'Z') {
        revision(shift ? 1 : -1);
        return true;
      }
      if (key == 'Y') {
        revision(1);
        return true;
      }
      if (key == 'F' && tab == 'Resources' && path.endsWith('.json')) {
        searchNested();
        return true;
      }
      if (key == 'E') {
        openResource(pack.dimension);
        return true;
      }
      if (key == 'S') {
        navigate('Export dimension');
        return true;
      }
      return false;
    }
    if (key == '/') {
      navigate('Shortcuts');
      return true;
    }
    final chosen = _views.where((v) => v.key == key).firstOrNull;
    if (chosen != null) {
      showView(chosen.name);
      return true;
    }
    if (tab == 'Maps') {
      if (key == 'G') {
        setState(() => grid = !grid);
        return true;
      }
      if (key == 'R') {
        renderMap();
        return true;
      }
      if (['S', 'B', 'W'].contains(key)) {
        toggleOverlay(key);
        return true;
      }
    }
    return false;
  }
}
