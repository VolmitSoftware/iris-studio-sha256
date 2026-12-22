part of 'studio.dart';

extension _Connection on _Studio {
  void connect({String initial = ''}) {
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

    void readFile(String value) {
      parse(value);
      if (code == null) {
        text = '';
        if (value.trim().isEmpty || !value.startsWith('IRS1.')) {
          problem = 'Cannot read this code. Use Open .pair file to choose a valid file.';
        }
      }
    }

    if (initial.isNotEmpty) readFile(initial);
    panel(
      'Connect to server',
      (w, h) => scroll(
        stack([
          group('Direct connection'),
          hint(
            'Run this command on a Bukkit server with the folder name of your pack.',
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
          hint(
            'Add pregen=true to pause or cancel pregeneration, or apply=true in the server console to send reviewed changes.',
          ),
          hint(
            'A server on another computer needs an HTTPS address in studio.editor.advertisedUrl.',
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
              if (host.openDesktop case final open?)
                action('Open Studio desktop', busy ? null : open),
              action(
                'Open .pair file',
                busy
                    ? null
                    : () => run(() async {
                        final view = dialog;
                        final bytes = await host.pick('pair');
                        if (mounted && dialog == view && bytes != null) {
                          setState(
                            () => readFile(
                              bytes.length > 4098
                                  ? ''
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
            label(active?.access ?? code!.access),
            hint(
              (active?.writable ?? code!.writable)
                  ? 'Only connect to a trusted server. Your edits stay local until you review and apply them.'
                  : 'Only connect to a trusted server. Closing the project forgets the connection.',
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

  void serverDiagnostics() {
    final client = session!;
    ServerStatus? current;
    var error = '', refused = '';
    String updated = '';
    var sending = false;
    var changes = 0;
    void control(String job, PregenAction action) {
      final view = dialog;
      setState(() {
        sending = true;
        refused = '';
      });
      unawaited(() async {
        try {
          final next = await client.control(job, action);
          current = next;
        } on FormatException catch (e) {
          refused = e.message;
        }
        // A refresh sent before this answer still carries the old state.
        changes++;
        sending = false;
        if (mounted && dialog == view) setState(() {});
      }());
    }

    panel(
      'Server diagnostics',
      (w, h) => scroll(
        stack([
          if (error.isNotEmpty) ...[
            hint(error),
            action('Retry', serverDiagnostics),
          ] else if (current case final status?) ...[
            heading('${client.key}   /   Iris ${status.version}'),
            hint(
              'Checked $updated. Updates every three seconds while this panel is open.',
            ),
            group('Authoring pack'),
            label(
              status.active
                  ? 'In use by a running engine'
                  : 'No active engine using this pack',
              wrap: true,
            ),
            label(
              status.studio ? 'In-game Studio open' : 'In-game Studio closed',
            ),
            label(
              status.busy
                  ? 'Server operation in progress'
                  : 'No pending server operations',
              wrap: true,
            ),
            if (status.validated case final checked?) ...[
              group('Last server validation'),
              label(
                '${status.errors} errors   ·   ${status.warnings} warnings',
              ),
              hint(checked.toString().substring(0, 19)),
            ] else
              hint('No server validation recorded for this pack.'),
            rule(),
            group('Server pregeneration'),
            if (status.pregen case final task?) ...[
              if (task.world case final world?) label(world, wrap: true),
              label(
                '${task.stopping
                    ? "Cancelling"
                    : task.paused
                    ? "Paused"
                    : "Running"}   ·   ${(task.fraction * 100).toStringAsFixed(1)}%',
              ),
              label(
                '${task.generated} of ${task.total} chunks   ·   ${task.pending} in flight   ·   ${task.failed} failed',
                wrap: true,
              ),
              label(
                '${task.rate.toStringAsFixed(1)} chunks per second',
                wrap: true,
              ),
              if (!task.paused && task.eta > 0)
                hint(
                  'Time remaining   ${Duration(milliseconds: task.eta).toString().split(".").first}',
                ),
              if (task.job case final job?)
                bar([
                  action(
                    task.paused ? 'Resume' : 'Pause',
                    sending || task.stopping
                        ? null
                        : () => control(
                            job,
                            task.paused
                                ? PregenAction.resume
                                : PregenAction.pause,
                          ),
                  ),
                  action(
                    'Cancel pregeneration',
                    sending || task.stopping
                        ? null
                        : () => control(job, PregenAction.cancel),
                  ),
                ])
              else
                hint('Connect with pregen=true to pause or cancel this job.'),
            ] else
              hint('No active pregeneration job.'),
            if (refused.isNotEmpty) hint(refused),
          ] else
            hint('Reading server status…'),
          action('Back', serverPanel),
        ]),
        h,
      ),
    );
    final view = dialog;
    bool active() => mounted && dialog == view && client == session;
    Future<void> refresh() async {
      if (!active()) return;
      final sent = changes;
      try {
        final snapshot = await client.status();
        if (!active()) return;
        setState(() {
          if (sent == changes) current = snapshot;
          updated = DateTime.now().toString().substring(11, 19);
        });
        Timer(const Duration(seconds: 3), refresh);
      } on FormatException catch (e) {
        if (active()) setState(() => error = e.message);
      }
    }

    unawaited(refresh());
  }

  void reviewApply() {
    final client = session!;
    final base = serverCopy!;
    final draft = pack;
    final changes = journal.changed(base.source, draft);
    if (changes.isEmpty || !client.writable) return;
    var selected = changes.first;
    var shown = 12;
    final issues = index.exportErrors;
    var confirmed = false;
    panel(
      'Review Apply',
      (w, h) => scroll(
        stack([
          heading(client.key),
          label(
            '${client.address}   /   ${base.revision.substring(0, 12)}',
            mono: true,
            wrap: true,
          ),
          hint(
            'This replaces the listed files in the server authoring pack. Iris checks the revision and validates a staged copy, then keeps the previous pack in packs/.backups. Running worlds stay unchanged.',
          ),
          group('Outgoing changes   ·   ${changes.length}'),
          ListView.builder(
            itemCount: changes.length,
            itemExtent: 32,
            height: math.min(192, 32.0 * changes.length),
            itemBuilder: (_, i) {
              final file = changes[i];
              return rowItem(
                'Review $file',
                () => setState(() {
                  selected = file;
                  shown = 12;
                }),
                text: file,
                leading: fileIcon(file),
                active: selected == file,
                trailing: label(
                  !draft.files.containsKey(file)
                      ? 'Delete'
                      : base.source.files.containsKey(file)
                      ? 'Replace'
                      : 'Add',
                  size: 11,
                ),
              );
            },
          ),
          hint('Server → local draft'),
          ...comparisonDetails(
            selected,
            base.source.files[selected],
            draft.files[selected],
            shown,
            () => setState(() => shown += 30),
          ),
          rule(),
          if (issues.isNotEmpty || invalid.isNotEmpty) ...[
            hint(
              'Fix the highlighted fields and project errors before applying.',
            ),
            for (final issue in issues.take(6)) healthRow(issue),
          ] else
            Checkbox(
              label: 'Replace these files on the server',
              value: confirmed,
              onChanged: (value) {
                if (!busy) setState(() => confirmed = value);
              },
            ),
          bar([
            action(
              busy ? 'Applying…' : 'Apply to server',
              busy || !confirmed || issues.isNotEmpty || invalid.isNotEmpty
                  ? null
                  : () => run(() async {
                      if (pack != draft ||
                          client != session ||
                          base != serverCopy) {
                        throw const FormatException(
                          'The draft changed. Review it again.',
                        );
                      }
                      final view = dialog;
                      final (verified, backup) = await client.apply(
                        base,
                        draft,
                        journal,
                      );
                      if (!mounted || session != client) return;
                      if (dialog == view) closePanel();
                      setState(() {
                        serverCopy = verified;
                        message =
                            'Iris verified ${verified.revision.substring(0, 12)}. Backup saved in packs/.backups/$backup.';
                      });
                    }),
              primary: true,
            ),
            action('Back', busy ? null : serverPanel),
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
            '${client.access}   /   Session ends ${client.expires.toLocal().toString().substring(0, 16)}',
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
            if (client.writable && count > 0)
              action(
                'Review Apply',
                busy ||
                        (latest != null &&
                            latest!.revision != original.revision)
                    ? null
                    : reviewApply,
              ),
            action('Server diagnostics', busy ? null : serverDiagnostics),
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
