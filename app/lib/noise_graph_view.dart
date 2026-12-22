part of 'studio.dart';

/// Each row is one real composite or fracture entry. Connecting a row moves
/// its complete subtree in the same history edit as changing its parent.
extension _NoiseGraphView on _Studio {
  Widget noiseTree(NoiseGraph graph, List<List<int>> nodes) {
    final ui = noiseUI;
    final current = ui.node;
    final connecting = ui.connecting;
    final active = current.join('.');
    final output = graph.doc['multiplicitive'] == true
        ? 'Multiply layers'
        : 'Weighted average';
    final options = <List<int>>[[], ...nodes];
    bool available(List<int> node) => graph.canConnect(current, node);

    void attach(List<int> parent) {
      mutate((doc) {
        ui.node = NoiseGraph(doc).connect(current, parent);
        ui.connecting = false;
      });
    }

    Widget branch(List<int> node, bool odd) {
      final root = node.isEmpty;
      final target = connecting && available(node);
      final item = graph.at(node);
      final id = node.join('.');
      final key = node.map((v) => v + 1).join('.');
      final selected = !root && id == active;
      final title = root ? output : NoiseGraph.label(item);
      final value = item is Json ? item['opacity'] ?? 1 : null;
      final disabled = item is Json && item['enabled'] == false;
      final thumbnail = ui.thumbnail(node, graph, noiseAtlas);
      final tip = root
          ? 'Open output settings'
          : '${node.length == 1 ? "Layer" : "Fracture"} $key · $title · ${settingPointer(NoiseGraph.trail(node))}';
      final name = target
          ? (root ? 'Connect to output' : 'Connect to noise $id')
          : root
          ? 'Noise output'
          : 'Select noise $id';
      return Container(
        color: paint.propertyBackground(node.length, odd),
        child: _Press(
          name,
          connecting
              ? (target ? () => attach(node) : null)
              : () => setState(() {
                  if (root) {
                    ui.section = 'Output';
                  } else {
                    ui.node = node;
                  }
                }),
          tip: target
              ? (root
                    ? 'Make this a top-level layer'
                    : 'Use the selected branch to distort $title')
              : tip,
          fill: true,
          active: selected,
          height: 38,
          padding: 6,
          child: Row(
            spacing: 6,
            children: [
              if (!root)
                SizedBox(
                  width: math.min(5, node.length) * 12.0,
                  height: 38,
                  child: Stack(
                    children: [
                      SizedBox(width: math.min(5, node.length) * 12.0, height: 38),
                      for (var i = 0; i < math.min(5, node.length); i++)
                        Positioned(
                          left: i * 12.0 + 2,
                          top: 0,
                          bottom: 0,
                          width: 1,
                          child: Container(color: paint.border),
                        ),
                      Positioned(
                        top: 19,
                        right: 0,
                        width: 10,
                        height: 1,
                        child: Container(color: paint.border),
                      ),
                    ],
                  ),
                ),
              if (thumbnail != null)
                Image.memory(
                  thumbnail,
                  width: 30,
                  height: 30,
                  alt: root ? 'Output sketch' : 'Layer $key sketch',
                )
              else
                SizedBox(
                  width: 30,
                  child: Center(
                    child: ArcaneIcon.triangleAlert(size: IconSize.sm),
                  ),
                ),
              if (!root) label(key, size: 11, mono: true, muted: true),
              Expanded(
                child: label(
                  title,
                  size: 12,
                  bold: root || selected,
                  muted: disabled || connecting && !target,
                ),
              ),
              if (target)
                ArcaneIcon.cornerDownRight(size: IconSize.sm)
              else if (disabled || value != null)
                label(
                  disabled ? 'Off' : '×${value is num && '$value'.length > 6 ? value.toStringAsPrecision(3) : value}',
                  mono: true,
                  size: 11,
                  muted: true,
                ),
            ],
          ),
        ),
      );
    }

    return stack([
      if (connecting)
        Row(
          children: [
            Expanded(
              child: hint('Select a new parent for the highlighted branch.'),
            ),
            tool(
              'Cancel connection',
              () => setState(() => ui.connecting = false),
              icon: ArcaneIcon.x,
            ),
          ],
        ),
      for (final (i, node) in options.indexed) branch(node, i.isOdd),
      if (current.isNotEmpty && options.any(available) && !connecting)
        rowItem(
          'Connect noise',
          () => setState(() => ui.connecting = true),
          text: 'Move branch…',
          leading: ArcaneIcon.gitBranch(size: IconSize.sm),
          tip: 'Move this layer and its children to another part of the generator',
        ),
    ], gap: 0);
  }

  Widget noiseStyleChain(NoiseGraph graph, List<dynamic> trail) {
    var current = _Fields(
      this,
      graph.doc,
      trail: [...trail, 'style'],
      prefix: 'Style',
    );
    final rows = <Widget>[];
    for (var i = 0; ; i++) {
      final parent = current;
      final warp = parent.get('fracture');
      if (warp == null) {
        rows.add(
          rowItem(
            'Add style warp',
            () => chooseNoise('', (name) {
              parent.update((d) {
                if (i == 0) d.putIfAbsent('style', () => 'IRIS');
                d['fracture'] = {'style': name, 'zoom': .35, 'multiplier': 18};
              });
            }),
            leading: ArcaneIcon.gitBranchPlus(size: IconSize.sm),
            tip: 'Distort the style coordinates before computing the layer',
          ),
        );
        break;
      }
      final n = i + 1;
      final linked = parent.child('fracture', prefix: 'Warp $n');
      final title = warp is Json ? NoiseGraph.label({'style': warp}) : '$warp';
      rows.add(
        Container(
          color: paint.propertyBackground(n, i.isOdd),
          child: inset(
            stack([
              Row(
                children: [
                  label('Warp $n', size: 11, muted: true),
                  Expanded(
                    child: rowItem(
                      'Choose warp $n',
                      warp is String
                          ? () => openResource('$warp.json')
                          : () => chooseNoise(
                              title,
                              (name) => linked.update((d) {
                                d
                                  ..remove('expression')
                                  ..remove('imageMap')
                                  ..['style'] = name;
                              }),
                            ),
                      text: title,
                      trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
                    ),
                  ),
                  tool(
                    'Warp $n settings',
                    () => linked.open(),
                    icon: ArcaneIcon.pencil,
                  ),
                  tool(
                    'Remove warp $n',
                    () => parent.set(
                      'fracture',
                      warp is Json ? warp['fracture'] : null,
                    ),
                    icon: ArcaneIcon.x,
                    tip: 'Remove this warp and keep its children',
                  ),
                ],
              ),
              if (warp is Json) ...[
                linked.number('zoom', 1, title: 'Zoom', min: .00001, width: 92),
                linked.number(
                  'multiplier',
                  1,
                  title: 'Strength',
                  min: .00001,
                  width: 92,
                ),
                linked.number(
                  'exponent',
                  1,
                  title: 'Exponent',
                  min: .01562,
                  max: 64,
                  width: 92,
                ),
              ],
            ], gap: 4),
            x: 6,
            y: 4,
          ),
        ),
      );
      if (warp is! Json) break;
      current = linked;
    }
    return stack(rows, gap: 2);
  }
}
