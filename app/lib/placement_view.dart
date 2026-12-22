part of 'studio.dart';

class _PlacementState {
  _FieldArea? area;
  PreviewLink? link;
}

extension _StructureField on _Studio {
  Widget placementField(
    Pack source,
    _PlacementState ui,
    String target,
    double height,
  ) {
    final wizard = target == '*';
    final area = ui.area ??= (
      x: wizard ? wizardUI.rx * 512 + 256 : cx * 16 + 256,
      z: wizard ? wizardUI.rz * 512 + 256 : cz * 16 + 256,
      span: 2048.0,
    );
    final link = !wizard && ui.link == previewLink ? ui.link : null;
    return stack([
      if (!wizard)
        bar([
          SizedBox(
            width: 196,
            child: inspectorField(
              'World seed',
              seed,
              (value) => setState(() {
                seed = value;
                numbers.remove('World seed');
              }),
            ),
          ),
          if (previewLink?.supportsMaps == true)
            action(
              link == null ? 'Sample placements' : 'Use sketch',
              () => setState(() {
                ui.link = link == null ? previewLink : null;
              }),
            ),
        ]),
      _DraftField(
        this,
        source,
        seed,
        height,
        MapRequest(
          'BIOME',
          structure: target,
          x: area.x,
          z: area.z,
          scale: area.span / 384,
          water: false,
          shading: shading,
          borders: borders,
        ),
        placement: ui,
        link: link,
        key: ValueKey('placements/$target'),
      ),
    ], gap: 5);
  }
}

extension _PlacementView on _DraftFieldState {
  Widget placementView(WorldMap frame, _PlacementState ui) {
    final app = widget.app, r = frame.request, wizard = r.structure == '*';
    final area = (x: r.x, z: r.z, span: r.scale * r.size);
    final box = measurement?.box;
    final count = frame.within(box).length;
    final start = selected;
    final (rx, rz) = start == null
        ? frame.regionAt(box)
        : ((start.x / 32).floor(), (start.z / 32).floor());
    void inspect(_Coordinate cell) {
      if (pending || error != null) return;
      final next = frame.nearest(cell.x, cell.z);
      setState(() {
        measurement = null;
        if (next == selected) return;
        selected = next;
        markers = frame.placementImage(next);
      });
    }

    void openRegion() {
      if (wizard) {
        app.setState(() {
          app.wizardUI.move((
            x: rx * 512 + 256,
            z: rz * 512 + 256,
            span: 512.0,
          ));
          app.step = 11;
        });
      } else {
        app.openMapRegion(rx, rz);
      }
    }

    return stack([
      LayoutBuilder(
        builder: (_, bounds) {
          final side = math.min(bounds.maxWidth, widget.height);
          return Center(
            child: _FieldView(
              markers!,
              'Structure distribution',
              side,
              side,
              area,
              (next) => app.setState(() => ui.area = next),
              size: r.size,
              grid: app.grid,
              minSpan: 128,
              maxSpan: 4096,
              pick: inspect,
              selection: box,
              select: (bounds) => setState(() {
                if (selected != null) markers = frame.placementImage();
                selected = null;
                measurement = bounds == null ? null : frame.measure(bounds);
              }),
            ),
          );
        },
      ),
      bar([
        hint(
          error ??
              (pending
                  ? status
                  : frame.exact
                  ? 'Iris'
                  : 'Approximate'),
        ),
        hint(
          '${box == null ? "" : "Selection · "}$count candidate ${count == 1 ? "chunk" : "chunks"}',
        ),
        if (error != null)
          tool(
            'Retry placement preview',
            () => setState(queue),
            icon: ArcaneIcon.refreshCw,
          ),
      ]),
      bar([
        if (start != null)
          label('Chunk ${start.x}, ${start.z}', bold: true, size: 12),
        hint('Region $rx, $rz'),
        if (!pending && error == null)
          action(wizard ? 'Review region' : 'View in 3D', openRegion),
      ]),
      hint(
        'Pick a start or drag to count. Terrain, water and assembly checks can reject candidates.',
      ),
    ], gap: 4);
  }
}
