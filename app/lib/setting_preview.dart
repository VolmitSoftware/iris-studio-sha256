part of 'studio.dart';

/// A proposed value is local to the inspector. Neither the map nor the
/// generator preview writes a draft, changes the world seed or starts Iris.
class _SettingPreview extends StatefulWidget {
  final _Cursor cursor;
  final dynamic field;
  final SettingScale scale;
  final num value;
  final int seed;
  final Pack source;
  final double? expanded;
  final num? initial;
  const _SettingPreview(
    this.cursor,
    this.field,
    this.scale,
    this.value,
    this.seed,
    this.source, {
    this.expanded,
    this.initial,
    super.key,
  });

  @override
  State<_SettingPreview> createState() => _SettingPreviewState();
}

class _SettingPreviewState extends State<_SettingPreview> {
  num? updated;
  Uint8List? before, after;
  String? error;
  Timer? timer;

  String? get layer {
    final c = widget.cursor, key = widget.field;
    if (c.type == 'generators' &&
        const ['opacity', 'zoom', 'octaves', 'exponent'].contains(key)) {
      return 'NOISE';
    }
    if (c.trail.isEmpty) {
      if (c.type == 'dimensions') {
        return switch (key) {
          'continentZoom' || 'landChance' => 'CONTINENT',
          'biomeZoom' => 'BIOME_LAND',
          'regionZoom' => 'REGION',
          _ => null,
        };
      }
      if (c.type == 'regions') {
        return switch (key) {
          'landBiomeZoom' => 'BIOME_LAND',
          'seaBiomeZoom' => 'BIOME_SEA',
          'caveBiomeZoom' => 'CAVE_LAND',
          _ => null,
        };
      }
    }
    if (c.type == 'dimensions' &&
        c.trail.length == 1 &&
        (c.trail.first == 'hydrology' && key == 'density' ||
            c.trail.first == 'hydrologyPolicy' &&
                ['pondDensity', 'rainfall'].contains(key))) {
      return 'RIVER';
    }
    return null;
  }

  Uint8List draw(num v) {
    final c = widget.cursor;
    final size = widget.expanded == null ? 120 : 320;
    final doc = withSetting(c.document, [...c.trail, widget.field], v);
    if (layer == 'NOISE') {
      return NoiseSketch(
        widget.source,
        c.app.noiseAtlas,
        widget.seed,
      ).sample(NoiseRequest(c.path, size: size), override: doc).image();
    }
    final regional = c.type == 'regions';
    return sketch(
      widget.source,
      MapRequest(
        layer!,
        region: regional ? loadKey(c.path) : null,
        size: size,
        scale: (layer == 'RIVER' ? 1080 : 1920) / size,
        borders: layer == 'REGION',
        water: layer == 'RIVER',
      ),
      widget.seed,
      overrides: {regional ? c.path : widget.source.dimension: doc},
    ).image;
  }

  void schedule() {
    if (layer == null || timer?.isActive == true) return;
    timer = Timer(const Duration(milliseconds: 50), () {
      if (!mounted) return;
      try {
        before ??= draw(widget.value);
        final candidate = updated;
        after = candidate == null || candidate == widget.value
            ? before
            : draw(candidate);
        error = null;
      } catch (_) {
        error = 'Sketch unavailable for this resource. Check the linked settings in Design.';
        after = null;
      }
      setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    updated = widget.initial;
    schedule();
  }

  @override
  void didUpdateWidget(_SettingPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded ||
        oldWidget.source != widget.source ||
        oldWidget.seed != widget.seed ||
        oldWidget.value != widget.value) {
      updated = null;
      before = after = null;
      error = null;
      schedule();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void stage(num? n) {
    setState(() => updated = n);
    schedule();
  }

  @override
  Widget build(BuildContext context) {
    final scale = widget.scale, current = widget.value;
    final c = widget.cursor;
    final v = updated ?? current;
    final out = v < scale.low || v > scale.high;
    final changed =
        updated != null && (updated != current || !c.has(widget.field));
    final caption = switch (layer) {
      'NOISE' => 'Noise',
      'RIVER' => 'Water',
      'BIOME_LAND' => 'Land biomes',
      'BIOME_SEA' => 'Sea biomes',
      'CAVE_LAND' => 'Cave biomes',
      'REGION' => 'Regions',
      _ => 'Land and water',
    };
    final side = widget.expanded ?? 102;
    Widget tile(String title, Uint8List? image) => Expanded(
      child: stack([
        label(title, size: 11, muted: true),
        Container(
          height: side,
          color: c.app.paint.inset,
          child: Center(
            child: image == null
                ? label('…', muted: true)
                : Image.memory(
                    image,
                    width: side,
                    height: side,
                    alt: '$title $caption sketch',
                  ),
          ),
        ),
      ], gap: 4),
    );
    return stack([
      Row(
        children: [
          Expanded(
            child: label(
              scale.suggested ? 'Suggested range' : 'Range',
              bold: true,
              size: 12,
            ),
          ),
          label(
            scale.display(v),
            mono: true,
            size: 12,
            color: c.app.paint.link,
          ),
        ],
      ),
      if (out)
        hint(
          'The current value falls outside this range. Use the field for an exact value.',
        ),
      Slider(
        label: 'Adjust value',
        min: scale.low.toDouble(),
        max: scale.high.toDouble(),
        value: v.clamp(scale.low, scale.high).toDouble(),
        onChanged: (n) => stage(scale.fromSlider(n)),
      ),
      Row(
        children: [
          label(scale.display(scale.low), muted: true, size: 11, mono: true),
          const Spacer(),
          label(scale.display(scale.high), muted: true, size: 11, mono: true),
        ],
      ),
      if (scale.examples.isNotEmpty)
        bar([
          for (final e in scale.examples.entries)
            tool(
              e.key,
              () => stage(e.value),
              active: e.value == v,
              padding: 6,
              tip: '${e.key} · ${scale.display(e.value)}',
            ),
        ], gap: 3),
      if (layer != null) ...[
        c.app.rule(),
        if (error != null)
          hint(error!)
        else ...[
          Row(
            children: [
              Expanded(
                child: label(
                  '$caption sketch   ·   Seed ${widget.seed}',
                  muted: true,
                  size: 11,
                ),
              ),
              if (widget.expanded == null)
                tool(
                  'Expand comparison',
                  () {
                    final cursor = widget.cursor,
                        field = widget.field,
                        seed = widget.seed,
                        original = widget.source,
                        staged = updated;
                    cursor.app.panel(
                      'Compare ${words('$field').toLowerCase()}',
                      (w, h) => scroll(
                        _SettingPreview(
                          cursor,
                          field,
                          scale,
                          current,
                          seed,
                          original,
                          expanded: math.min(310.0, (w - 6) / 2),
                          initial: staged,
                        ),
                        h,
                      ),
                    );
                  },
                  icon: ArcaneIcon.maximize,
                  height: 22,
                  padding: 3,
                ),
            ],
          ),
          Row(
            spacing: 6,
            children: [tile('Current', before), tile('Preview', after)],
          ),
        ],
      ],
      if (changed) ...[
        label(
          '${c.has(widget.field) ? current : "Default $current"}  →  $v',
          mono: true,
          size: 12,
          wrap: true,
        ),
        bar([
          action('Apply value', () {
            c.app.closePanel();
            c.put(widget.field, v);
          }, primary: true),
          tool('Discard', () => stage(null)),
        ]),
      ] else if (!c.has(widget.field))
        bar([
          action('Add setting', () {
            c.app.closePanel();
            c.put(widget.field, current);
          }, primary: true),
        ]),
    ], gap: 6);
  }
}
