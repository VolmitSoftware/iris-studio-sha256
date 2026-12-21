part of 'studio.dart';

class _WaterState {
  String tab = 'Climate', file = '', view = 'Channel', point = '';
  int tier = 1, turn = 0;
  final via = <String, String>{};
  Object? key, imageKey;
  Uint8List? image;
  WorldMap? map;
  WaterPolicy? resolved;
  void prepare(_Studio app) {
    if (file != app.path) {
      file = app.path;
      if (!file.startsWith('dimensions/')) tab = 'Policy';
    }
    final revision = (
      app.pack,
      app.path,
      app.seed,
      jsonEncode(via),
      app.mapX,
      app.mapZ,
      app.mapScale,
    );
    if (key == revision) return;
    key = revision;
    resolved = WaterPolicy(app.index, file, via);
    point = '';
    map = null;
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
          ui.view = ui.tab == 'Ponds' ? 'Pond' : 'Channel';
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

  void sampleWater() {
    final ui = waterUI, key = ui.key;
    final request = MapRequest(
      'RIVER',
      x: mapX,
      z: mapZ,
      scale: mapScale.clamp(.25, 16),
      size: 384,
      borders: false,
      shading: shading,
    );
    setState(() => ui.view = 'Map');
    generateView<WorldMap>((report) => sampleMap(request, report), (next) {
      if (ui.key == key) {
        ui.map = next;
        ui.point = '';
      }
    });
  }

  void editWaterAt(String file) {
    openTool('Hydrology');
    selectToolFile(file);
  }

  Widget waterDesigner(double w, double h, Json doc) {
    final ui = waterUI;
    ui.prepare(this);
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
    final key = (ui.key, ui.tier, ui.turn, pond);
    if (ui.view != 'Map' && ui.imageKey != key) {
      ui.image = waterSection(
        pack,
        data,
        policy.values,
        tier,
        seed,
        pond: pond,
      ).render(widget.atlas, angle: ui.turn);
      ui.imageKey = key;
    }
    final issues = waterIssues(data, policy.values);
    final map = ui.map;
    final isDim = fileType == 'dimensions';
    void select(String name) => setState(() {
      ui.tab = name;
      if (name == 'Channels') ui.view = 'Channel';
      if (name == 'Ponds') ui.view = 'Pond';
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
    final scene = inset(
      stack([
        previewToolbar(
          [
            if (isDim) action('Water templates', () => waterTemplate(hydro)),
            if (!isDim) action('Dimension water', () => selectToolFile(dim)),
            action('Rivers map', () => showView('Rivers')),
            if (dim == pack.dimension)
              action(
                canRenderMaps ? 'Sample water' : 'Sketch water',
                generating ? null : sampleWater,
                primary: canRenderMaps,
              ),
          ],
          available: dim == pack.dimension,
          maps: true,
        ),
        bar([
          for (final name in [
            'Channel',
            'Pond',
            if (dim == pack.dimension) 'Map',
          ])
            tool(
              name,
              () => setState(() => ui.view = name),
              active: ui.view == name,
              tab: true,
            ),
          if (ui.view != 'Map')
            tool(
              'Rotate section',
              () => setState(() => ui.turn = (ui.turn + 1) % 4),
              icon: ArcaneIcon.rotateCw,
            ),
          if (ui.view != 'Map' || map != null)
            tool(
              'Save water image',
              () => run(() async {
                await host.save(
                  '${pack.key}-water.png',
                  ui.view == 'Map' ? map!.image : ui.image!,
                );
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
        if (ui.view == 'Map') ...[
          bar([
            tool(
              'Closer',
              mapScale <= .25
                  ? null
                  : () {
                      mapScale = (mapScale * .5).clamp(.25, 16);
                      ui.prepare(this);
                      sampleWater();
                    },
              icon: ArcaneIcon.plus,
            ),
            tool(
              'Wider',
              mapScale >= 16
                  ? null
                  : () {
                      mapScale = (mapScale * 2).clamp(.25, 16);
                      ui.prepare(this);
                      sampleWater();
                    },
              icon: ArcaneIcon.minus,
            ),
            hint(
              '$mapX, $mapZ   ·   ${mapScale.clamp(.25, 16)} blocks / pixel',
            ),
          ]),
          if (map == null)
            hint(
              generating ? activity : 'Sample water at the current map center to inspect this revision.',
            )
          else ...[
            LayoutBuilder(
              builder: (_, bounds) {
                final side = math.min(
                  bounds.maxWidth,
                  math.max(200.0, h * .47),
                );
                void point(double u, double v) {
                  final r = map.request;
                  final x = (u * r.size / side).floor(),
                      z = (v * r.size / side).floor();
                  final px = (r.x + (x - r.size / 2) * r.scale).floor(),
                      pz = (r.z + (z - r.size / 2) * r.scale).floor();
                  final message = '$px, $pz   ${map.at(x, z)?.name ?? ""}';
                  if (ui.point != message) setState(() => ui.point = message);
                }

                return Center(
                  child: Surface(
                    map.image,
                    side,
                    side,
                    'Water map',
                    hover: point,
                    pick: point,
                    drag: (dx, dy) {
                      mapX =
                          (map.request.x -
                                  dx *
                                      map.request.size *
                                      map.request.scale /
                                      side)
                              .round()
                              .clamp(-30000000, 30000000);
                      mapZ =
                          (map.request.z -
                                  dy *
                                      map.request.size *
                                      map.request.scale /
                                      side)
                              .round()
                              .clamp(-30000000, 30000000);
                      ui.prepare(this);
                      sampleWater();
                    },
                  ).widget(),
                );
              },
            ),
            hint(
              '${map.exact ? "Iris" : "Approximate water sketch"}   ${ui.point}',
            ),
            if (!map.complete)
              hint(
                'Some water plans are still loading. Sample again to refresh.',
              ),
            waterLegend(map),
          ],
        ] else ...[
          if (!pond)
            bar([
              for (final (i, row) in tiers.indexed)
                tool(
                  '${row["name"] ?? "Tier ${i + 1}"}',
                  () => setState(() => ui.tier = i),
                  active: i == ui.tier,
                ),
            ]),
          Image.memory(
            ui.image!,
            alt: 'Water section',
            height: math.min(360.0, math.max(160.0, h * .42)),
            fillWidth: true,
          ),
          hint(
            'Material sketch   ·   ${pond ? "Pond" : "${tier["name"] ?? "Stream"} bank"}   ·   Iris determines the watercourse and depth from terrain.',
          ),
        ],
        for (final issue in issues) hint(issue),
        waterSummary(policy, data),
      ], gap: 7),
    );
    final controls = stack([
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

  Widget waterLegend(WorldMap map) => bar([
    for (final s in map.subjects.values)
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [swatch(s.color), label(s.name, size: 11)],
      ),
  ], gap: 12);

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
    final fluids = activeFluids(hydro);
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
    final data = objectOrEmpty(hydro.object),
        bounds = objectOrEmpty(dimension['dimensionHeight']);
    final floor = numberOr(bounds['min'], -64).round(),
        top = numberOr(bounds['max'], 320).round() - 1;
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
      Checkbox(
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
