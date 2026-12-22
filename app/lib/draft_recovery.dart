part of 'studio.dart';

extension _DraftRecovery on _Studio {
  void returnToProjects() {
    if (history == null || busy) return;
    if (!dirty) {
      _leaveProject();
    } else if (draftFailure != null) {
      recoverDraft(leaving: true);
    } else {
      _waitForSave(leaving: true);
    }
  }

  // A failed save resolves the queue so later revisions can still be saved.
  // Check the actual dirty flag and the project before closing its workspace.
  Future<void> _waitForSave({required bool leaving}) async {
    final current = history, revision = _writeRevision;
    panel(
      'Saving draft',
      (w, h) => stack([
        hint('Waiting for the local copy of ${pack.key} to finish saving.'),
        bar([action('Keep editing', closePanel)]),
      ]),
    );
    final active = dialog;
    await saving;
    if (!mounted || history != current || dialog != active) return;
    closePanel();
    if (revision != _writeRevision) return;
    if (dirty) {
      recoverDraft(leaving: leaving);
    } else if (leaving) {
      _leaveProject();
    }
  }

  void recoverDraft({required bool leaving}) {
    final snapshot = pack;
    var copied = false;
    final failure = draftFailure;
    panel(
      'Unsaved draft',
      (w, h) => scroll(
        stack([
          heading(snapshot.key),
          hint(
            'Studio could not save the latest edits locally. Keep this project open until you have a copy.',
          ),
          if (failure != null)
            label(failure, mono: true, wrap: true, size: 12, selectable: true),
          rule(),
          hint(
            'A recovery ZIP includes every project file, even when validation fails. Reopen it with Open ZIP. Version history stays on this device.',
          ),
          if (copied)
            hint(
              'Check that the recovery ZIP is on disk before closing this project.',
            ),
          bar([
            action(
              'Retry save',
              busy
                  ? null
                  : () {
                      persist();
                      _waitForSave(leaving: leaving);
                    },
              primary: true,
            ),
            action(
              'Save recovery ZIP',
              busy
                  ? null
                  : () => run(() async {
                      final active = dialog;
                      final saved = await host.save(
                        '${snapshot.key}-recovery.zip',
                        snapshot.zip(),
                      );
                      if (mounted && dialog == active && saved) {
                        setState(() => copied = true);
                      }
                    }),
            ),
            action('Keep editing', closePanel, quiet: true),
          ]),
          if (copied && leaving)
            bar([
              action(
                'Close after backup',
                busy
                    ? null
                    : () {
                        if (history?.current != snapshot) return;
                        _leaveProject();
                      },
              ),
            ]),
        ]),
        h,
      ),
    );
  }

  void _leaveProject() => setState(() {
    saveWorkspace();
    host.agent?.stop();
    dockAll();
    stopLive();
    cancelGeneration();
    stopSharing();
    host.closeStudio();
    host.releaseInputs();
    session = null;
    serverCopy = null;
    history = null;
    world = null;
    draft = null;
    mobileMenu = dirty = false;
    message = drawer = dialogName = '';
    draftFailure = null;
    dialog = null;
  });
}
