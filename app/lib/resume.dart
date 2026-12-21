part of 'studio.dart';

extension _Resume on _Studio {
  /// Called only by the file-based preview between successful builds. Never
  /// reload an unfinished wizard, a modal editor or an unsaved revision.
  String? checkpoint() {
    if (!mounted ||
        busy ||
        generating ||
        session != null ||
        previewLink != null ||
        dirty ||
        invalid.isNotEmpty ||
        dialog != null ||
        drawer.isNotEmpty ||
        draft != null ||
        choose != null ||
        replay?.isActive == true) {
      return null;
    }
    if (history == null) return '{}';
    if (!recent.containsKey(draftId)) return null;
    return jsonEncode({
      'id': draftId,
      'tab': tab,
      'view': view,
      'file': path,
      'pane': pane,
      'crumbs': crumbs,
      'x': mapX,
      'z': mapZ,
      'scale': mapScale,
      'seed': seed,
      'side': showSide,
      'advanced': advanced,
      'waterTab': waterUI.tab,
      'tier': waterUI.tier,
      'waterView': waterUI.view,
    });
  }

  Future<void> resumeSavedView() async {
    final raw = host.takeCheckpoint();
    if (raw == null || raw.isEmpty || raw == '{}') return;
    final state = jsonDecode(raw);
    if (state is! Json || !recent.containsKey(state['id'])) return;
    final source = await host.loadDraft(state['id']);
    final revisions = await readRevisions(state['id']);
    if (!mounted ||
        history != null ||
        draft != null ||
        choose != null ||
        busy) {
      return;
    }
    setState(() {
      load(source, state['id'], revisions);
      final selected = state['file'];
      if (source.files.containsKey(selected)) path = selected;
      mapX = state['x'];
      mapZ = state['z'];
      mapScale = (state['scale'] as num).toDouble();
      seed = state['seed'];
      showSide = state['side'];
      advanced = state['advanced'];
      waterUI.tab = state['waterTab'];
      waterUI.view = state['waterView'];
      waterUI.tier = state['tier'];
      final savedView = state['view'];
      if (_views.any((v) => v.name == savedView)) view = savedView;
      switch (state['tab']) {
        case 'Tool' when _toolTypes.containsKey(view):
          tab = 'Tool';
          pane = 'Design';
          if (toolFiles.isNotEmpty && !toolFiles.contains(path)) {
            path = toolFiles.first;
          }
        case 'References':
          tab = 'References';
        case 'Resources':
          openResource(
            path,
            trail: List<dynamic>.of(state['crumbs']),
            section: state['pane'],
            remember: false,
          );
        case 'Overview' || 'History' || 'Export':
          tab = state['tab'];
          sideViews = false;
        default:
          if (!_tiles.containsKey(view) &&
              view != '3D world' &&
              view != 'Pregeneration') {
            view = 'Biomes';
          }
      }
    });
  }
}
