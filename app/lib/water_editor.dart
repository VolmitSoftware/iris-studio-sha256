part of 'studio.dart';

class _WaterState {
  String tab = 'Climate', file = '', view = 'Channel';
  int tier = 1, revision = 0;
  final via = <String, String>{};
  Object? key, modelKey;
  Model? model;
  Pixels? frame;
  _FieldArea? area;
  (int, int)? measuredRegion;
  Pack? _source;
  Pack get source => _source!;
  late final terrain = _DraftTerrain();
  bool fluidsOnly = false;
  bool get underground => view == 'Region caves';
  bool get volume => view == '3D' || underground;
  String get imageName => '${source.key}-${underground ? "cave-fluids" : "water"}.png';
  bool get material => view == 'Channel' || view == 'Pond';
  PreviewLink? link;
  late final cameras = <String, SliceCamera>{};
  WaterPolicy? resolved;
  _FieldArea currentArea(int cx, int cz) => area ??= (
    x: (cx - cx % 32) * 16 + 256,
    z: (cz - cz % 32) * 16 + 256,
    span: 512,
  );
  void prepare(_Studio app, String target) {
    if (file != target) {
      file = target;
      if (!file.startsWith('dimensions/')) tab = 'Policy';
    }
    final next = (app.pack, file, app.seed, jsonEncode(via));
    if (key == next && _source != null) return;
    if (volume) frame = null;
    key = next;
    resolved = WaterPolicy(app.index, file, via);
    final root = resolved!.path.last;
    _source = root.startsWith('dimensions/') && root != app.pack.dimension
        ? terrainSource(app.pack, root)
        : app.pack;
  }
}

extension _WaterEditor on _Studio {
  void waterTemplate(_Fields hydro) {
    pickValue(
      'Water templates',
      '',
      [
        for (final e in waterTemplates.entries)
          _Option(e.key, e.value.keys.map(words).join(' · ')),
      ],
      (name) {
        hydro.update((h) => applyWaterTemplate(h, name));
        setState(() {
          final ui = waterUI;
          ui.tab = switch (name) {
            'Lake country' || 'Oases' => 'Ponds',
            'Underground river' => 'Caves',
            'Tidal caves' => 'Coasts',
            _ => 'Channels',
          };
          if (ui.material) ui.view = ui.tab == 'Ponds' ? 'Pond' : 'Channel';
          if (ui.tab == 'Channels') {
            final tiers = waterRows(
              objectOrEmpty(pack.read(hydro.file)['hydrology']),
              'tiers',
            );
            ui.tier = tiers
                .indexWhere(
                  (t) =>
                      t['name'] ==
                      (name == 'Mountain stream' ? 'stream' : 'major'),
                )
                .clamp(0, math.max(0, tiers.length - 1));
          }
        });
      },
    );
  }

  void sampleWater(_WaterState ui) {
    setState(() {
      ui.view = 'Map';
      ui.link = previewLink?.supportsMaps == true ? previewLink : null;
      ui.revision++;
    });
  }

  Widget waterScene(_WaterState ui, double height) {
    final policy = ui.resolved!;
    final dim = policy.path.last.startsWith('dimensions/')
        ? policy.path.last
        : pack.dimension;
    final data = objectOrEmpty(pack.read(dim)['hydrology']);
    if (ui.volume) {
      final area = ui.currentArea(cx, cz);
      return _DraftWorld(
        this, ui.source, seed, (area.x / 512).floor(), (area.z / 512).floor(),
        host.hasEngine && !ui.underground ? terrainRoofCut(ui.source) : null,
        cavities: ui.underground,
        height: height,
        water: ui,
        detached: waterWindows.containsValue(ui),
        key: ValueKey((ui.file, dim)),
      );
    }
    if (ui.view == 'Map') {
      final link = dim == pack.dimension && previewLink == ui.link ? ui.link : null;
      final size = link == null ? 512 : 384;
      final area = ui.currentArea(cx, cz);
      return _DraftField(
        this,
        ui.source,
        seed,
        height,
        MapRequest(
          'RIVER',
          x: area.x,
          z: area.z,
          size: size,
          scale: (area.span / size).clamp(.25, 16.0),
          borders: false,
          shading: shading,
        ),
        editor: ui,
        revision: ui.revision,
        link: link,
        key: ValueKey(ui.file),
      );
    }
    final tiers = waterRows(data, 'tiers');
    ui.tier = ui.tier.clamp(0, math.max(0, tiers.length - 1));
    final tier = tiers.isEmpty ? riverTiers.first : tiers[ui.tier];
    final pond = ui.view == 'Pond';
    final key = (ui.key, ui.tier, pond);
    if (ui.modelKey != key) {
      ui.model = waterSection(
        ui.source,
        data,
        policy.values,
        tier,
        seed,
        pond: pond,
      );
      ui.modelKey = key;
    }
    final mode = ui.view;
    return _TerrainView(
      key: ValueKey((ui.file, mode)),
      model: ui.model,
      savedCamera: ui.cameras[mode],
      saveCamera: (value) => ui.cameras[mode] = value,
      atlas: widget.atlas,
      height: height,
      caption: 'Water section',
      example: false,
      minimal: true,
      capture: (frame) => ui.frame = frame,
      save: (bytes) => run(() async {
        await host.save('${pack.key}-water.png', bytes);
      }),
    );
  }

  Widget detachedWater(String key, double height) {
    final ui = waterWindows[key]!;
    final available = pack.files.containsKey(ui.file);
    if (available) ui.prepare(this, ui.file);
    final map = ui.view == 'Map';
    return stack([
      Container(
        height: 34,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            Expanded(
              child: label(
                '${loadKey(ui.file)}  /  ${ui.view}',
                bold: true,
                size: 12,
              ),
            ),
            tool('Dock Preview', () => dock(key), icon: ArcaneIcon.panelRight),
          ],
        ),
      ),
      if (!available)
        hint('This resource is missing from the draft.')
      else if (height > 140)
        if (map)
          scroll(
            waterScene(ui, math.max(96, height - 150)),
            height - 35,
            id: key,
          )
        else
          waterScene(ui, height - 35),
    ], gap: 0);
  }

  void editWaterAt(String file) {
    if (view == 'Rivers') {
      final ui = waterWindows['Hydrology/$file'] ?? waterUI;
      if (ui.file == file || !waterWindows.containsValue(ui)) {
        ui.area = (x: mapX, z: mapZ, span: mapScale * 512);
      }
    }
    openTool('Hydrology');
    selectToolFile(file);
  }

  Widget waterDesigner(double w, double h, Json doc) {
    final detached = waterWindows['Hydrology/$path'];
    if (detached != null) {
      waterUI = detached;
    } else if (waterWindows.containsValue(waterUI)) {
      waterUI = _WaterState();
    }
    final ui = waterUI;
    ui.prepare(this, path);
    final policy = ui.resolved!;
    final dim = policy.path.last.startsWith('dimensions/')
        ? policy.path.last
        : pack.dimension;
    final linked = dim == path ? doc : pack.read(dim);
    final data = objectOrEmpty(linked['hydrology']);
    final hydro = _Fields(this, linked, file: dim).child('hydrology');
    final tiers = waterRows(data, 'tiers');
    ui.tier = ui.tier.clamp(0, math.max(0, tiers.length - 1));
    final tier = tiers.isEmpty ? riverTiers.first : tiers[ui.tier];
    final pond = ui.view == 'Pond';
    final issues = waterIssues(data, policy.values);
    final isDim = fileType == 'dimensions';
    void select(String name) => setState(() {
      ui.tab = name;
      if (ui.material) {
        if (name == 'Channels') ui.view = 'Channel';
        if (name == 'Ponds') ui.view = 'Pond';
      }
    });
    final tabs = isDim
        ? [
            'Climate',
            'Channels',
            'Ponds',
            'Coasts',
            'Caves',
            'Fluids',
            'Policy',
          ]
        : ['Policy'];
    final actions = stack([
      previewToolbar(
        [
          if (isDim) action('Water templates', () => waterTemplate(hydro)),
          if (!isDim) action('Dimension water', () => selectToolFile(dim)),
          if (dim == pack.dimension) action('Rivers map', () {
            if (!ui.material && ui.area != null) {
              mapX = ui.area!.x;
              mapZ = ui.area!.z;
              mapScale = (ui.area!.span / 512).clamp(.25, 16.0);
            }
            showView('Rivers');
          }),
          if (dim == pack.dimension && previewLink?.supportsMaps == true)
            action('Sample water', () => sampleWater(ui)),
        ],
        available: dim == pack.dimension,
        maps: true,
      ),
      bar([
        for (final name in ['Channel', 'Pond', 'Map', '3D', 'Region caves'])
          tool(
            name,
            () => setState(() {
              if (ui.view == name) return;
              if (name == '3D' || name == 'Region caves') {
                final (x, z) = ui.measuredRegion ?? (
                  ((ui.area?.x ?? cx * 16) / 512).floor(),
                  ((ui.area?.z ?? cz * 16) / 512).floor(),
                );
                ui.area = (x: x * 512 + 256, z: z * 512 + 256, span: 512);
              }
              ui.frame = null;
              ui.measuredRegion = null;
              ui.view = name;
            }),
            tip: switch (name) {
              '3D' => 'Preview terrain at the selection or map center',
              'Region caves' => 'Inspect enclosed water and lava in this region',
              _ => name,
            },
            active: ui.view == name,
            tab: true,
          ),
        if (ui.underground)
          tool(
            'Fluids only',
            () => setState(() {
              ui.fluidsOnly = !ui.fluidsOnly;
              ui.frame = null;
            }),
            icon: ArcaneIcon.waves,
            active: ui.fluidsOnly,
            tip: ui.fluidsOnly ? 'Show cave openings' : 'Hide dry openings to isolate water and lava',
          ),
        if (ui.view == 'Map')
          tool(
            'Fit current region',
            () => setState(() {
              final area = ui.area;
              final (rx, rz) = ui.measuredRegion ?? (
                ((area?.x ?? mapX) / 512).floor(),
                ((area?.z ?? mapZ) / 512).floor(),
              );
              ui.measuredRegion = null;
              ui.area = (x: rx * 512 + 256, z: rz * 512 + 256, span: 512);
            }),
            icon: ArcaneIcon.focus,
          )
        else
          tool(
            'Save water image',
            () => run(() async {
              final frame = ui.frame;
              if (frame == null) return;
              await host.save(ui.imageName, frame.png());
            }),
            icon: ArcaneIcon.download,
          ),
      ], gap: 3),
      if (data['enabled'] != true)
        bar([
          hint('Hydrology is off in ${loadKey(dim)}.'),
          action(
            'Enable hydrology',
            () => hydro.set('enabled', true),
            primary: true,
          ),
        ]),
      if (viewError.isNotEmpty) hint(viewError),
      if (ui.view == 'Channel' || ui.tab == 'Channels')
        bar([
          for (final (i, row) in tiers.indexed)
            tool(
              '${row["name"] ?? "Tier ${i + 1}"}',
              () => setState(() => ui.tier = i),
              active: i == ui.tier,
            ),
        ]),
    ], gap: 7);
    final scene = inset(
      stack([
        if (detached == null) ...[
          actions,
          waterScene(ui, math.max(190.0, h * .53)),
          if (ui.material)
            hint(
              'Material sketch   ·   ${pond ? "Pond" : "${tier["name"] ?? "Stream"} bank"}   ·   Iris determines the watercourse and depth from terrain.',
            ),
        ],
        for (final issue in issues) hint(issue),
        waterSummary(policy, data),
      ], gap: 7),
    );
    final controls = stack([
      if (detached != null) ...[
        actions,
        waterSummary(policy, data),
        for (final issue in issues) hint(issue),
      ],
      if (isDim)
        bar([
          for (final t in tabs)
            tool(
              t,
              () => select(t),
              active: ui.tab == t,
              tab: true,
              padding: 7,
            ),
        ], gap: 2)
      else
        heading('${words(fileType)}   /   ${loadKey(path)}'),
      switch (ui.tab) {
        'Climate' => waterClimate(hydro),
        'Channels' => waterChannels(hydro, tiers),
        'Ponds' => waterPonds(hydro),
        'Coasts' => waterCoasts(hydro),
        'Caves' => waterCaves(hydro, linked),
        'Fluids' => waterFluids(hydro),
        _ => waterPolicy(
          _Fields(this, doc).child('hydrologyPolicy'),
          policy,
          data,
        ),
      },
    ], gap: 8);
    return splitView(
      w,
      h,
      scene,
      controls,
      width: 348,
      id: 'water-$path-${ui.tab}',
    );
  }

  Widget waterSummary(WaterPolicy policy, Json hydro) {
    final climate = objectOrEmpty(hydro['climate']);
    final dry = policy.at(
      numberOr(climate['dryRainfall'], 0).toDouble(),
      hydro,
    );
    final wet = policy.at(1, hydro);
    String range(num a, num b) => a == b
        ? a.toStringAsFixed(2)
        : '${a.toStringAsFixed(2)}–${b.toStringAsFixed(2)}';
    return stack([
      rule(),
      group('Effective policy'),
      bar([
        for (final resource in policy.path.reversed)
          tool(
            resource,
            () => selectToolFile(resource),
            active: resource == path,
          ),
      ]),
      for (final item in policy.parents.entries)
        if (item.value.length > 1)
          enumRow(
            'Parent for ${item.key}',
            policy.viaValue(item.key),
            item.value,
            (file) => setState(() => waterUI.via[item.key] = file),
            title: 'Inside ${loadKey(item.key)}',
          ),
      hint(
        'Rainfall ×${range(dry.rain, wet.rain)}     Pond density ×${range(dry.ponds, wet.ponds)}     Drawdown ${dry.drawdown == wet.drawdown ? dry.drawdown : "${wet.drawdown}–${dry.drawdown}"} blocks',
      ),
      if (hydro['enabled'] != true)
        hint('These settings apply when hydrology is enabled.'),
      if (policy.values['streams'] == 'BLOCK')
        hint(
          'No local stream sources. Channels can still arrive from upstream.',
        ),
      if (policy.values['ponds'] == 'BLOCK')
        hint('This area cannot start a pond or lake.'),
      for (final e in policy.sources.entries)
        Row(
          spacing: 6,
          children: [
            Expanded(child: label(words(e.key), muted: true, size: 12)),
            Expanded(
              child: label(
                policy.values[e.key] is List
                    ? '${policy.values[e.key].length} selected'
                    : '${policy.values[e.key]}',
                size: 12,
              ),
            ),
            Expanded(
              child: rowItem(
                'Source ${e.key}',
                () => selectToolFile(e.value),
                text: e.value,
                height: 24,
              ),
            ),
          ],
        ),
    ], gap: 5);
  }

  Widget waterPolicy(_Fields f, WaterPolicy policy, Json hydro) {
    final v = policy.values, local = objectOrEmpty(f.object);
    Widget inherit(String key, Widget control) {
      return Row(
        spacing: 3,
        children: [
          Expanded(child: control),
          if (local.containsKey(key))
            tool('Inherit $key', () => f.set(key, null), icon: ArcaneIcon.undo2)
          else
            SizedBox(width: 27, child: label('↳', size: 13, muted: true)),
        ],
      );
    }

    final w = f.child('wetness', prefix: 'Wetness');
    final bounds = objectOrEmpty(v['wetness']);
    return stack([
      bar([
        action(
          'Policy templates',
          () => pickValue('Policy templates', '', [
            for (final e in waterPolicies.entries)
              _Option(e.key, e.value.keys.map(words).join(' · ')),
          ], (s) => f.update((d) => d.addAll(waterPolicies[s]!))),
        ),
        if (local.isNotEmpty)
          tool('Inherit all', () => mutate((d) => d.remove('hydrologyPolicy'))),
      ]),
      hint(
        'An arrow marks an inherited value. Restore a local setting to follow the parent again.',
      ),
      for (final key in ['rainfall', 'pondDensity'])
        inherit(key, f.numeric(key, numberOr(v[key], 1))),
      inherit(
        'climateZones',
        f.toggle('climateZones', v['climateZones'] == true),
      ),
      inherit('wetness', group('Wetness bounds')),
      w.numeric('min', numberOr(bounds['min'], 0), title: 'Minimum'),
      w.numeric('max', numberOr(bounds['max'], 1), title: 'Maximum'),
      hint(
        'A local range replaces both parent bounds. Omitted ends use 0 and 1.',
      ),
      for (final key in ['streams', 'ponds'])
        inherit(key, f.choice(key, '${v[key]}', ['ALLOW', 'BLOCK'])),
      inherit(
        'fluid',
        waterFluidRow(f, hydro, fallback: v['fluid'] ?? 'Tier or pond'),
      ),
      inherit(
        'shoreBiomeWidth',
        f.numeric(
          'shoreBiomeWidth',
          numberOr(v['shoreBiomeWidth'], 0),
          title: 'Shore width',
        ),
      ),
      inherit(
        'shoreBiomes',
        f.references(
          'shoreBiomes',
          'biomes',
          allowEmpty: true,
          single: 'shore biome',
        ),
      ),
      inherit('decorators', waterPlantsEditor(f, allowEmpty: true)),
    ], gap: 7);
  }

  Widget waterClimate(_Fields f) {
    final c = f.child('climate', prefix: 'Climate'),
        d = f.child('drainage'),
        b = f.child('deformation');
    return stack([
      f.toggle('enabled', false, 'Enable hydrology'),
      f.numeric('density', 1, title: 'Water density'),
      group('Wet and dry zones'),
      c.toggle('enabled', false, 'Climate zones'),
      c.style('style', title: 'Climate', zoom: 24),
      c.numeric('dryness', .5),
      c.numeric('transition', .1),
      c.numeric('dryRainfall', 0),
      group('Drainage'),
      d.numeric('breachDepth', 24),
      d.numeric('headRelief', 1),
      d.toggle('wetnessThinning', true),
      d.numeric('minHeadKeep', .25),
      d.numeric('fillEpsilon', .001),
      d.numeric('saturationCatchment', 4194304, title: 'Flow limit'),
      group('Terrain shaping'),
      b.numeric('maxFill', 6),
      b.numeric('bankSlope', .2),
      b.numeric('bankSteepFactor', 3.5, title: 'Steepness'),
      b.numeric('bankNoise', .2),
      b.toggle('caveMask', true, 'Seal cave roofs below water'),
      f.numeric('prefetchRings', 1),
      f.toggle('persist', true, 'Keep water plans'),
    ], gap: 7);
  }

  Widget waterFluidRow(
    _Fields field,
    Json hydro, {
    String key = 'fluid',
    String fallback = 'water',
    String? title,
    void Function(String)? onSelect,
  }) {
    final fluids = index.sharedFluids(field.file) ?? activeFluids(hydro);
    if (fluids.isEmpty) {
      return hint('Add a common fluid profile to the dimensions using this resource.');
    }
    return enumRow(
      field.name(key),
      '${field.get(key, fallback)}',
      fluids,
      onSelect ?? (s) => field.set(key, s),
      title: title ?? words(key),
    );
  }

  Widget waterPlantsEditor(_Fields f, {bool allowEmpty = false}) {
    final plants = f.get('decorators');
    return stack([
      group('Water plants'),
      bar([
        action(
          'Add water plant',
          () => pickValue('Water plants', '', [
            for (final e in waterPlants.entries)
              _Option(e.key, e.value['partOf']),
          ], (s) => f.append('decorators', waterPlants[s]!)),
        ),
        if (allowEmpty) tool('No plants', () => f.set('decorators', [])),
      ]),
      if (plants is List && plants.isEmpty && allowEmpty)
        hint('This policy suppresses the inherited plants.'),
      if (plants is List)
        for (final (i, raw) in plants.indexed) ...[
          Row(
            children: [
              Expanded(
                child: rowItem(
                  'Water plant ${i + 1}',
                  () => f.child('decorators').open(i),
                  text: raw is Json
                      ? '${raw["partOf"] ?? "Plant ${i + 1}"}'
                      : '$raw',
                ),
              ),
              tool(
                'Remove plant ${i + 1}',
                () => f.removeAt('decorators', i),
                icon: ArcaneIcon.x,
              ),
            ],
          ),
          if (raw is Json)
            waterPlant(
              f.child('decorators').child(i, prefix: 'Plant ${i + 1}'),
            ),
        ],
    ], gap: 5);
  }

  Widget waterPlant(_Fields f) => stack([
    f.blocks(required: true, title: 'Plant blocks'),
    f.numeric('chance', .1),
    f.numeric('stackMin', 1),
    f.numeric('stackMax', 1),
  ], gap: 5);

  _Fields waterRow(
    _Fields f,
    String key,
    List<Json> rows,
    int i,
    String prefix,
  ) {
    final dummy = <String, dynamic>{
      ...f.doc,
      'hydrology': {...objectOrEmpty(f.object), key: rows},
    };
    return _Fields(
      this,
      dummy,
      file: f.file,
      trail: ['hydrology', key, i],
      prefix: prefix,
      initialize: (root) {
        final hydro = root.putIfAbsent('hydrology', () => <String, dynamic>{});
        if (hydro is! Json) {
          throw const FormatException('Check hydrology settings.');
        }
        hydro.putIfAbsent(key, () => Schemas.copy(rows));
      },
    );
  }

  Widget waterChannels(_Fields hydro, List<Json> tiers) {
    final ui = waterUI, i = waterUI.tier;
    void add() {
      final rows = waterRows(objectOrEmpty(hydro.object), 'tiers');
      final high = rows.fold<num>(
        0,
        (v, item) => math.max(v, numberOr(item['minCatchment'], 1500)),
      );
      rows.add({
        'name': 'channel-${rows.length + 1}',
        'minCatchment': (high + 1500).clamp(0, 1073741824),
        'halfWidth': [2, 8],
      });
      ui.tier = rows.length - 1;
      hydro.set('tiers', rows);
    }

    if (tiers.isEmpty) return action('Add tier', add);
    final f = waterRow(hydro, 'tiers', tiers, i, 'Tier');
    final delta = f.child('delta', prefix: 'Delta'),
        estuary = f.child('estuary', prefix: 'Estuary');
    return stack([
      bar([
        action('Add tier', add),
        if (tiers.length > 1)
          tool(
            'Remove tier',
            () => hydro.set('tiers', [...tiers]..removeAt(i)),
          ),
      ]),
      f.text('name', fallback: 'stream', inline: true),
      f.numeric('minCatchment', 1500, title: 'Catchment'),
      f.pair('halfWidth', [.5, 2], decimal: true, min: .001, max: 64),
      f.numeric('widthFactor', 1),
      f.numeric('depthRatio', .4),
      f.numeric('inset', 1),
      f.toggle('cascades', true),
      f.numeric('waterfallMinDrop', 6, title: 'Waterfall drop'),
      f.numeric('stepHeight', 2),
      f.numeric('bankBand', 0),
      f.choice('bankStyle', 'SMOOTH', riverStyles),
      waterFluidRow(f, objectOrEmpty(hydro.object)),
      group('Estuary'),
      estuary.numeric('length', 48),
      estuary.numeric('flare', 2.5),
      group('Delta'),
      enumRow(
        'Delta channels',
        '${delta.get("channels", 0)}',
        ['0', '2', '3', '4'],
        (value) => delta.set('channels', int.parse(value)),
        title: 'Branches',
      ),
      delta.numeric('spreadDegrees', 35),
      delta.numeric('length', 64),
      waterMaterials(f),
      waterPlantsEditor(f),
    ], gap: 7);
  }

  Widget waterMaterials(_Fields f) {
    final m = f.child('materials');
    return stack([
      for (final key in ['bed', 'shore', 'bank']) ...[
        if (m.get(key) is String)
          rowItem('${m.get(key)}', () => openResource('${m.get(key)}.json'))
        else
          m
              .child(key, prefix: words(key))
              .blocks(title: words(key), required: true),
        if (m.get(key) != null)
          bar([
            tool('Use biome $key', () => m.set(key, null)),
            tool('Edit $key', () => m.open(key), icon: ArcaneIcon.pencil),
          ]),
      ],
      m.numeric('shoreDepth', 2),
      m.toggle('allowGravityBlocks', true),
    ], gap: 6);
  }

  Widget waterPonds(_Fields hydro) {
    final p = hydro.child('ponds'),
        n = p.child('natural', prefix: 'Natural'),
        s = p.child('seeded', prefix: 'Seeded'),
        d = p.child('dams'),
        shore = p.child('shore');
    final lakes = hydro.child('lakes', prefix: 'Lakes');
    return stack([
      group('Natural ponds'),
      n.toggle('enabled', true, 'Fill hollows'),
      n.numeric('keep', 1),
      n.numeric('minArea', 256),
      n.numeric('maxArea', 65536),
      n.numeric('minDepth', 2),
      group('Seeded ponds'),
      s.toggle('enabled', true, 'Cut new ponds'),
      s.numeric('density', 4),
      s.pair('radius', [6, 24], min: 1),
      s.pair('depth', [3, 8], min: 1),
      s.numeric('maxSlope', .6),
      s.toggle('alongChannels', true),
      s.pair('channelSpacing', [96, 256], min: 1),
      group('Lakes'),
      lakes.toggle('enabled', true, 'Fill lakes'),
      lakes.numeric('minArea', 65536),
      lakes.numeric('maxArea', 4194304),
      group('Water level'),
      p.pair('freeboard', [1, 3], min: 0),
      p.numeric('dryDrawdown', 6),
      d.toggle('enabled', false, 'Raise dams'),
      d.numeric('maxRaise', 4),
      group('Shore shape'),
      shore.numeric('roundness', .5),
      shore.numeric('shelf', 6),
      shore.numeric('taper', 14),
      shore.numeric('maxDepth', 8),
      waterFluidRow(p, objectOrEmpty(hydro.object)),
      waterMaterials(p),
      waterPlantsEditor(p),
    ], gap: 7);
  }

  Widget waterCoasts(_Fields hydro) {
    final u = hydro.child('underground'),
        inlet = u.child('seaInlets', prefix: 'Inlet'),
        g = u.child('grottos', prefix: 'Grotto');
    return stack([
      group('Sea inlets'),
      inlet.toggle('enabled', true, 'Carve sea inlets'),
      inlet.numeric('spacing', 160),
      inlet.pair('length', [64, 256], min: 1),
      inlet.numeric('maximumBankHeight', 44, title: 'Bank height'),
      inlet.pair('mouthHalfWidth', [13, 15], decimal: true, min: 2, max: 32),
      inlet.pair('headHalfWidth', [2.5, 3], decimal: true, min: 1, max: 8),
      inlet.numeric('taper', 1.4),
      inlet.numeric('widthVariation', .18),
      inlet.numeric('meanderWidth', 4),
      inlet.pair('depth', [2, 5], min: 2, max: 16),
      inlet.numeric('bankBand', 32),
      inlet.choice('bankStyle', 'SMOOTH', riverStyles),
      group('Grottos'),
      g.toggle('enabled', true, 'Carve grottos'),
      g.numeric('spacing', 176),
      g.pair('radius', [4, 7], decimal: true, min: 2, max: 16),
      g.pair('headroom', [5, 10], min: 3, max: 32),
      g.pair('mouthWidth', [7, 11], min: 3, max: 24),
      g.pair('length', [64, 240], min: 1, max: 384),
      g.numeric('roughness', .6),
    ], gap: 7);
  }

  Widget waterCaves(_Fields hydro, Json dimension) {
    final u = hydro.child('underground'),
        pool = u.child('cavePools', prefix: 'Pool'),
        spring = u.child('caveSprings', prefix: 'Spring');
    final data = objectOrEmpty(hydro.object);
    final world = WorldHeight.read(dimension, pack);
    final floor = world.floor, top = world.ceiling - 1;
    final cutoff = (floor + 24).clamp(floor, math.max(top, floor));
    return stack([
      group('Cave pools'),
      if (dimension['carvingEnabled'] == false)
        hint('Turn on carving in the dimension to generate cave pools.'),
      pool.toggle('enabled', true, 'Fill cave pools'),
      pool.numeric('density', .15),
      pool.numeric('streamChance', 0),
      pool.numeric('inletChance', 0),
      pool.numeric('minArea', 6),
      pool.numeric('maxArea', 400),
      pool.numeric('maxDepth', 4),
      pool.numeric('radius', 15),
      pool.pair('freeboard', [0, 1], min: 0, max: 15),
      waterFluidRow(pool, data),
      waterFluidRow(
        pool,
        data,
        key: 'deepFluid',
        fallback: 'Same as above',
        onSelect: (value) => pool.update((p) {
          p['deepFluid'] = value;
          p.putIfAbsent('deepFluidMaxY', () => cutoff);
        }),
      ),
      if (pool.get('deepFluid') != null) ...[
        pool.number(
          'deepFluidMaxY',
          cutoff,
          min: floor,
          max: math.max(top, floor),
          decimal: false,
          title: 'Deep fluid Y',
        ),
        tool(
          'One fluid for all depths',
          () => pool.update(
            (d) => d
              ..remove('deepFluid')
              ..remove('deepFluidMaxY'),
          ),
        ),
      ],
      group('Wall springs'),
      _switch(
        label: 'Generate springs',
        value: spring.get('enabled') == true,
        onChanged: (v) => spring.update((d) {
          d['enabled'] = v;
          final names = activeFluids(data);
          if (v && !names.contains('lava') && names.isNotEmpty) {
            d.putIfAbsent('fluid', () => names.first);
          }
        }),
      ),
      spring.numeric('density', .05),
      waterFluidRow(spring, data, fallback: 'lava'),
      spring.numeric('minDepthBelowSurface', 16, title: 'Min cover'),
      bar([action('Cave explorer', () => showView('Cave explorer'))]),
    ], gap: 7);
  }

  Widget waterFluids(_Fields hydro) {
    final profiles = waterRows(objectOrEmpty(hydro.object), 'fluids');
    final names = {for (final p in profiles) p['name']},
        seams = {
          for (final p in profiles)
            if (p['seam'] != null) p['seam'],
        };
    void add(bool lava) {
      final rows = [...profiles];
      var name = lava ? 'lava' : 'water';
      final stem = name;
      for (int i = 2; names.contains(name); i++) {
        name = '$stem-$i';
      }
      if (lava) {
        var seam = 'crust';
        for (int i = 2; names.contains(seam); i++) {
          seam = 'crust-$i';
        }
        rows.add(waterFluid(name, stem, seam));
        rows.add(waterFluid(seam, 'obsidian'));
      } else {
        rows.add(waterFluid(name, stem));
      }
      hydro.set('fluids', rows);
    }

    return stack([
      bar([
        action('Add water', () => add(false)),
        action('Add lava and crust', () => add(true)),
      ]),
      hint(
        'Choose a named fluid for each tier, pond, pool or area. A seam fills the boundary where different fluids meet.',
      ),
      for (final (i, row) in profiles.indexed)
        waterProfile(
          waterRow(hydro, 'fluids', profiles, i, 'Profile ${i + 1}'),
          row,
          profiles,
          seams.contains(row['name']),
          () => hydro.set('fluids', [...profiles]..removeAt(i)),
        ),
    ], gap: 8);
  }

  Widget waterProfile(
    _Fields f,
    Json row,
    List<Json> profiles,
    bool seam,
    void Function() remove,
  ) {
    final name = '${row["name"] ?? "water"}';
    return stack([
      rule(),
      Row(
        children: [
          Expanded(child: heading(seam ? '$name · seam' : name)),
          if (profiles.length > 1)
            tool('Remove fluid $name', remove, icon: ArcaneIcon.x),
        ],
      ),
      f.text('name', inline: true),
      if (!seam)
        enumRow(
          f.name('seam'),
          '${row["seam"] ?? "None"}',
          [
            'None',
            for (final p in profiles)
              if (p['name'] != name && p['seam'] == null && p['name'] is String)
                p['name'],
          ],
          (s) => f.set('seam', s == 'None' ? null : s),
          title: 'Seam',
        ),
      if (row['palette'] is String)
        rowItem(
          '${row["palette"]}',
          () => openResource('${row["palette"]}.json'),
        )
      else
        f
            .child('palette')
            .blocks(
              required: true,
              title: seam ? 'Seam material' : 'Fluid palette',
            ),
    ], gap: 6);
  }
}
