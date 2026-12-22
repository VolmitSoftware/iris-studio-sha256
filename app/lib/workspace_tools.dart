part of 'studio.dart';

typedef _Location = ({
  List<dynamic> trail,
  String pane,
  String filter,
  String selected,
});

typedef _Visit = ({
  String tab,
  String view,
  String file,
  String pane,
  String trail,
  String filter,
  String selected,
});

/// Navigation is independent of the pack's undo journal. Keep the last
/// selection for each visit without adding a stop per typed character.
class _Visits {
  final entries = <_Visit>[];
  int cursor = -1;
  void clear() {
    entries.clear();
    cursor = -1;
  }

  void record(_Studio app) {
    final resource = app.tab == 'Resources';
    final tool = app.tab == 'Tool';
    final next = (
      tab: app.tab,
      view: tool || app.tab == 'Maps' ? app.view : '',
      file: resource || tool ? app.path : '',
      pane: resource ? app.pane : '',
      trail: resource ? jsonEncode(app.crumbs) : '',
      filter: resource ? app.filter : '',
      selected: resource ? app.selectedKey : '',
    );
    if (cursor >= 0) {
      final old = entries[cursor];
      if (old.tab == next.tab &&
          old.view == next.view &&
          old.file == next.file &&
          old.pane == next.pane &&
          old.trail == next.trail) {
        entries[cursor] = next;
        return;
      }
    }
    entries.length = cursor + 1;
    entries.add(next);
    if (entries.length > 200) entries.removeAt(0);
    cursor = entries.length - 1;
  }

  bool move(_Studio app, int step) {
    if (app.history == null ||
        app.busy ||
        app.dialog != null ||
        app.drawer.isNotEmpty ||
        app.choose != null ||
        app.draft != null) {
      return false;
    }
    for (int i = cursor + step; i >= 0 && i < entries.length; i += step) {
      final next = entries[i];
      if (next.file.isNotEmpty && !app.pack.files.containsKey(next.file)) {
        continue;
      }
      cursor = i;
      if (next.tab == 'Resources') {
        app.openResource(
          next.file,
          trail: jsonDecode(next.trail),
          section: next.pane,
          remember: false,
        );
        app.setState(() {
          app.filter = next.filter;
          app.selectedKey = next.selected;
        });
      } else if (next.tab == 'Maps' || next.tab == 'Tool') {
        app.showView(next.view);
        if (next.tab == 'Tool' && app.toolFiles.contains(next.file)) {
          app.selectToolFile(next.file);
        }
      } else if (next.tab == 'References') {
        app.showView('Pack references');
      } else {
        app.navigate(next.tab);
      }
      return true;
    }
    return false;
  }
}

class _SearchResult {
  final String _title, _detail;
  final SettingHit? setting;
  String get title => setting?.label ?? _title;
  String get detail {
    final value = setting?.value;
    if (value == null || value.isEmpty) return _detail;
    final short = value.length > 160 ? '${value.substring(0, 160)}…' : value;
    return '$_detail   ·   $short';
  }

  final Widget Function() icon;
  final void Function() open;
  const _SearchResult(
    this._title,
    this._detail,
    this.icon,
    this.open, {
    this.setting,
  });
}

class _FileTab extends StatefulWidget {
  final _Studio app;
  final String file;
  final bool active;
  final double width;
  const _FileTab(this.app, this.file, this.active, this.width, {super.key});
  @override
  State<_FileTab> createState() => _FileTabState();
}

class _FileTabState extends State<_FileTab> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final app = widget.app, file = widget.file, active = widget.active;
    final paint = StudioColors(context.isDark);
    void close() => app.closeEditor(file);
    final face = Container(
      width: widget.width,
      color: active
          ? paint.editor
          : hovered
          ? paint.hover
          : paint.panel,
      child: Stack(
        children: [
          Row(
            children: [
              Expanded(
                child: _Press(
                  'Switch to $file',
                  () => app.returnToEditor(file),
                  flat: true,
                  fill: true,
                  height: _editorHeader,
                  padding: 10,
                  child: Row(
                    spacing: 7,
                    children: [
                      app.fileIcon(file),
                      Expanded(
                        child: label(
                          file.split('/').last,
                          muted: !active && !hovered,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              tool(
                'Close $file',
                close,
                icon: ArcaneIcon.x,
                padding: 4,
                height: 22,
              ),
              const SizedBox(width: 6),
              Container(width: 1, height: _editorHeader, color: paint.divider),
            ],
          ),
          if (active)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: Container(color: paint.accent),
            ),
        ],
      ),
    );
    final trigger = PlatformSlot(
      editorTabSlot,
      EditorTabSurface(face, close, (value) {
        if (mounted && value != hovered) setState(() => hovered = value);
      }),
      fallback: face,
    );
    final files = app.editors.keys.toList();
    final at = files.indexOf(file);
    if (at < 0) return trigger;
    MenuItemAction closeGroup(String title, Iterable<String> group) {
      final targets = group.toSet();
      return MenuItemAction(
        label: title,
        disabled: targets.isEmpty,
        onSelect: () => app.closeEditors(targets, keep: file),
      );
    }
    return ArcaneContextMenu(
      trigger: trigger,
      items: [
        MenuItemAction(label: 'Close tab', onSelect: close),
        const MenuItemSeparator(),
        closeGroup('Close other tabs', files.where((name) => name != file)),
        closeGroup('Close tabs to the left', files.take(at)),
        closeGroup('Close tabs to the right', files.skip(at + 1)),
      ],
    );
  }
}

extension _WorkspaceTools on _Studio {
  void rememberEditor() {
    if (tab == 'Tool') lastToolFile = file;
    if (tab != 'Resources' || file == null) return;
    editors[path] = (
      trail: List.of(crumbs),
      pane: pane,
      filter: filter,
      selected: selectedKey,
    );
    recentEditors
      ..remove(path)
      ..add(path);
    trimEditors();
  }

  void trimEditors() {
    const limit = 15;
    if (editors.length <= limit) return;
    forgetEditors(recentEditors.take(editors.length - limit).toSet());
  }

  void forgetEditors(Set<String> files) {
    if (files.isEmpty) return;
    recentEditors.removeAll(files);
    for (final name in files) {
      editors.remove(name);
      expandedSettings.remove(name);
    }
    backStack.removeWhere((entry) => files.contains(entry.path));
  }

  void returnToEditor(String target) {
    if (tab == 'Resources' && target == path) return;
    final saved = editors[target];
    if (saved == null) {
      openResource(target);
      return;
    }
    openResource(
      target,
      trail: saved.trail,
      section: saved.pane,
      remember: false,
    );
    if (crumbs.length == saved.trail.length) {
      setState(() {
        filter = saved.filter;
        selectedKey = saved.selected;
      });
    }
  }

  void closeEditor(String target) {
    final files = editors.keys.where(pack.files.containsKey).toList();
    final at = files.indexOf(target);
    if (at < 0) return;
    final next = files.length == 1 ? null : files[at > 0 ? at - 1 : 1];
    closeEditors({target}, keep: next);
  }

  void closeEditors(Set<String> targets, {required String? keep}) {
    if (keep != null && !editors.containsKey(keep)) return;
    if (targets.contains(path)) {
      if (keep == null) {
        navigate('Overview');
      } else {
        returnToEditor(keep);
      }
    }
    setState(() => forgetEditors(targets));
  }

  Widget editorTabs(double width) {
    final files = editors.keys.where(pack.files.containsKey).toList();
    final slots = math.max(1, (width - 34) ~/ 142);
    final start = (files.indexOf(path) - slots + 1).clamp(0, files.length);
    final visible = files.skip(start).take(slots);
    final tabWidth = (width - 34) / visible.length;
    return Container(
      color: paint.panel,
      height: _editorHeader,
      child: Row(
        children: [
          for (final file in visible)
            _FileTab(
              this,
              file,
              file == path,
              math.min((82 + file.split('/').last.length * 7.3).clamp(122.0, 216.0), tabWidth),
              key: ValueKey(file),
            ),
          const Spacer(),
          tool(
            'Open editors',
            () => pickValue('Open editors', path, [
              for (final file in files)
                _Option(file, editors[file]!.pane, file),
            ], returnToEditor),
            icon: ArcaneIcon.chevronDown,
          ),
        ],
      ),
    );
  }

  void searchProject() {
    rememberEditor();
    final source = pack;
    final canSearchSchema =
        path.endsWith('.json') &&
        file != null &&
        widget.schemas.root(fileType).isNotEmpty;
    final files = index.visibleFiles;
    var term = '', scope = 'All', selected = 0;
    List<_SearchResult> results = [];
    void open(int index) {
      if (history?.current != source || index < 0 || index >= results.length) {
        return;
      }
      closePanel();
      results[index].open();
    }

    void update() {
      selected = 0;
      final query = ProjectSearch.normalize(term);
      final buckets = List.generate(8, (_) => <_SearchResult>[]);
      bool include(String group) => scope == 'All' || scope == group;
      if (include('Files')) {
        final recent = recentEditors
            .where(source.files.containsKey)
            .toList()
            .reversed;
        for (final name in query.isEmpty ? {...recent, ...files} : files) {
          final base = name.split('/').last;
          final title = base.replaceFirst(RegExp(r'\.[^.]+$'), '');
          var score = query.isEmpty
              ? (editors.containsKey(name) ? 0 : 4)
              : ProjectSearch.rank(title, query);
          if (score < 0 && ProjectSearch.normalize(name).contains(query)) {
            score = 3;
          }
          if (score < 0) continue;
          buckets[score].add(
            _SearchResult(
              base,
              name,
              () => fileIcon(name),
              () => returnToEditor(name),
            ),
          );
        }
      }
      if (include('Actions')) {
        void add(
          String name,
          String group,
          Widget Function() icon,
          void Function() run,
        ) {
          final score = ProjectSearch.rank(name, query);
          if (score >= 0) {
            buckets[score].add(_SearchResult(name, group, icon, run));
          }
        }

        for (final item in _views) {
          add(
            item.name,
            '${item.group}   /   ${item.key}',
            () => art(item.icon),
            () => showView(item.name),
          );
        }
        for (final name in [
          'Overview',
          'New resource',
          'History',
          'Export dimension',
          'Shortcuts',
          'Theme',
        ]) {
          add(name, 'Project', () => art('file'), () => navigate(name));
        }
        add(
          'World settings',
          source.dimension,
          () => art('world-3d'),
          () => openResource(source.dimension),
        );
        add(
          'My templates',
          'Project',
          () => art('objects'),
          () => templateLibrary(),
        );
      }
      if (include('Settings') && query.isNotEmpty) {
        for (final row in projectSearch.find(source, files, term)) {
          final hit = row.hit, file = row.file;
          buckets[2 + row.rank].add(
            _SearchResult('', file, () => fileIcon(file), () {
              final trail = List.of(hit.steps);
              final key = trail.removeLast();
              openResource(file, trail: trail);
              setState(() {
                selectedKey = '$key';
                filter = '$key';
              });
            }, setting: hit),
          );
        }
      }
      results = buckets.expand((items) => items).toList();
      searchRows = results.length;
    }

    update();
    panel('Search everywhere', (w, h) {
      const rowHeight = 46.0;
      final height = math.max(rowHeight, h - 112);
      final page = math.max(1, height ~/ rowHeight);
      moveSearch = (int step) {
        if (results.isNotEmpty) {
          setState(
            () => selected = (selected + step).clamp(0, results.length - 1),
          );
        }
      };
      return stack([
        searchBox(
          'Search files, settings and actions',
          term,
          (value) => setState(() {
            term = value;
            update();
          }),
          autofocus: true,
          onSubmitted: (_) => open(selected),
        ),
        bar([
          for (final name in ['All', 'Files', 'Settings', 'Actions'])
            tool(
              name,
              () => setState(() {
                scope = name;
                update();
              }),
              active: scope == name,
              tab: true,
              padding: 7,
            ),
          if (scope == 'Settings' && canSearchSchema)
            tool(
              'Available keys',
              () {
                closePanel();
                openResource(path);
                searchNested(initial: term);
              },
              icon: w < 420 ? ArcaneIcon.plus : null,
              tip: 'Search optional settings in $path',
            ),
        ], gap: 1),
        rule(),
        if (results.isEmpty)
          hint(
            term.trim().isEmpty
                ? 'Enter a key, setting path or value in this project.'
                : 'No matches. Try a file name, setting key or value.',
          )
        else
          ListView.builder(
            key: ValueKey('project-$scope-$term'),
            height: height,
            itemExtent: rowHeight,
            itemCount: results.length,
            scrollTop: (selected ~/ page) * page * rowHeight,
            itemBuilder: (_, i) {
              final hit = results[i];
              return _Press(
                'Open ${hit.title} in ${hit.detail}',
                () => open(i),
                tip: '${hit.title}   ·   ${hit.detail}',
                fill: true,
                active: i == selected,
                height: 44,
                child: Row(
                  spacing: 9,
                  children: [
                    hit.icon(),
                    Expanded(
                      child: stack([
                        label(hit.title, bold: i == selected),
                        label(hit.detail, size: 11, muted: true),
                      ], gap: 1),
                    ),
                    if (i == selected) label('↵', muted: true),
                  ],
                ),
              );
            },
          ),
        if (results.isNotEmpty)
          label(
            '${results.length} ${results.length == 1 ? 'match' : 'matches'}    ↑ ↓ Select    Enter Open    Esc Close',
            size: 11,
            muted: true,
          ),
      ], gap: 5);
    });
    host.focusProjectSearch();
  }
}
