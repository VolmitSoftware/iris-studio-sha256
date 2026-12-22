part of 'studio.dart';

extension _LivePanel on _Studio {
  void stopLive({bool keepExplorer = false}) {
    windows.remove(_liveWindow)?.close();
    if (live != explorer) live?.dispose();
    live = null;
    if (!keepExplorer) {
      explorer?.dispose();
      explorer = null;
    }
  }

  void toggleLive() => setState(() {
    if (live == null) {
      // Both cameras read the same generated chunks.
      live = explorer ??= LiveRegion(host, refresh, noise: noiseAtlas);
    } else {
      stopLive(keepExplorer: true);
    }
  });

  Widget livePanel(LiveRegion session, double height) {
    final source = session.input!;
    final area = session.area;
    final location =
        'r.${source.x ~/ 32}.${source.z ~/ 32}  ·  Seed ${source.seed}';
    final state = session.status;
    return Container(
      color: paint.panel,
      child: Row(
        children: [
          Container(width: 1, height: height, color: paint.divider),
          Expanded(
            child: stack([
              Container(
                height: _editorHeader,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Expanded(child: label('Live region', bold: true)),
                    tool(
                      'Refresh live region',
                      () => setState(
                        () => session.follow(
                          pack,
                          seed,
                          cx,
                          cz,
                          force: true,
                          link: previewLink,
                        ),
                      ),
                      icon: ArcaneIcon.repeat,
                    ),
                    if (host.canDetachRegion)
                      detachTool('live region', region: _liveWindow),
                    tool('Close live region', toggleLive, icon: ArcaneIcon.x),
                  ],
                ),
              ),
              rule(),
              inset(label('$location  ·  512 × 512', size: 12, muted: true)),
              if (area != null)
                _TerrainView(
                  area: area,
                  live: session,
                  sideView: true,
                  height: math.max(80, height - 161),
                  caption: '',
                  atlas: widget.atlas,
                  example: false,
                  save: (bytes) => run(() async {
                    await host.save(
                      'r.${area.regionX}.${area.regionZ}.png',
                      bytes,
                    );
                  }),
                )
              else
                _RegionLoader(
                  session.error ?? state,
                  math.max(80, height - 114),
                  failed: session.error != null,
                ),
              inset(
                Tooltip(
                  message: session.error ?? state,
                  child: label(
                    area == null ? '' : session.error ?? state,
                    size: 12,
                    color: session.error == null
                        ? paint.muted
                        : const Color(0xffef636f),
                  ),
                ),
              ),
            ], gap: 0),
          ),
        ],
      ),
    );
  }
}
