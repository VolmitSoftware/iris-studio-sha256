part of 'studio.dart';

extension _Connection on _Studio {
  void connect() {
    String text = '', problem = '';
    StudioCode? code;
    DirectSession? active;
    void parse(String value) {
      text = value.trim();
      code = null;
      problem = '';
      if (text.isEmpty) return;
      try {
        code = StudioCode.parse(text);
        if (!code!.expires.isAfter(DateTime.now())) {
          code = null;
          problem = 'This code expired. Issue a new one in Iris.';
        }
      } on FormatException catch (e) {
        problem = e.message;
      }
    }

    panel(
      'Connect to server',
      (w, h) => scroll(
        stack([
          group('Direct connection'),
          hint(
            'On a local Bukkit server, run this command with the folder name of your pack.',
          ),
          label(
            '/iris studio editor pack=overworld',
            mono: true,
            selectable: true,
            wrap: true,
          ),
          hint(
            'Click the message in game to copy the code, or open the .pair file named by the console. The code works once for ten minutes.',
          ),
          if (active == null) ...[
            TextInput(
              label: 'Studio code',
              value: text,
              type: TextInputType.password,
              disabled: busy,
              onChanged: (s) => setState(() => parse(s)),
              error: problem.isEmpty ? null : problem,
            ),
            bar([
              action(
                'Open .pair file',
                busy
                    ? null
                    : () => run(() async {
                        final view = dialog;
                        final bytes = await host.pick('pair');
                        if (mounted && dialog == view && bytes != null) {
                          setState(
                            () => parse(
                              bytes.length > 4098
                                  ? 'invalid'
                                  : utf8.decode(bytes, allowMalformed: true),
                            ),
                          );
                        }
                      }),
              ),
            ]),
          ],
          if (code != null || active != null) ...[
            rule(),
            label(
              'Pack   ${active?.key ?? code!.pack}',
              bold: true,
              wrap: true,
            ),
            label(
              '${active?.address ?? code!.address}',
              mono: true,
              wrap: true,
            ),
            if (code != null)
              label(
                code!.fingerprint,
                mono: true,
                muted: true,
                size: 11,
                wrap: true,
              ),
            hint(
              'Only connect to a server you trust. Your edits stay in a new local draft. Closing the project forgets the connection.',
            ),
          ],
          bar([
            action(
              busy
                  ? 'Connecting…'
                  : active == null
                  ? 'Open server draft'
                  : 'Retry snapshot',
              busy || code == null && active == null
                  ? null
                  : () => run(() async {
                      final view = dialog;
                      active ??= await code!.exchange(host.direct);
                      text = '';
                      code = null;
                      if (!mounted || dialog != view) return;
                      final copy = await active!.fetch();
                      if (!mounted || dialog != view) return;
                      closePanel();
                      setState(() {
                        load(copy.source);
                        session = active;
                        serverCopy = copy;
                      });
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }

  void serverPanel() {
    final client = session!;
    final original = serverCopy!;
    ServerCopy? latest;
    ServerReview? review;
    final selected = <String>{};
    final before = pack;
    final count = journal.changed(original.source, before).length;
    String? inspecting;
    var shown = 10;
    panel(
      'Server snapshot',
      (w, h) => scroll(
        stack([
          heading(client.key),
          label('${client.address}', mono: true, wrap: true),
          hint(
            'Read only   /   Session ends ${client.expires.toLocal().toString().substring(0, 16)}',
          ),
          label('Revision   ${original.revision.substring(0, 12)}', mono: true),
          hint(
            '$count local file ${count == 1 ? 'change' : 'changes'}. Check for updates to compare your draft with the server.',
          ),
          bar([
            action(
              busy ? 'Checking…' : 'Check for updates',
              busy
                  ? null
                  : () => run(() async {
                      final view = dialog;
                      final incoming = await client.fetch();
                      if (!mounted || dialog != view || pack != before) return;
                      setState(() {
                        latest = incoming;
                        review = ServerReview(
                          journal,
                          original.source,
                          before,
                          incoming.source,
                        );
                        inspecting =
                            review!.conflicts.firstOrNull ??
                            review!.paths.firstOrNull;
                        shown = 10;
                        selected
                          ..clear()
                          ..addAll(
                            review!.paths.where(
                              (k) => !review!.conflicts.contains(k),
                            ),
                          );
                      });
                    }),
            ),
            action(
              'Disconnect',
              busy
                  ? null
                  : () {
                      closePanel();
                      setState(() {
                        session = null;
                        serverCopy = null;
                        message =
                            'Disconnected. Your local draft is still open.';
                      });
                    },
            ),
          ]),
          if (review != null) ...[
            rule(),
            if (review!.paths.isEmpty)
              hint('Your draft includes the latest server changes.')
            else ...[
              group('Incoming changes   ·   ${review!.paths.length}'),
              if (review!.conflicts.isNotEmpty)
                hint(
                  'Files edited in both copies start unchecked. Selecting them replaces your edits.',
                ),
              ListView.builder(
                itemCount: review!.paths.length,
                itemExtent: 32,
                height: math.min(224, 32.0 * review!.paths.length),
                itemBuilder: (_, i) {
                  final path = review!.paths[i];
                  final removed = !latest!.source.files.containsKey(path);
                  return Row(
                    children: [
                      Expanded(
                        child: rowItem(
                          path,
                          () => setState(() {
                            if (!selected.add(path)) selected.remove(path);
                          }),
                          active: selected.contains(path),
                          leading: selected.contains(path)
                              ? ArcaneIcon.check(size: IconSize.sm)
                              : fileIcon(path),
                          trailing: label(
                            '${review!.conflicts.contains(path) ? "Conflict · " : ""}${removed
                                ? "Delete"
                                : before.files.containsKey(path)
                                ? "Update"
                                : "Add"}',
                            size: 11,
                          ),
                        ),
                      ),
                      tool(
                        'Compare $path',
                        () => setState(() {
                          inspecting = path;
                          shown = 10;
                        }),
                        icon: ArcaneIcon.gitCompare,
                      ),
                    ],
                  );
                },
              ),
              if (inspecting case final file?) ...[
                hint('Local draft → server'),
                ...comparisonDetails(
                  file,
                  before.files[file],
                  latest!.source.files[file],
                  shown,
                  () => setState(() => shown += 30),
                ),
              ],
            ],
            hint(
              'Import creates one undoable revision. Unchecked files keep your local version.',
            ),
            bar([
              action(
                selected.isEmpty
                    ? (review!.paths.isEmpty
                          ? 'Mark reviewed'
                          : 'Keep local versions')
                    : 'Import selected (${selected.length})',
                busy
                    ? null
                    : () {
                        if (pack != before) {
                          serverPanel();
                          return;
                        }
                        final Pack next;
                        try {
                          next = review!.merge(selected);
                        } on FormatException catch (e) {
                          setState(() => message = e.message);
                          return;
                        }
                        if (!next.files.containsKey(next.dimension)) return;
                        closePanel();
                        change(() {
                          if (selected.isNotEmpty) history!.edit(next);
                          serverCopy = latest;
                          if (!next.files.containsKey(path)) {
                            path = next.dimension;
                            crumbs.clear();
                          }
                        });
                        navigate('Overview');
                      },
                primary: true,
              ),
            ]),
          ],
          hint(
            'Use /iris studio editor stop=true in the server console to close the listener.',
          ),
        ]),
        h,
      ),
    );
  }
}
