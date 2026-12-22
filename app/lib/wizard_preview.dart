part of 'studio.dart';

class _WizardState {
  Object? version, visual;
  Pack? pack;
  Uint8List? bytes;
  Model? model;
  RegionVolume? caves;
  int? cut;
  late final cameras = <int, _ModelPreview>{};
  late final placement = _PlacementState();
  _FieldArea? _camera;
  _FieldArea camera(int step) =>
      _camera ?? (x: 256, z: 256, span: step == 7 ? 512.0 : 3072.0);
  void move(_FieldArea area) {
    _camera = area;
    selection = null;
    selectedRegion = null;
    placement.area = null;
  }

  void measure(WorldMap frame, MapBounds? box) {
    final r = frame.request;
    move((x: r.x, z: r.z, span: r.scale * r.size));
    selection = box;
    selectedRegion = box == null ? null : frame.regionAt(box);
  }

  void fit() => move((x: rx * 512 + 256, z: rz * 512 + 256, span: 512));
  MapBounds? selection;
  (int, int)? selectedRegion;
  int get rx => selectedRegion?.$1 ?? (camera(7).x / 512).floor();
  int get rz => selectedRegion?.$2 ?? (camera(7).z / 512).floor();
  bool singleTree = false;
  bool caveRegion = false;
  // The wizard rebuilds its scroll pane for each step. Keep one stream and
  // its two cameras with the draft while the user compares the same MCA.
  late final terrain = _DraftTerrain(retain: true);
  void releaseTerrain() => terrain.release();

  final terrainSteps = <int>{};
  String biomeLayer = 'BIOME_LAND';
  String waterLayer = 'RIVER';
  bool shade = true;
  List<String> issues = [];
  String description = '', error = '', regionQuery = '';
  Landmark? landmark;
  bool distribution = false, allFiles = false;
  void prepare(_Studio app, Creation draft, bool valid) {
    final key = draft.fingerprint;
    if (!valid) {
      pack = null;
      version = null;
      issues = [];
      return;
    }
    if (key == version) return;
    pack = draft.build();
    version = key;
    final report = app.inspector.index(pack!);
    issues = report.exportErrors.toList();
  }

  void draw(_Studio app, Creation d, int step) {
    final current = (
      d.fingerprint,
      pack != null,
      step,
      landmark,
      distribution,
      app.seed,
    );
    if (visual == current) return;
    visual = current;
    error = '';
    description = 'Terrain sketch';
    final source = pack;
    model = null;
    caves = null;
    cut = null;
    bytes = null;
    Uint8List diagram() => app.landscape.diagram(d);
    if (source == null) {
      bytes = diagram();
      return;
    }
    final biome = source.read('biomes/starter.json');
    try {
      if (step == 2) {
        description = 'Vertical section   ·   world Y';
        bytes = heightDiagram(d);
      } else if (step == 6) {
        final material = PaletteSample(source, biome['layers'], d.seed);
        model = material.model;
        description =
            'Surface layers   ·   ${material.counts.length} materials';
      } else if (step == 8 && d.caves) {
        final volume = caveSketch(
          source.read('caves/halls.json'),
          source.read(source.dimension),
          const CavePosition('caves/halls.json'),
          app.seed,
          pack: source,
        );
        caves = volume.openings('Geometry');
        cut = volume.y + 44;
        description = '${d.caveTemplate}   ·   cutaway sketch';
      } else if (step == 9 && d.trees) {
        final recipe = Recipe(source.read('procedural/trees/canopy.json'));
        model = Growth(source, recipe, d.seed, 0).model();
        description = 'Tree sketch   ·   ${d.branches} branches';
      } else if (step == 10 && landmark != null) {
        final item = landmark!;
        model = app.objectUI.fixed(item.variants.first).model;
        description = '${item.name}   ·   ${item.variants.length} in pool';
      } else if (step == 10 && d.kit != null) {
        final first = source.files.keys.firstWhere(
          (s) =>
              s.startsWith('structures/') &&
              !s.startsWith('structures/wild/') &&
              s != 'structures/landmark.json',
        );
        final trace = JigGraph(source).sketch(source.read(first), app.seed);
        model = trace.model(source, trace.steps.length - 1);
        cut = d.kit == jigsawTemplates.last ? null : 1;
        description = '${d.kit}   ·   sketch of ${trace.placed.length} pieces';
      } else if (step == 10 && d.model != null) {
        model = app.objectUI.fixed(d.model!).model;
        description = 'Imported landmark';
      } else {
        bytes = diagram();
      }
    } on FormatException catch (e) {
      model = null;
      bytes = diagram();
      error = e.message;
    }
  }

  Uint8List heightDiagram(Creation d) {
    final canvas = im.Image(width: 486, height: 440, numChannels: 4);
    int y(int level) =>
        401 -
        ((level - d.floor) * 367 / (d.ceiling - d.floor)).round().clamp(0, 367);
    void stripe(int from, int to, int color) {
      final start = y(to), end = y(from);
      if (start > end) return;
      im.fillRect(
        canvas,
        x1: 35,
        y1: start,
        x2: 235,
        y2: end,
        color: im.ColorRgb8(color >> 16, color >> 8 & 255, color & 255),
      );
    }

    stripe(d.floor, d.ceiling, 0x506883);
    stripe(d.floor, d.sea + d.low, 0x686264);
    stripe(d.sea + d.low, d.sea + d.high, 0x60a265);
    if (d.base.roof) {
      stripe(d.ceiling - (d.sea + d.low - d.floor), d.ceiling, 0x686264);
    }
    if (d.base == Foundation.skylands) stripe(d.skyBottom, d.skyTop, 0x8fca7c);
    stripe(d.sea, d.sea, d.fluid == 'lava' ? 0xff6935 : 0x55aafa);
    final labels = [
      ('Floor', d.floor),
      ('Ceiling', d.ceiling),
      ('Sea level', d.sea),
      ('High', d.sea + d.high),
      ('Low', d.sea + d.low),
      if (d.base == Foundation.skylands) ('Islands', d.skyTop),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    int previous = 0;
    for (final (i, (name, height)) in labels.indexed) {
      final py = y(height);
      final label = py.clamp(previous + 30, 401 - 30 * (labels.length - i - 1));
      previous = label;
      final white = im.ColorRgb8(241, 246, 255);
      im.drawLine(
        canvas,
        x1: 216,
        y1: py,
        x2: 264,
        y2: label,
        color: white,
        thickness: 2,
      );
      im.fillRect(
        canvas,
        x1: 264,
        x2: 480,
        y1: label - 14,
        y2: label + 13,
        color: im.ColorRgb8(50, 58, 70),
      );
      im.drawString(
        canvas,
        '$name  $height',
        font: im.arial24,
        x: 270,
        y: label - 14,
        color: white,
      );
    }
    return im.encodePng(canvas, level: 1);
  }
}

extension _WizardPreview on _Studio {
  Widget wizardPreview(Creation d, bool ready, double sceneHeight) {
    final ui = wizardUI;
    if (ui.landmark == null &&
        d.landmarks.isNotEmpty &&
        d.kit == null &&
        d.model == null) {
      ui.landmark = d.catalog!.landmarks[d.landmarks.first];
    }
    final sample = step <= 1 && galleryArea?.$1 == d.base
        ? galleryArea!.$2
        : null;
    final distribution = step == 10 && d.hasStructures && ui.distribution;
    final fields = switch (step) {
      3 => {'Height': 'HEIGHT'},
      4 => {'Regions': 'REGION'},
      5 => {'Land': 'BIOME_LAND', 'Sea': 'BIOME_SEA', 'Surface': 'BIOME'},
      6 => {'Layers': ''},
      7 => {'Map': 'RIVER', 'Surface': 'BIOME', 'Height': 'HEIGHT'},
      8 => {if (d.caves) 'Shape': ''},
      _ => const <String, String>{},
    };
    final layer = switch (step) {
      5 => ui.biomeLayer,
      7 => ui.waterLayer,
      _ => fields.values.firstOrNull,
    };
    final caveRegion = step == 8 && ui.caveRegion;
    final in3D =
        ui.terrainSteps.contains(step) || caveRegion || step == 8 && !d.caves;
    final landscape =
        step == 11 || in3D || step == 9 && !(d.trees && ui.singleTree);
    final live =
        ready &&
        ui.pack != null &&
        (landscape || layer != null && layer.isNotEmpty || distribution);
    final stream = ui.terrain.region;
    if (!(live && (landscape || layer == 'RIVER')) &&
        stream != null &&
        (!stream.ready ||
            stream.input?.pack != ui.pack ||
            stream.input?.seed != seed)) {
      ui.releaseTerrain();
    }
    final area = ui.camera(step);
    if (sample == null && !live) ui.draw(this, d, step);
    final preview = ui.bytes;
    final source = ui.pack;
    final names = [
      for (final f in source?.files.keys ?? const <String>[])
        if (f.startsWith('biomes/')) f,
    ].length;
    final regions = d.regions.length + 1 + d.habitats.length;
    return stack([
      Row(
        children: [
          Expanded(child: heading(d.name.isEmpty ? d.base.title : d.name)),
        ],
      ),
      if (step == 10 && d.hasStructures)
        jigTabs(
          ['Model', 'Distribution'],
          ui.distribution ? 'Distribution' : 'Model',
          (s) => ui.distribution = s == 'Distribution',
        ),
      if (fields.isNotEmpty || step == 8)
        bar([
          for (final entry in fields.entries)
            tool(
              entry.key,
              () => setState(() {
                ui.terrainSteps.remove(step);
                if (step == 8) ui.caveRegion = false;
                if (step == 5) ui.biomeLayer = entry.value;
                if (step == 7) ui.waterLayer = entry.value;
              }),
              tab: true,
              active: !in3D && layer == entry.value,
              padding: 6,
            ),
          if (step == 8)
            tool(
              'Region caves',
              () => setState(() => ui.caveRegion = true),
              tab: true,
              active: caveRegion,
              tip:
                  'Show enclosed air, water and lava in region ${ui.rx}, ${ui.rz}',
              padding: 6,
            ),
          tool(
            step == 8 ? 'Terrain' : '3D',
            () => setState(() {
              if (step == 8) ui.caveRegion = false;
              ui.terrainSteps.add(step);
            }),
            tab: true,
            active: in3D && !caveRegion,
            tip: 'Open region ${ui.rx}, ${ui.rz} in 3D',
            padding: 6,
          ),
          if (!in3D && layer != null && layer.isNotEmpty) ...[
            tool(
              'Grid',
              () => setState(() => grid = !grid),
              active: grid,
              icon: ArcaneIcon.hash,
            ),
            if (layer == 'HEIGHT' || layer == 'RIVER')
              tool(
                'Shading',
                () => setState(() => ui.shade = !ui.shade),
                icon: ArcaneIcon.contrastIcon,
                active: ui.shade,
                tip: 'Light slopes from the northwest',
              ),
            tool(
              'Fit current region',
              () => setState(ui.fit),
              icon: ArcaneIcon.maximize,
              tip: 'Fit region ${ui.rx}, ${ui.rz} to the map',
            ),
          ],
        ], gap: 2),
      if (step == 9 && d.trees)
        jigTabs(
          ['Region', 'Tree'],
          ui.singleTree ? 'Tree' : 'Region',
          (s) => ui.singleTree = s == 'Tree',
        ),
      if (live && landscape)
        _DraftWorld(
          this,
          source!,
          seed,
          ui.rx,
          ui.rz,
          d.base.roof && !caveRegion ? d.sea + d.high + 2 : null,
          cavities: caveRegion,
          height: sceneHeight,
          caption: switch (step) {
            3 => 'Geography region',
            4 => 'Region terrain',
            5 => 'Biome terrain',
            6 => 'Material terrain',
            7 => 'Water region',
            8 =>
              caveRegion ? 'Underground region caves' : 'Underground terrain',
            9 => 'Vegetation region',
            _ => 'Review region',
          },
        )
      else if (live && distribution)
        placementField(source!, ui.placement, '*', sceneHeight)
      else if (live) ...[
        _DraftField(
          this,
          source!,
          seed,
          sceneHeight,
          MapRequest(
            layer!,
            size: 512,
            x: area.x,
            z: area.z,
            scale: area.span / 512,
            borders: step == 4,
            shading: (layer == 'HEIGHT' || layer == 'RIVER') && ui.shade,
            water: layer == 'RIVER',
          ),
        ),
        hint(
          '3D and Review open region ${ui.rx}, ${ui.rz} at the center of the ${ui.selection == null ? "map" : "selection"}.',
        ),
      ] else if (sample != null)
        regionalView(
          sample,
          265,
          1337,
          d.base.name,
          level: d.base.roof ? d.base.sea + 49 : null,
          example: true,
        )
      else ...[
        if (ui.caves case final caves?)
          _TerrainView(
            area: caves,
            initial: ui.cut,
            atlas: widget.atlas,
            height: sceneHeight,
            caption: 'Underground cutaway',
            example: false,
            minimal: true,
            save: (_) {},
          )
        else if (ui.model case final model?)
          ui.cameras
              .putIfAbsent(step, _ModelPreview.new)
              .show(this, model, ui.description, sceneHeight, initial: ui.cut)
        else if (preview != null)
          TerrainFrame.png(
            preview,
            step == 2 ? 298 : 245,
            ui.description,
            step,
          ).widget(),
        hint(ui.description),
        if (ui.error.isNotEmpty) hint(ui.error),
      ],
      rule(),
      if (d.name.isNotEmpty) label(d.base.title, bold: true),
      hint('Y ${d.floor} to ${d.ceiling - 1}   /   Sea Y ${d.sea}'),
      if (source != null)
        hint(
          '$regions ${regions == 1 ? "region" : "regions"}   /   $names ${names == 1 ? "biome" : "biomes"}',
        ),
      if (step == 0) ...[
        label('packs/${d.key.isEmpty ? "…" : d.key}/', mono: true, size: 12),
        for (final f in [
          'dimensions/${d.key.isEmpty ? "…" : d.key}.json',
          'regions/starter.json',
          'biomes/starter.json',
          'generators/${d.low == d.high ? "flat" : "terrain"}.json',
        ])
          Row(
            spacing: 6,
            children: [
              fileIcon(f),
              Expanded(child: label(f, mono: true, size: 12)),
            ],
          ),
      ],
    ], gap: 7);
  }

  Widget wizardAssignments(Creation d) {
    final land = ['starter', ...d.biomes.keys];
    return stack([
      group('Land biomes by region'),
      for (final (i, region) in ['starter', ...d.regions].indexed) ...[
        Row(
          children: [
            Expanded(child: label(words(region), bold: true)),
            if (d.assignments.containsKey(region))
              tool(
                'Reset $region',
                () => setState(() => d.assignments.remove(region)),
                icon: ArcaneIcon.rotateCcw,
              ),
          ],
        ),
        bar([
          for (final key in land)
            tool(
              key,
              () {
                final chosen = d.assigned(region, i, land).toSet();
                if (chosen.contains(key)) {
                  if (chosen.length == 1) return;
                  chosen.remove(key);
                } else {
                  chosen.add(key);
                }
                setState(() => d.assignments[region] = chosen);
              },
              active: d.assigned(region, i, land).contains(key),
              tip: 'Toggle $key in $region',
            ),
        ]),
      ],
    ], gap: 5);
  }
}
