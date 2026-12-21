part of 'studio.dart';

class _CurveGraph {
  final dynamic data;
  double min = 0, max = 1;
  late final Uint8List png;
  _CurveGraph(this.data, bool dark, {_CurveGraph? bounds, int? active}) {
    const width = 576, height = 180;
    final canvas = im.Image(width: width, height: height);
    im.fill(
      canvas,
      color: dark ? im.ColorRgb8(30, 31, 34) : im.ColorRgb8(247, 248, 250),
    );
    final grid = dark ? im.ColorRgb8(58, 60, 65) : im.ColorRgb8(220, 223, 226);
    final stroke = dark
        ? im.ColorRgb8(87, 143, 255)
        : im.ColorRgb8(49, 95, 189);
    for (var x = 0; x < width; x += 48) {
      im.drawLine(canvas, x1: x, y1: 0, x2: x, y2: height - 1, color: grid);
    }
    for (var y = 0; y < height; y += 30) {
      im.drawLine(canvas, x1: 0, y1: y, x2: width - 1, y2: y, color: grid);
    }
    // Draw straight segments through the actual keyframes. Sampling a
    // piecewise linear curve loses narrow peaks and re-sorts it per sample.
    final keys = <(double, double)>[
      if (data is List)
        for (final p in (data as List).whereType<List>())
          if (p.length == 2 &&
              p.first is num &&
              p.last is num &&
              p.first.isFinite &&
              p.last.isFinite)
            ((p.first as num).toDouble(), (p.last as num).toDouble()),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final samples = <(double, double)>[
      if (keys.isNotEmpty) ...[
        if (keys.first.$1 > 0) (0, keys.first.$2),
        ...keys,
        if (keys.last.$1 < 1) (1, keys.last.$2),
      ] else
        for (int i = 0; i <= 144; i++) (i / 144, recipeValue(data, i / 144)),
    ];
    for (final (_, v) in samples) {
      min = math.min(min, v);
      max = math.max(max, v);
    }
    if (bounds != null) {
      min = bounds.min;
      max = bounds.max;
    }
    int y(double value) =>
        ((1 - (value - min) / (max - min)) * 164 + 8).round().clamp(0, 179);
    int x(double at) => (8 + 560 * at).round().clamp(0, 575);
    for (var i = 1; i < samples.length; i++) {
      final x1 = x(samples[i - 1].$1), y1 = y(samples[i - 1].$2);
      final x2 = x(samples[i].$1), y2 = y(samples[i].$2);
      final steep = (y2 - y1).abs() > (x2 - x1).abs();
      for (var offset = -1; offset <= 1; offset++) {
        final dx = steep ? offset : 0, dy = steep ? 0 : offset;
        im.drawLine(
          canvas,
          x1: x1 + dx,
          y1: y1 + dy,
          x2: x2 + dx,
          y2: y2 + dy,
          color: stroke,
          antialias: true,
        );
      }
    }
    for (final (i, p) in keys.indexed) {
      im.fillCircle(
        canvas,
        x: x(p.$1),
        y: y(p.$2),
        radius: i == active ? 8 : 6,
        color: stroke,
      );
      im.fillCircle(
        canvas,
        x: x(p.$1),
        y: y(p.$2),
        radius: 3,
        color: im.ColorRgb8(255, 255, 255),
      );
    }
    png = im.encodePng(canvas, level: 1);
  }

  double position(double px, double w) =>
      ((px / w * 576 - 8) / 560).clamp(0.0, 1.0);
  double value(double py, double w) =>
      max - ((py / w * 576 - 8) / 164).clamp(0.0, 1.0) * (max - min);

  int? hit(double px, double py, double w) {
    int? nearest;
    double distance = 14 * 14;
    for (final (i, p) in (data as List).indexed) {
      final dx = (8 + 560 * p[0]) * w / 576 - px;
      final dy = (8 + 164 * (max - p[1]) / (max - min)) * w / 576 - py;
      final d = dx * dx + dy * dy;
      if (d <= distance) {
        distance = d;
        nearest = i;
      }
    }
    return nearest;
  }
}

String _curveKind(dynamic v) => v is List
    ? v.isEmpty || v.firstOrNull is! num
          ? 'Keyframes'
          : 'Range'
    : v is Json
    ? v.containsKey('shape')
          ? 'Curve'
          : 'Min and max'
    : 'Constant';

extension _Curves on _Studio {
  void curveEditor(
    String name,
    dynamic original,
    void Function(dynamic) commit,
  ) {
    var draft = Schemas.copy(original);
    int? moving;
    _CurveGraph? bounds;
    late List before;
    void update(dynamic v) => setState(() {
      moving = null;
      bounds = null;
      draft = v;
    });
    void switchMode(String mode) {
      final v = recipeValue(draft, 0), end = recipeValue(draft, 1);
      if (mode == _curveKind(draft)) return;
      update(switch (mode) {
        'Keyframes' => <dynamic>[
          <dynamic>[0, v],
          <dynamic>[1, end],
        ],
        'Range' => <dynamic>[math.min(v, end), math.max(v, end)],
        'Min and max' => <String, dynamic>{
          'min': math.min(v, end),
          'max': math.max(v, end),
        },
        'Curve' => <String, dynamic>{'shape': 'smooth', 'from': v, 'to': end},
        _ => v,
      });
    }

    panel('Edit $name', (w, h) {
      final mode = _curveKind(draft);
      final points = mode == 'Keyframes' && draft is List
          ? draft as List
          : null;
      final graph = _CurveGraph(draft, dark, bounds: bounds, active: moving);
      final range = mode == 'Range' || mode == 'Min and max';
      final minKey = mode == 'Range' ? 0 : 'min',
          maxKey = mode == 'Range' ? 1 : 'max';
      final brokenRange = mode == 'Range' && draft.length != 2;
      final invalidRange =
          range &&
          (brokenRange ||
              draft[minKey] is! num ||
              draft[maxKey] is! num ||
              draft[minKey] > draft[maxKey]);
      final invalidKeys =
          points != null &&
          (points.isEmpty ||
              points.indexed.any((entry) {
                final (i, p) = entry;
                return p is! List ||
                    p.length != 2 ||
                    p.first is! num ||
                    p.last is! num ||
                    p.first < 0 ||
                    p.first > 1 ||
                    i > 0 && points[i - 1].first >= p.first;
              }));
      final interactive = points != null && !invalidKeys;
      void move(double px, double py) {
        final i = moving;
        if (i == null || bounds == null || points == null) return;
        final t = double.parse(bounds!.position(px, w).toStringAsFixed(3));
        final v = double.parse(bounds!.value(py, w).toStringAsFixed(3));
        final low = i == 0 ? 0.0 : points[i - 1][0] + .001;
        final high = i == points.length - 1 ? 1.0 : points[i + 1][0] - .001;
        // Keep imported, closely spaced points reachable at their original precision.
        final next = low > high ? before[0] : t.clamp(low, high);
        if (points[i][0] == next && points[i][1] == v) return;
        setState(() => points[i] = <dynamic>[next, v]);
      }

      void pointAt(double x, double value) {
        final t = double.parse(x.clamp(0.0, 1.0).toStringAsFixed(3));
        final v = double.parse(value.toStringAsFixed(3));
        final existing = points!.indexWhere((p) => (p.first - t).abs() < .01);
        setState(() {
          if (existing < 0) {
            points.add(<dynamic>[t, v]);
          } else {
            points[existing][1] = v;
          }
          points.sort((a, b) => (a.first as num).compareTo(b.first));
        });
      }

      return scroll(
        stack([
          bar([
            for (final label in [
              'Constant',
              'Range',
              'Min and max',
              'Keyframes',
              'Curve',
            ])
              tool(label, () => switchMode(label), active: label == mode),
          ]),
          if (!range && mode != 'Constant') ...[
            SizedBox(
              width: w,
              height: w * 180 / 576,
              child: Surface(
                graph.png,
                w,
                w * 180 / 576,
                '$name curve',
                pick: !interactive
                    ? null
                    : (px, py) =>
                          pointAt(graph.position(px, w), graph.value(py, w)),
                dragStart: !interactive
                    ? null
                    : (px, py) {
                        final i = graph.hit(px, py, w);
                        if (i == null) return;
                        moving = i;
                        before = points[i];
                        bounds = graph;
                      },
                dragUpdate: !interactive ? null : move,
                dragEnd: !interactive
                    ? null
                    : (cancelled) {
                        final i = moving;
                        if (i == null) return;
                        setState(() {
                          if (cancelled) points[i] = before;
                          moving = null;
                          bounds = null;
                        });
                      },
              ).widget(),
            ),
            hint(
              'Start 0   ·   End 1   ·   Vertical range ${graph.min.toStringAsFixed(2)} to ${graph.max.toStringAsFixed(2)}',
            ),
          ],
          if (mode == 'Constant')
            inspectorField('Constant value', draft, update, decimal: true),
          if (brokenRange) ...[
            hint('A range needs two values.'),
            tool('Reset range', () => update(<dynamic>[0, 1])),
          ] else if (range) ...[
            inspectorField(
              'Minimum value',
              draft[minKey] ?? 0,
              (n) => setState(() => draft[minKey] = n),
              decimal: true,
            ),
            inspectorField(
              'Maximum value',
              draft[maxKey] ?? 1,
              (n) => setState(() => draft[maxKey] = n),
              decimal: true,
            ),
            if (invalidRange) hint('The maximum must be at least the minimum.'),
          ],
          if (points != null) ...[
            hint(
              'Drag a point to move it. Click the graph to add a point. Positions run from 0 to 1.',
            ),
            if (!invalidKeys)
              for (final (i, p) in points.indexed)
                Row(
                  spacing: 6,
                  children: [
                    Expanded(
                      child: inspectorField(
                        'Position ${i + 1}',
                        p[0],
                        (v) => setState(() {
                          p[0] = v;
                          points.sort(
                            (a, b) => (a.first as num).compareTo(b.first),
                          );
                        }),
                        min: 0,
                        max: 1,
                        decimal: true,
                        inline: false,
                      ),
                    ),
                    Expanded(
                      child: inspectorField(
                        'Value ${i + 1}',
                        p[1],
                        (v) => setState(() => p[1] = v),
                        decimal: true,
                        inline: false,
                      ),
                    ),
                    tool(
                      'Remove point ${i + 1}',
                      points.length <= 2
                          ? null
                          : () => setState(() => points.removeAt(i)),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                ),
            if (invalidKeys)
              hint(
                'Each keyframe needs a unique position from 0 to 1 and a number.',
              ),
            bar([
              tool(
                'Reset points',
                () => update(
                  Schemas.copy([
                    [0, 1],
                    [1, 0],
                  ]),
                ),
              ),
              if (!invalidKeys)
                tool('Add midpoint', () {
                  double gap = 0, t = .5;
                  for (int i = 1; i < points.length; i++) {
                    final diff = (points[i][0] - points[i - 1][0]).toDouble();
                    if (diff > gap) {
                      gap = diff;
                      t = points[i - 1][0] + diff / 2;
                    }
                  }
                  pointAt(t, recipeValue(points, t));
                }),
            ]),
          ],
          if (mode == 'Curve') ...[
            bar([
              for (final shape in curveShapes.keys)
                tool(
                  shape,
                  () => setState(() => draft['shape'] = shape),
                  active: shape == '${draft["shape"]}'.toLowerCase(),
                ),
            ]),
            for (final entry in <String, num>{
              'from': 0,
              'to': 1,
              ...?curveShapes['${draft["shape"]}'.toLowerCase()],
            }.entries)
              inspectorField(
                entry.key,
                draft[entry.key] ?? entry.value,
                (v) => setState(() => draft[entry.key] = v),
                decimal: true,
              ),
          ],
          bar([
            action(
              'Apply $name',
              invalidRange || invalidKeys
                  ? null
                  : () {
                      closePanel();
                      commit(draft);
                    },
              primary: true,
            ),
            action('Cancel', closePanel, quiet: true),
          ]),
        ], gap: 7),
        h,
      );
    });
  }
}
