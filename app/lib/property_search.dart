part of 'studio.dart';

extension _PropertySearch on _Studio {
  void searchNested({String? initial}) {
    if (file == null || !path.endsWith('.json')) return;
    final schemas = widget.schemas;
    dynamic doc;
    try {
      doc = jsonDecode(utf8.decode(pack.files[path]!));
    } on FormatException {
      setState(() => message = 'Open a readable JSON resource first.');
      return;
    }
    var term = initial ?? filter.trim();
    var setOnly = false;
    final catalog = SettingPath.discover(schemas, fileType, doc, from: crumbs);
    final start = List.of(crumbs);
    void open(SettingPath entry) {
      try {
        final trail = [...entry.steps]..removeLast();
        if (entry.buildsParents) {
          final after = entry.create(schemas, fileType, doc, index.firstKey);
          change(() => history!.edit(pack.write(path, after)));
        }
        closePanel();
        setState(() {
          crumbs
            ..clear()
            ..addAll(trail);
          selectedKey = entry.key;
          allKeys = true;
          filter = entry.key;
          pane = 'Settings';
          if (entry.buildsParents) {
            message =
                'Created ${entry.label} with its initial value. Undo removes the new branch.';
          }
        });
      } on FormatException catch (e) {
        setState(() => message = e.message);
      }
    }

    panel('Find nested settings', (width, height) {
      final found = SettingPath.search(catalog, term, setOnly: setOnly);
      return stack([
        searchBox(
          'Search keys, paths and values',
          term,
          (s) => setState(() => term = s),
          autofocus: true,
        ),
        Row(
          children: [
            Expanded(
              child: label(
                '${found.length} matches in ${start.isEmpty ? path : start.join(" › ")}',
                size: 12,
                muted: true,
              ),
            ),
            tool(
              'All keys',
              () => setState(() => setOnly = false),
              active: !setOnly,
            ),
            tool(
              'Set only',
              () => setState(() => setOnly = true),
              active: setOnly,
            ),
          ],
        ),
        rule(),
        if (found.isEmpty)
          hint(
            'No matching settings in this branch. Return to Root to search the whole resource.',
          )
        else
          ListView.builder(
            key: ValueKey('search-$term-$setOnly'),
            itemExtent: 54,
            itemCount: found.length,
            height: math.max(24, height - 106),
            itemBuilder: (_, i) {
              final row = found[i];
              final short = row.exists
                  ? summary(row.value)
                  : Schemas.description(row.schema);
              final action = row.buildsParents ? 'Add path' : 'Locate';
              return _Press(
                '$action ${row.label}',
                () => open(row),
                fill: true,
                height: 52,
                tip: row.label,
                padding: 6,
                child: Row(
                  spacing: 8,
                  children: [
                    if (row.exists)
                      fileIcon(path)
                    else
                      ArcaneIcon.plus(size: IconSize.sm),
                    Expanded(
                      child: stack([
                        label(row.label, mono: true, size: 12),
                        label(
                          '${row.schema["x-label"]}   ·   ${row.exists ? "Set" : "Available"}   $short',
                          muted: true,
                          size: 11,
                        ),
                      ], gap: 4),
                    ),
                    label(action, color: paint.link, size: 12),
                  ],
                ),
              );
            },
          ),
      ], gap: 6);
    });
  }
}
