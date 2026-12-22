part of 'studio.dart';

class _ObjectTrial extends StatefulWidget {
  final _Studio app;
  final String owner, object;
  final Model? model;
  final double width, height;
  const _ObjectTrial(
    this.app,
    this.owner,
    this.object,
    this.model,
    this.width,
    this.height, {
    super.key,
  });
  @override
  State<_ObjectTrial> createState() => _ObjectTrialState();
}

class _ObjectTrialState extends State<_ObjectTrial> {
  _Studio get app => widget.app;
  String chance = '0.1',
      density = '1',
      spacing = '0',
      shift = '0',
      mode = 'CENTER_HEIGHT';
  String tab = 'Placed', anchor = 'Ground';
  bool waterloggable = false;
  late final cx = app.cx - app.cx % 32, cz = app.cz - app.cz % 32;
  late final worldSeed = app.seed;
  late final source = app.pack;
  Pack? original;
  int? cut;
  ObjectPlacement? trial;
  String? issue;
  LiveRegion? before, after;
  RegionDifference? difference;
  int revision = 0, fit = 0;
  SliceCamera? camera;
  bool comparing = false;
  bool get stale => app.history?.current != source;

  @override
  void initState() {
    super.initState();
    update();
  }

  @override
  void dispose() {
    revision++;
    before?.dispose();
    after?.dispose();
    super.dispose();
  }

  LiveRegion worker() =>
      LiveRegion(app.host.createBiomeWorker(), refresh, noise: app.noiseAtlas);

  void refresh() {
    if (!mounted) return;
    setState(() {});
    if (!comparing &&
        difference == null &&
        before?.ready == true &&
        after?.ready == true &&
        trial != null) {
      compare();
    }
  }

  Future<void> compare() async {
    final id = revision;
    bool current() => mounted && revision == id;
    comparing = true;
    try {
      final result = await RegionDifference.compare(
        before!.area!,
        after!.area!,
        current,
      );
      if (current()) setState(() => difference = result);
    } on FormatException catch (error) {
      if (current()) setState(() => issue = error.message);
    } finally {
      if (current()) comparing = false;
    }
  }

  void update() {
    revision++;
    comparing = false;
    difference = null;
    issue = null;
    try {
      if (original == null) {
        final baseline = terrainSource(source, widget.owner);
        cut = app.host.hasEngine ? terrainRoofCut(baseline) : null;
        original = baseline;
      }
      final distance = int.tryParse(spacing) ?? -1;
      trial = ObjectPlacement(
        source,
        widget.owner,
        widget.object,
        chance: double.tryParse(chance) ?? double.nan,
        density: distance > 0 ? 1 : int.tryParse(density) ?? 0,
        separation: distance,
        shift: int.tryParse(shift) ?? 129,
        mode: mode,
        underwater: mode != 'CEILING_HANG' && anchor == 'Underwater',
        onwater: mode != 'CEILING_HANG' && anchor == 'On water',
        waterloggable:
            mode != 'CEILING_HANG' && anchor != 'Underwater' && waterloggable,
      );
      (after ??= worker()).follow(trial!.preview, worldSeed, cx, cz);
    } on FormatException catch (e) {
      trial = null;
      issue = e.message;
    }
  }

  void edit(void Function() write) => setState(() {
    write();
    tab = 'Placed';
    update();
  });

  void apply() {
    final placement = trial;
    if (placement == null || stale) return;
    app.change(() => app.history!.edit(placement.draft));
    app.closePanel();
    app.openResource(widget.owner, trail: ['objects', placement.index]);
  }

  void focus() {
    final point = difference?.nearest;
    final area = after?.area;
    if (point == null || area == null) return;
    final limits = area.limits;
    SliceRange around(int center, SliceRange limit, int low, int high) =>
        (math.max(limit.$1, center - low), math.min(limit.$2, center + high));
    final size = widget.model?.size;
    final radius = math.max(
      16,
      math.max(size?.width ?? 0, size?.depth ?? 0) + 4,
    );
    final box = (
      x: around(point.x, limits.x, radius, radius),
      y: around(point.y, limits.y, math.max(16, (size?.height ?? 0) + 5), 12),
      z: around(point.z, limits.z, radius, radius),
    );
    setState(() {
      camera = SliceCamera(
        yaw: camera?.yaw ?? math.pi * .25,
        pitch: camera?.pitch ?? .58,
        bounds: box,
        limits: limits,
        pivot: box,
        axis: 'Y',
        section: false,
        x: cx,
        z: cz,
      );
      tab = 'Placed';
      fit++;
    });
  }

  Widget field(
    String name,
    String text,
    void Function(String) write,
    String tip,
  ) => Row(
    children: [
      Expanded(
        child: Tooltip(message: tip, child: label(name, size: 12)),
      ),
      SizedBox(
        width: 106,
        child: _FieldFrame(
          TextInput(
            key: ValueKey(name),
            name: name,
            fullWidth: true,
            borderless: true,
            placeholder: name,
            value: text,
            size: ComponentSize.sm,
            onChanged: (value) => edit(() => write(value)),
          ),
        ),
      ),
    ],
  );

  Widget settings() {
    final separated = (int.tryParse(spacing) ?? 0) > 0;
    const modes = {
      'CENTER_HEIGHT': 'Rest the object on the center column.',
      'MIN_HEIGHT': 'Use the lowest column in the footprint.',
      'MAX_HEIGHT': 'Use the highest column in the footprint.',
      'STILT': 'Extend the lowest layer to the ground.',
      'PAINT': 'Follow the terrain height at each column.',
      'CEILING_HANG': 'Hang from a carved roof. Requires a cave placement.',
    };
    return inset(
      stack([
        app.group('Distribution'),
        field(
          'Chance per chunk',
          chance,
          (v) => chance = v,
          '0 skips the chunk and 1 always attempts placement.',
        ),
        field(
          'Spacing',
          spacing,
          (v) => spacing = v,
          'Minimum distance in blocks between origins. Set 0 to use density.',
        ),
        if (!separated)
          field(
            'Density per chunk',
            density,
            (v) => density = v,
            'Attempts in each accepted chunk.',
          )
        else
          hint('Spacing allows one candidate per chunk.'),
        app.rule(),
        app.group('Placement mode'),
        for (final entry in modes.entries)
          app.rowItem(
            entry.key,
            () => edit(() => mode = entry.key),
            active: mode == entry.key,
            tip: entry.value,
          ),
        field(
          'Y offset',
          shift,
          (v) => shift = v,
          'Move the object up or down by up to 128 blocks.',
        ),
        app.rule(),
        if (mode != 'CEILING_HANG') ...[
          app.group('Surface'),
          bar([
            for (final name in ['Ground', 'On water', 'Underwater'])
              tool(
                name,
                () => edit(() => anchor = name),
                active: anchor == name,
                tab: true,
                padding: 5,
              ),
          ], gap: 2),
          if (anchor == 'Underwater')
            hint('Iris waterlogs supported blocks where they replace water.')
          else
            _switch(
              label: 'Waterlog supported blocks',
              value: waterloggable,
              onChanged: (v) => edit(() => waterloggable = v),
            ),
        ],
        if (mode == 'CEILING_HANG')
          hint(
            'Targets carved ceilings. Switch to Original and focus changes to inspect a cave.',
          ),
        if (shift != '0' && mode == 'STILT')
          hint('Stilts extend from the shifted base.'),
        if (issue != null) hint(issue!),
        if (stale)
          hint(
            'The draft changed. Reopen placement to use the latest version.',
          ),
      ], gap: 5),
      x: 10,
      y: 6,
    );
  }

  Widget viewport(double height) {
    final instance = tab == 'Original' ? before : after;
    final area = instance?.area;
    final error = instance?.error;
    final model = tab == 'Object' ? widget.model : null;
    if (model == null && instance == null && issue != null) {
      return _RegionLoader(issue!, height, failed: true);
    }
    if (model == null && (area == null || error != null)) {
      return _RegionLoader(
        error ?? instance?.status ?? 'Preparing terrain…',
        height,
        failed: error != null,
      );
    }
    return _TerrainView(
      key: ValueKey((fit, model != null)),
      model: model,
      area: model == null ? area : null,
      live: model == null ? instance : null,
      initial: model == null ? cut : null,
      savedCamera: model == null ? camera : null,
      saveCamera: model == null ? (value) => camera = value : null,
      atlas: app.widget.atlas,
      height: height,
      caption: 'Placement preview',
      example: false,
      minimal: true,
      save: (bytes) => app.run(() => app.host.save('placement.png', bytes)),
    );
  }

  Widget scene(double height) {
    final session = tab == 'Original' ? before : after;
    final result = difference;
    final point = result?.nearest;
    final detail = tab == 'Object'
        ? 'Selected model'
        : (tab == 'Placed' && issue != null)
        ? 'Last valid preview'
        : session?.error ?? session?.status ?? '';
    final note = issue != null
        ? 'Check placement settings'
        : result != null
        ? result.blocks == 0
              ? 'No blocks changed in this region'
              : '${result.blocks} changed blocks  ·  ${result.columns} columns'
        : comparing
        ? 'Comparing blocks…'
        : before == null
        ? 'Choose Original to compare blocks'
        : 'Waiting for both regions…';
    return stack([
      Row(
        children: [
          for (final name in [
            'Placed',
            if (original != null) 'Original',
            if (widget.model != null) 'Object',
          ])
            tool(
              name,
              () => setState(() {
                tab = name;
                if (name == 'Original') {
                  (before ??= worker()).follow(original!, worldSeed, cx, cz);
                }
              }),
              tab: true,
              active: tab == name,
              padding: 6,
            ),
          const Expanded(child: SizedBox()),
          if (session?.error != null && session?.input != null)
            tool(
              'Retry placement preview',
              () => setState(() {
                session!.follow(
                  session.input!.pack,
                  worldSeed,
                  cx,
                  cz,
                  force: true,
                );
              }),
              icon: ArcaneIcon.refreshCw,
            ),
          if (point != null)
            tool(
              'Focus changed blocks',
              focus,
              icon: ArcaneIcon.focus,
              tip:
                  'Inspect changed terrain at X ${point.x}   Y ${point.y}   Z ${point.z}',
            ),
          tool(
            'Fit region',
            () => setState(() {
              camera = null;
              before?.terrainSlice = null;
              after?.terrainSlice = null;
              fit++;
            }),
            icon: ArcaneIcon.maximize,
          ),
        ],
      ),
      app.rule(),
      Container(color: app.paint.editor, child: viewport(height - 96)),
      inset(
        stack([
          label(detail, size: 11, muted: true),
          Tooltip(
            message: 'Differences include effects on other generated features.',
            child: label(note, size: 12),
          ),
        ], gap: 5),
        x: 8,
        y: 5,
      ),
    ], gap: 3);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final wide = widget.width >= 760 && h >= 420;
    final body = math.max(120.0, h - 86);
    final header = Row(
      children: [
        Expanded(
          child: label(
            '${widget.object}   →   ${widget.owner}',
            mono: true,
            size: 12,
          ),
        ),
        if (widget.width >= 525)
          label(
            'r.${cx ~/ 32}.${cz ~/ 32}   ·   Seed $worldSeed',
            size: 11,
            muted: true,
          ),
      ],
    );
    final actions = Row(
      children: [
        const Expanded(child: SizedBox()),
        action('Cancel', app.closePanel, quiet: true),
        action(
          'Add placement',
          trial == null || stale ? null : apply,
          primary: true,
        ),
      ],
    );
    if (!wide) {
      return scroll(
        stack([header, scene(392), settings(), actions], gap: 6),
        h,
      );
    }
    return stack([
      header,
      app.rule(),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: scene(body)),
          Container(width: 1, height: body, color: app.paint.divider),
          SizedBox(
            width: 300,
            child: scroll(settings(), body, id: 'placement-controls'),
          ),
        ],
      ),
      app.rule(),
      actions,
    ], gap: 5);
  }
}
