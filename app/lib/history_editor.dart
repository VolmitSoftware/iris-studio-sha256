part of 'studio.dart';

extension _HistoryEditor on _Studio {
  void nameRevision(Pack version) {
    var name = journal.named[version] ?? '';
    panel(
      'Name version',
      (w, h) => scroll(
        stack([
          TextInput(
            label: 'Version name',
            value: name,
            placeholder: 'Before changing the coast',
            onChanged: (v) => setState(() => name = v),
          ),
          hint(
            'Named versions remain available if you undo an edit and start a different revision.',
          ),
          bar([
            action(
              'Save version',
              name.trim().isEmpty
                  ? null
                  : () {
                      journal.named[version] = name.trim();
                      closePanel();
                      persist();
                    },
              primary: true,
            ),
            if (journal.named.containsKey(version) &&
                history!.versions.contains(version))
              action('Remove name', () {
                journal.named.remove(version);
                closePanel();
                persist();
              }),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }

  void restoreRevision(Pack value) {
    closePanel();
    change(() {
      history!.edit(value);
      crumbs.clear();
      filter = selectedKey = '';
    });
  }

  Iterable<String> fileDifference(
    String selected,
    Uint8List? a,
    Uint8List? b,
  ) sync* {
    if (a == null) {
      yield 'Added   ·   ${b!.length} bytes';
      return;
    }
    if (b == null) {
      yield 'Removed   ·   ${a.length} bytes';
      return;
    }
    if (selected.endsWith('.json')) {
      try {
        final left = jsonDecode(utf8.decode(a)),
            right = jsonDecode(utf8.decode(b));
        final rows = compare(left, right, '');
        if (rows.isEmpty) {
          yield 'Formatting or key order changed.';
          return;
        }
        yield* rows;
        return;
      } on FormatException {
        /* A malformed document is still recoverable. */
      }
    }
    yield '${a.length} → ${b.length} bytes';
  }

  List<Widget> comparisonDetails(
    String file,
    Uint8List? from,
    Uint8List? to,
    int shown,
    void Function() expand,
  ) {
    final changes = fileDifference(file, from, to).take(shown + 1).toList();
    return [
      label(file, bold: true, wrap: true),
      for (final line in changes.take(shown))
        label(line, mono: true, size: 12, wrap: true),
      if (changes.length > shown) action('Show more changes', expand),
      if (file.endsWith('.iob') || file.endsWith('.png'))
        bar([
          for (final data in [from, to].nonNulls) revisionImage(file, data),
        ]),
    ];
  }

  void versionDetails(Pack version, String title) {
    final latest = pack;
    final same = latest == version;
    final i = history!.versions.indexOf(version);
    final before = same && i > 0 ? history!.versions[i - 1] : latest;
    final paths = journal.changed(before, version);
    String selected = paths.firstOrNull ?? '';
    String query = '';
    var shown = 60;
    panel(title, (w, h) {
      final matching = paths
          .where((s) => s.toLowerCase().contains(query.trim().toLowerCase()))
          .toList();
      final from = before.files[selected], to = version.files[selected];
      return scroll(
        stack([
          hint(
            same
                ? 'Previous revision → current revision'
                : 'Current revision → $title',
          ),
          if (before.key != version.key)
            label('Dimension   ${before.key} → ${version.key}', wrap: true),
          if (paths.isEmpty) hint('No file differences.'),
          if (paths.length > 6)
            searchBox(
              'Find changed file',
              query,
              (v) => setState(() => query = v),
            ),
          if (matching.isNotEmpty)
            ListView.builder(
              key: ValueKey('changed-$query'),
              itemCount: matching.length,
              itemExtent: 30,
              height: math.min(155.0, 30.0 * matching.length),
              itemBuilder: (_, n) {
                final file = matching[n];
                return rowItem(
                  'Compare $file',
                  () => setState(() {
                    selected = file;
                    shown = 60;
                  }),
                  text: file,
                  leading: fileIcon(file),
                  active: selected == file,
                  trailing: hint(
                    !before.files.containsKey(file)
                        ? 'Added'
                        : !version.files.containsKey(file)
                        ? 'Removed'
                        : 'Changed',
                  ),
                );
              },
            ),
          if (selected.isNotEmpty) ...[
            rule(),
            ...comparisonDetails(
              selected,
              from,
              to,
              shown,
              () => setState(() => shown += 60),
            ),
          ],
          rule(),
          bar([
            if (!same && paths.isNotEmpty)
              action(
                'Restore version',
                () => restoreRevision(Pack(version.key, version.files)),
                primary: true,
              ),
            if (!same &&
                selected.isNotEmpty &&
                to != null &&
                version.key == latest.key)
              action(
                'Restore this file',
                () => restoreRevision(latest.write(selected, to)),
              ),
            action('Open as copy', () {
              closePanel();
              setState(() => load(version));
            }),
            action(
              'Save version ZIP',
              () => run(() async {
                await host.save('${version.key}-version.zip', version.zip());
              }),
            ),
            action('Close', closePanel),
          ]),
          if (!same)
            hint(
              'Restore adds a revision. Undo returns to this draft. Restoring a single file leaves its dependencies unchanged.',
            ),
        ]),
        h,
        id: 'compare-$title',
      );
    });
  }

  Widget revisionImage(String file, Uint8List bytes) {
    try {
      if (file.endsWith('.png') && im.decodePng(bytes) == null) {
        return hint('Unreadable PNG');
      }
      final image = file.endsWith('.iob')
          ? objectUI.icon(bytes, widget.atlas)
          : bytes;
      return Image.memory(image, width: 135, height: 116, alt: file);
    } on FormatException {
      return hint('Unreadable model');
    }
  }

  Widget versions(double w, double h) {
    final session = history!;
    final all = session.versions;
    final saved = journal.named.entries.toList().reversed.toList();
    Widget row(
      Pack version,
      String title,
      String subtitle, {
      bool current = false,
    }) {
      return Row(
        children: [
          Expanded(
            child: _Press(
              'Compare $title',
              () => versionDetails(version, title),
              fill: true,
              height: 52,
              active: current,
              child: stack([
                label(title, bold: true),
                label(subtitle, size: 11, muted: true),
              ], gap: 3),
            ),
          ),
          tool(
            'Name $title',
            () => nameRevision(version),
            icon: ArcaneIcon.pencil,
          ),
          tool(
            'Review $title',
            () => versionDetails(version, title),
            icon: ArcaneIcon.gitCompare,
          ),
        ],
      );
    }

    return scroll(
      inset(
        stack([
          heading('Project history'),
          if (historyWarning.isNotEmpty) hint(historyWarning),
          hint(
            'Choose a revision to compare it with your draft. Version history stays on this device and is excluded from the pack.',
          ),
          bar([
            action('Name version', () => nameRevision(pack), primary: true),
            if (session.canUndo)
              action('Previous revision', () => revision(-1)),
            if (session.canRedo) action('Next revision', () => revision(1)),
          ]),
          if (saved.isNotEmpty) ...[
            group('Named versions'),
            ListView.builder(
              itemCount: saved.length,
              itemExtent: 56,
              height: math.min(math.max(112.0, h * .25), saved.length * 56.0),
              itemBuilder: (_, i) {
                final mark = saved[i];
                return row(
                  mark.key,
                  mark.value,
                  journal.timestamp(mark.key),
                  current: mark.key == pack,
                );
              },
            ),
          ],
          rule(),
          group('Revisions'),
          ListView.builder(
            key: ValueKey('revisions-${all.length}'),
            itemCount: all.length,
            itemExtent: 56,
            height: math.min(
              math.max(
                168.0,
                h -
                    205 -
                    math.min(math.max(112.0, h * .25), saved.length * 56.0),
              ),
              all.length * 56.0,
            ),
            itemBuilder: (_, n) {
              final i = all.length - 1 - n;
              final v = all[i];
              return row(
                v,
                'Revision ${i + 1}${journal.named.containsKey(v) ? "   ·   ${journal.named[v]}" : ""}',
                '${journal.timestamp(v)}    ${i == 0 ? "Opened project" : revisionCaption(all[i - 1], v)}',
                current: i == session.index,
              );
            },
          ),
        ], gap: 4),
        x: 16,
        y: 12,
      ),
      h,
      id: 'history',
    );
  }

  String revisionCaption(Pack a, Pack b) {
    final paths = journal.changed(a, b);
    if (paths.isEmpty) {
      return a.key == b.key ? 'No file changes' : 'Dimension key changed';
    }
    return paths.length == 1
        ? paths.first
        : '${paths.length} files   ·   ${paths.first}';
  }
}
