part of 'studio.dart';

extension _Shell on _Studio {
  Widget shell(double w, double h) {
    final project = history != null && draft == null && choose == null;
    if (project) visits.record(this);
    final contentH = math.max(1.0, h - 64);
    final side =
        project &&
            !narrow &&
            showSide &&
            (tab != 'Maps' || !_tiles.containsKey(view))
        ? panelWidth
        : 0.0;
    if (history != null) live?.follow(pack, seed, cx, cz, link: previewLink);
    if (history != null && (windows.containsKey(_worldWindow) || windows.containsKey(_caveWindow))) {
      explorer?.follow(pack,seed,cx,cz,link:previewLink);
    }
    final dockMax = math.max(330.0,w - side - 475);
    final dock = math.min(w, paneWidth('Live region',(w * .34).clamp(360.0,740.0),330,dockMax));
    final split = live != null && !liveDetached && project && w - side - dock >= 475;
    final inner = w - side - (split ? dock : 0);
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
            height: 37,
            child: toolbar(w, project),
          ),
          Positioned(left: 0, right: 0, top: 37, height: 1, child: rule()),
          Positioned(
            left: side,
            top: 38,
            width: inner,
            height: contentH,
            child: content,
          ),
          if (live != null && !liveDetached)
            Positioned(
              left: project && !liveDetached ? w - dock : w,
              top: 38,
              width: dock,
              height: contentH,
              child: livePanel(live!, contentH),
            ),
          if (live!=null && !liveDetached && project && w>dock)
            Positioned(left:w-dock-3,top:38,width:6,height:contentH,
              child:resizeEdge((delta)=>setState((){
                paneWidths['Live region']=(paneWidth('Live region',dock,330,dockMax)-delta).clamp(330,dockMax);
              }),label:'Resize Live region')),
          if (project && (narrow ? mobileMenu : showSide)) ...[
            if (narrow)
              Positioned.fill(
                top: 38,
                bottom: 26,
                child: shade(() => setState(() => mobileMenu = false)),
              ),
            Positioned(
              left: 0,
              top: 38,
              width: panelWidth,
              height: contentH,
              child: Container(
                color: paint.navigation,
                child: Row(children: [
                  Expanded(child: sidebar(panelWidth - 1, contentH)),
                  Container(width: 1, height: contentH, color: paint.border),
                ]),
              ),
            ),
            if (!narrow)
              Positioned(
                left: panelWidth - 6,
                top: 38,
                width: 6,
                height: contentH,
                child: resizeEdge(
                  (dx) => setState(
                    () => sideWidth = (panelWidth + dx).clamp(200.0, w * .4),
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
          ...paneWindows(),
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
    final small = drawer == 'Theme';
    final wideDialog = drawer.isEmpty &&
        (dialogName == 'Object placement' || dialogName == 'Create biome');
    final width = math.min(
      w - 18,
      small
          ? 240.0
          : wideDialog ? 1040.0
          : dialogName == 'Agent access (MCP)' ? 530.0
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
          ? 148.0
          : wideDialog ? 720.0
          : dialogName == 'Agent access (MCP)' ? 390.0
          : searching
          ? 166.0 + 46 * searchRows.clamp(1, 10)
          : 664.0,
    );
    final inner = width - 26;
    final available = height - 54 - (message.isEmpty ? 0 : 46);
    return Positioned(
      key: ValueKey((drawer,dialogName)),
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
        : pack.key;
    return Container(
      color: paint.panel,
      padding: EdgeInsets.only(left:host.titleInset+8,right:8,top:4,bottom:5),
      child: Row(
        spacing: 4,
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
          if(project)
            tool('Projects',()=>navigate('Projects'),icon:ArcaneIcon.folderOpen,tip:'Return to projects'),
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
            Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
              tool('Refresh', () => renderMap(force:true), icon: ArcaneIcon.refreshCw, tip: 'Refresh map (R)'),
              tool('Reset zoom', resetMap, icon: ArcaneIcon.focus, tip: 'Reset zoom and center at 0, 0'),
              divider(),
              ...mapOverlays(),
            ]),
          ],
          if(project) ...[
            divider(),
            tool('Overview',()=>navigate('Overview'),icon:ArcaneIcon.layoutDashboard,active:tab=='Overview'),
            tool('History',()=>navigate('History'),icon:ArcaneIcon.history,active:tab=='History'),
          ],
          const Spacer(),
          if (project) ...[
            issueIndicator(),
            if (w >= 360)
              tool(
                'Search everywhere',
                searchProject,
                icon: ArcaneIcon.search,
                tip: 'Search everywhere (Ctrl or Command K)',
              ),
            if (w >= 760) divider(),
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
            if (w >= 760) divider(),
          ],
          if (!project || w>=460)
            tool('Theme', () => setState(() => drawer = 'Theme'),icon:ArcaneIcon.sunMoon),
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
              project ? status : widget.atlas.sourceLabel,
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
          if (generating && fraction != null && w > 620)
            label('${(fraction!.clamp(0,1)*100).round()}%',mono:true,size:11),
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
        ] else if (w > 540)
          label(
            host.hasEngine ? 'Local Iris engine' : 'Offline authoring',
            muted: true,
            size: 11,
          ),
        if(project)...[
          if (host.agent case final port?)
            tool('Agent access (MCP)', () => agentPanel(port),
                icon: ArcaneIcon.bot, active: port.active, height: 22,
                tip: 'Agent access (MCP) · ${port.status}'),
          if(w<460) tool('Theme',()=>navigate('Theme'),height:22,icon:ArcaneIcon.sunMoon),
          tool('Export dimension',()=>navigate('Export dimension'),height:22,icon:ArcaneIcon.download),
          tool('Shortcuts',()=>navigate('Shortcuts'),height:22,icon:ArcaneIcon.keyboard,tip:'Keyboard shortcuts (/)'),
        ],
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
      expandedSettings.remove(path);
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
      tab = name == 'Export dimension' ? 'Export' : name;
    });
  }

  bool shortcut(String key, bool command, bool shift) {
    if (!mounted) return false;
    if (key == 'MOUSEBACK' || key == 'MOUSEFORWARD') {
      return visits.move(this, key == 'MOUSEBACK' ? -1 : 1);
    }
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
        renderMap(force:true);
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
