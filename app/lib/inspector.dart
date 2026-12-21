part of 'studio.dart';

/// A tool edits the same resource bytes, history and links as Settings.
/// Resolve the owner again for every edit, including delayed blur events.
extension _Inspector on _Studio {
  void mutate(void Function(Json document) apply, {String? resource}) {
    final target = resource ?? path;
    if (history == null || !pack.files.containsKey(target)) return;
    try {
      final doc = pack.read(target);
      apply(doc);
      final next = pack.write(target, doc);
      change(() => history!.edit(next));
    } catch (error) {
      setState(() => message = error.toString());
    }
  }

  Widget inspectorField(
    String name,
    dynamic value,
    void Function(dynamic) write, {
    String? title,
    bool decimal = false,
    num? min,
    num? max,
    double width = 98,
    bool inline = true,
  }) {
    final field = _Scalar(
      key: ValueKey('$path/$name'),
      name: name,
      value: value,
      schema: {
        'type': decimal ? 'number' : Schemas.kind(value),
        'minimum': ?min,
        'maximum': ?max,
      },
      write: write,
    );
    final caption = label(title ?? name, size: 12, muted: true);
    if (!inline) return stack([caption, field], gap: 3);
    return Row(
      spacing: 6,
      children: [
        SizedBox(width: width, child: caption),
        Expanded(child: field),
      ],
    );
  }

  void selectAsset(
    String title,
    Iterable<String> choices,
    String selected,
    void Function(String) onSelect,
  ) => pickValue(title, selected, [
    for (final file in choices)
      _Option(file, '${index.usedBy[file]?.length ?? 0} references', file),
  ], onSelect);

  /// Both hosts use the same inspector layout, stacking it below the
  /// preview on screens that cannot fit the two columns.
  Widget splitView(
    double w,
    double h,
    Widget scene,
    Widget inspector, {
    double width = 326,
    String? id,
    double minScene = 320,
  }) {
    final side = math.min(width, w * .49);
    final key = id ?? '$view-$path';
    if (w < minScene + side || side < 278) {
      return scroll(
        stack([
          scene,
          Container(color: paint.panel, child: inset(inspector, x: 10, y: 10)),
        ], gap: 0),
        h,
        id: 'narrow-$key',
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: scroll(scene, h, id: 'scene-$key')),
        Container(color: paint.divider, width: 1, height: h),
        Container(
          color: paint.panel,
          width: side,
          height: h,
          child: scroll(
            inset(inspector, x: 12, y: 10),
            h,
            id: 'inspector-$key',
          ),
        ),
      ],
    );
  }

  List<String> get toolFiles => [
    for (final type in _toolTypes[view] ?? const <String>[])
      ...?index.byType[type],
  ];

  void selectToolFile(String file) {
    if (generating) cancelGeneration();
    setState(() {
      path = file;
      crumbs.clear();
      pane = 'Design';
      mobileMenu = false;
      viewError = message = filter = selectedKey = '';
      replay?.cancel();
      if (galleryPath != file) {
        models = [];
        galleryPath = '';
        objectUI.materialQuery = objectUI.material = '';
      }
    });
  }

  Widget toolBrowser(double w, double h) {
    final files = toolFiles
        .where(
          (file) => file.toLowerCase().contains(query.trim().toLowerCase()),
        )
        .toList();
    final types = _toolTypes[view]!.where((t) => !t.contains('/')).toList();
    void create() {
      if (types.length == 1) {
        newResource(type: types.first);
      } else {
        pickValue('New resource in $view', '', [
          for (final type in types) _Option(type),
        ], (type) => newResource(type: type));
      }
    }

    return stack([
      rule(),
      Row(
        spacing: 3,
        children: [
          Expanded(
            child: searchBox(
              'Search $view',
              query,
              (s) => setState(() => query = s),
            ),
          ),
          tool('New in $view', create, icon: ArcaneIcon.plus),
        ],
      ),
      if (files.isNotEmpty)
        ListView.builder(
          key: ValueKey('files-$view-$query'),
          height: math.max(1, h - 76),
          itemCount: files.length,
          itemExtent: 28,
          itemBuilder: (_, i) {
            final file = files[i];
            return rowItem(
              file,
              () => selectToolFile(file),
              active: path == file,
              text:
                  view == 'Entities and loot' ||
                      view == 'Geography' ||
                      view == 'Blocks and mods'
                  ? file.substring(0, file.length - 5)
                  : view == 'Image maps'
                  ? '${loadKey(file)}.${file.split(".").last}'
                  : loadKey(file),
              leading: fileIcon(file),
              tip: file,
            );
          },
        )
      else
        SizedBox(
          height: math.max(1, h - 76),
          child: inset(
            hint(query.isEmpty ? 'Create a resource with +.' : 'No matches.'),
          ),
        ),
      inset(
        label(
          '${files.length} ${files.length == 1 ? 'resource' : 'resources'}',
          muted: true,
          size: 11,
        ),
        x: 7,
        y: 2,
      ),
    ], gap: 4);
  }

  Widget toolPicker(double w) => Container(
    color: paint.panel,
    height: 37,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    child: Row(
      spacing: 4,
      children: [
        art(_views.firstWhere((v) => v.name == view).icon),
        Expanded(
          child: _Press(
            'Choose $view resource',
            () =>
                selectAsset('Select resource', toolFiles, path, selectToolFile),
            fill: true,
            child: Row(
              spacing: 5,
              children: [
                Expanded(child: label(loadKey(path), bold: true)),
                ArcaneIcon.chevronDown(size: IconSize.xs),
              ],
            ),
          ),
        ),
        if (previewInHeader) ...[
          previewConnection(compact: w < 630, maps: view == 'Hydrology'),
          if (w >= 600) divider(),
        ],
        if (w >= 600)
          tool('References', () => openResource(path, section: 'References')),
        tool('Settings', () => openResource(path)),
        tool(
          'Manage resource',
          () => manageResource(false),
          icon: ArcaneIcon.ellipsis,
        ),
      ],
    ),
  );
}
