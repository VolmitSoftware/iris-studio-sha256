part of 'studio.dart';

extension _Companion on _Studio {
  String get studioLabel =>
      windowPack == null ? 'Open Iris UI' : 'Reload Iris UI';

  void launchStudio() {
    if (busy || !host.hasStudioWindow) return;
    if (windowPack == null) {
      startStudio();
      return;
    }
    panel(
      'Reload Iris UI',
      (w, h) => scroll(
        stack([
          hint(
            'The new window opens the current draft at X $mapX, Z $mapZ. Use Editor → Review snapshot changes in the Iris window before replacing any edits made there.',
          ),
          bar([
            action('Reload from draft', () {
              closePanel();
              startStudio();
            }, primary: true),
            action('Keep window', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }

  void startStudio() => run(() async {
    final project = history;
    final source = pack;
    final requested = switch (tab) {
      'Maps' || 'Tool' || 'References' => view,
      _ => switch (fileType) {
        'generators' || 'expressions' => 'Noise',
        'images' || 'image-maps' => 'Image maps',
        'procedural' => 'Object designer',
        'objects' => 'Objects',
        'caves' => 'Cave explorer',
        'structures' => 'Jigsaw replay',
        'jigsaw-pools' || 'jigsaw-pieces' => 'Jigsaw connections',
        'regions' => 'Regions',
        _ => 'Biomes',
      },
    };
    bool active() => mounted && project == history;
    windowPack = null;
    final window = StudioWindow(
      x: mapX,
      z: mapZ,
      view: requested,
      dark: dark,
      edit: (name) {
        if (!active()) return;
        if (choose != null || dialog != null || draft != null) {
          setState(
            () => message = 'Finish the open editor before selecting $name.',
          );
          return;
        }
        openResource(name);
      },
      error: (error) {
        if (active()) setState(() => message = error);
      },
      review: (files) {
        if (active()) reviewSnapshot(source, files);
      },
      closed: () {
        if (active()) setState(() => windowPack = null);
      },
    );
    await host.openStudio(source, seed, window);
    if (active()) windowPack = source;
  });

  void reviewSnapshot(Pack original, Map<String, Uint8List> files) {
    final before = pack;
    final selected = <String>{};
    final conflicts = <String>{};
    bool equal(Uint8List? a, Uint8List? b) {
      if (a == b) return true;
      if (a == null || b == null || a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    for (final entry in files.entries) {
      final current = before.files[entry.key];
      if (equal(current, entry.value)) continue;
      if (equal(current, original.files[entry.key])) {
        selected.add(entry.key);
      } else {
        conflicts.add(entry.key);
      }
    }
    final pending = {...selected, ...conflicts}.toList()..sort();
    panel(
      'Review snapshot changes',
      (w, h) => scroll(
        stack([
          if (pending.isEmpty)
            hint('The draft already includes these changes.')
          else ...[
            hint(
              'Select the files to copy into your draft. Undo restores all selected files together.',
            ),
            for (final name in pending)
              rowItem(
                name,
                () => setState(() {
                  if (!selected.remove(name)) selected.add(name);
                }),
                active: selected.contains(name),
                leading: fileIcon(name),
                trailing: label(
                  conflicts.contains(name)
                      ? 'Draft also edited'
                      : before.files.containsKey(name)
                      ? 'Changed'
                      : 'New',
                  muted: true,
                ),
              ),
            if (conflicts.isNotEmpty)
              hint(
                'Selecting a file marked “Draft also edited” replaces your current copy.',
              ),
          ],
          bar([
            if (pending.isNotEmpty)
              action(
                'Import ${selected.length} files',
                selected.isEmpty
                    ? null
                    : () {
                        if (pack != before) {
                          reviewSnapshot(original, files);
                          return;
                        }
                        try {
                          final next = Pack(before.key, {
                            ...before.files,
                            for (final name in selected) name: files[name]!,
                          });
                          change(() => history!.edit(next));
                          closePanel();
                          openResource(selected.first);
                        } catch (error) {
                          setState(() => message = error.toString());
                        }
                      },
                primary: true,
              ),
            action('Close review', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }
}
