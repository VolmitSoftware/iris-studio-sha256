part of 'studio.dart';

typedef _Location = ({
  List<dynamic> trail,
  String pane,
  String filter,
  String selected,
});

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

extension _WorkspaceTools on _Studio {
  void rememberEditor() {
    if (tab != 'Resources' || file == null) return;
    editors[path] = (
      trail: List.of(crumbs),
      pane: pane,
      filter: filter,
      selected: selectedKey,
    );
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
    if (target == path) {
      if (files.length == 1) {
        navigate('Overview');
      } else {
        returnToEditor(files[at > 0 ? at - 1 : 1]);
      }
    }
    setState(() {
      editors.remove(target);
      backStack.removeWhere((location) => location.path == target);
    });
  }

  Widget editorTabs(double width) {
    final files = editors.keys.where(pack.files.containsKey).toList();
    final slots = math.max(1, (width - 34) ~/ 162);
    final start = (files.indexOf(path) - slots + 1).clamp(0, files.length);
    final visible = files.skip(start).take(slots);
    return Container(
      color: paint.panel,
      height: 32,
      child: Row(
        children: [
          for (final file in visible)
            SizedBox(
              width: math.min(183, (width - 34) / visible.length),
              child: Stack(
                children: [
                  Container(
                    height: 32,
                    color: file == path ? paint.editor : paint.panel,
                    child: Row(
                      children: [
                        Expanded(
                          child: _Press(
                            'Switch to $file',
                            () => returnToEditor(file),
                            fill: true,
                            tip: file,
                            child: Row(
                              spacing: 6,
                              children: [
                                fileIcon(file),
                                Expanded(
                                  child: label(
                                    file.split('/').last,
                                    size: 12,
                                    bold: file == path,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        tool(
                          'Close $file',
                          () => closeEditor(file),
                          icon: ArcaneIcon.x,
                          padding: 4,
                          height: 22,
                        ),
                      ],
                    ),
                  ),
                  if (file == path)
                    Positioned(
                      left: 0,
                      bottom: 0,
                      right: 0,
                      height: 2,
                      child: Container(color: paint.accent),
                    ),
                ],
              ),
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
    final files = index.files;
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
        final recent = editors.keys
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
