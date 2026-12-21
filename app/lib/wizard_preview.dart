part of 'studio.dart';

class _WizardState {
  Object? version, visual;
  Pack? pack;
  Uint8List? bytes, exact;
  final legends = <int, String>{};
  List<String> issues = [];
  String description = '', error = '', regionQuery = '';
  int turn = 0;
  Landmark? landmark;
  bool distribution = false, allFiles = false;
  void prepare(_Studio app, Creation draft, bool valid) {
    final key = draft.fingerprint;
    if (!valid) {
      pack = null;
      version = null;
      exact = null;
      issues = [];
      return;
    }
    if (key == version) return;
    pack = draft.build();
    version = key;
    exact = null;
    final report = app.inspector.index(pack!);
    issues = report.exportErrors.toList();
  }

  void draw(_Studio app, Creation d, int step) {
    final current = (
      d.fingerprint,
      pack != null,
      step,
      turn % 4,
      landmark,
      distribution,
      exact,
    );
    if (visual == current) return;
    visual = current;
    legends.clear();
    error = '';
    description = 'Terrain sketch';
    final source = pack;
    final atlas = app.widget.atlas;
    Uint8List image(Model model) =>
        model.render(atlas, angle: turn, pixels: 590);
    Uint8List diagram() =>
        turn % 4 == 0 ? app.landscape.diagram(d) : image(illustrateWorld(d));
    if (source == null) {
      bytes = diagram();
      return;
    }
    final biome = source.read('biomes/starter.json');
    try {
      if (step == 11 && exact != null) {
        bytes = exact;
        description = 'Iris   ·   chunk 0, 0   ·   world seed ${app.seed}';
      } else if (step == 2) {
        description = 'Vertical section   ·   world Y';
        bytes = heightDiagram(d);
      } else if (step == 3) {
        final file = 'generators/${biome["generators"][0]["generator"]}.json';
        final grid = NoiseSketch(
          source,
          app.noiseAtlas,
          d.seed,
        ).sample(NoiseRequest(file, span: 1200, size: 166));
        final level = Float32List.fromList([
          for (final n in grid.data)
            ((d.low + n * (d.high - d.low) + 24) / 144).clamp(0, 1).toDouble(),
        ]);
        bytes = NoiseGrid(level, grid.size).image(relief: true, turn: turn);
        description =
            'Height sketch   ·   Y ${d.low + d.sea} to ${d.high + d.sea}';
      } else if (step == 4 ||
          step == 5 ||
          step == 7 && d.rivers ||
          step == 10 && distribution) {
        final key = switch (step) {
          4 => 'REGION',
          5 => 'BIOME_LAND',
          7 => 'RIVER',
          _ => 'BIOME',
        };
        final sample = sketch(
          source,
          MapRequest(
            key,
            size: 204,
            scale: step == 7 ? 6 : 14,
            water: step != 5,
            borders: step != 7,
          ),
          d.seed,
        );
        bytes = sample.image;
        description = switch (step) {
          4 => 'Region sketch',
          5 => 'Land biome sketch',
          7 => 'Water sketch',
          _ => 'Possible start cells   ·   ${d.spacing} chunks apart',
        };
        if (step == 10) {
          bytes = placementDiagram(d, sample.image);
        } else {
          for (final row in sample.shares) {
            legends[row.subject.color] =
                '${row.subject.name}  ${(row.fraction * 100).toStringAsFixed(1)}%';
          }
          if (legends.isEmpty) description = 'No water in this sample';
        }
      } else if (step == 6) {
        final material = PaletteSample(source, biome['layers'], d.seed);
        bytes = image(material.model);
        description =
            'Surface layers   ·   ${material.counts.length} materials';
      } else if (step == 8 && d.caves) {
        final volume = caveSketch(
          source.read('caves/halls.json'),
          source.read(source.dimension),
          const CavePosition('caves/halls.json'),
          d.seed,
        );
        bytes = volume.render(CavePlane.cutaway, 44, turn: turn);
        description = '${d.caveTemplate}   ·   cutaway sketch';
      } else if (step == 9 && d.trees) {
        final recipe = Recipe(source.read('procedural/trees/canopy.json'));
        bytes = image(Growth(source, recipe, d.seed, 0).model());
        description = 'Tree sketch   ·   ${d.branches} branches';
      } else if (step == 10 && landmark != null) {
        final item = landmark!;
        bytes = image(app.objectUI.fixed(item.variants.first).model);
        description = '${item.name}   ·   ${item.variants.length} in pool';
      } else if (step == 10 && d.kit != null) {
        final first = source.files.keys.firstWhere(
          (s) =>
              s.startsWith('structures/') &&
              !s.startsWith('structures/wild/') &&
              s != 'structures/landmark.json',
        );
        final trace = JigGraph(source).sketch(source.read(first), d.seed);
        bytes = image(
          trace.model(
            source,
            trace.steps.length - 1,
            roof: d.kit == jigsawTemplates.last ? null : 1,
          ),
        );
        description = '${d.kit}   ·   sketch of ${trace.placed.length} pieces';
      } else if (step == 10 && d.model != null) {
        bytes = image(app.objectUI.fixed(d.model!).model);
        description = 'Imported landmark';
      } else {
        bytes = diagram();
      }
    } on FormatException catch (e) {
      bytes = diagram();
      error = e.message;
    }
  }

  Uint8List placementDiagram(Creation draft, Uint8List base) {
    final sample = im.decodePng(base)!;
    final canvas = im.copyResize(sample, width: 612, height: 612);
    final random = math.Random(draft.seed);
    final side = draft.spacing * 16 * 3 / 14;
    final jitter = (draft.spacing - 8) * 16 * 3 / 14;
    if (side <= 0) throw const FormatException('Choose a positive spacing.');
    final offset = (306 - side / 2) % side - side;
    for (double x = offset; x < 612; x += side) {
      for (double z = offset; z < 612; z += side) {
        final px = (x + random.nextDouble() * jitter).round();
        final pz = (z + random.nextDouble() * jitter).round();
        if (px < 0 || px > 611 || pz < 0 || pz > 611) continue;
        im.fillCircle(
          canvas,
          x: px,
          y: pz,
          radius: 7,
          color: im.ColorRgb8(18, 22, 27),
        );
        im.fillCircle(
          canvas,
          x: px,
          y: pz,
          radius: 5,
          color: im.ColorRgb8(255, 187, 52),
        );
      }
    }
    return im.encodePng(canvas, level: 1);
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
  Widget wizardPreview(Creation d, bool ready) {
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
    if (sample == null) ui.draw(this, d, step);
    final preview = ui.bytes;
    final source = ui.pack;
    final names = [
      for (final f in source?.files.keys ?? const <String>[])
        if (f.startsWith('biomes/')) f,
    ].length;
    final regions = d.regions.length + 1 + d.habitats.length;
    final count = source == null ? d.biomes.length + 1 : names;
    return stack([
      Row(
        children: [
          Expanded(child: heading(d.name.isEmpty ? d.base.title : d.name)),
          if (sample == null &&
              ![2, 4, 5, 7].contains(step) &&
              ui.exact == null &&
              !(step == 10 && ui.distribution))
            tool(
              'Rotate preview',
              () => setState(() => ui.turn++),
              icon: ArcaneIcon.rotateCw,
            ),
        ],
      ),
      if (step == 10 && d.hasStructures)
        jigTabs(
          ['Model', 'Distribution'],
          ui.distribution ? 'Distribution' : 'Model',
          (s) => ui.distribution = s == 'Distribution',
        ),
      if (sample != null)
        regionalView(
          sample,
          265,
          1337,
          d.base.name,
          level: d.base.roof ? d.base.sea + 49 : null,
          example: true,
        )
      else ...[
        if (preview != null)
          Image.memory(
            preview,
            alt: ui.description,
            height: step == 2 || ui.legends.isNotEmpty ? 298 : 245,
            fillWidth: true,
          ),
        hint(ui.description),
        if (ui.error.isNotEmpty) hint(ui.error),
      ],
      if (step == 10 && ui.distribution)
        hint(
          'Illustrative spacing. Iris also checks terrain, biomes and water before placing a start.',
        ),
      if (sample == null)
        for (final e in ui.legends.entries)
          Row(
            spacing: 7,
            children: [
              swatch(e.key),
              Expanded(child: label(e.value, size: 12)),
            ],
          ),
      if (step == 11 && host.hasEngine && source != null)
        bar([
          action(
            busy ? 'Generating…' : 'Generate with Iris',
            !ready || busy
                ? null
                : () => run(() async {
                    final token = ui.version;
                    final chunk = await host.generate(source, seed, 0, 0);
                    if (draft == d && ui.version == token) {
                      ui.exact = landscape.surface(
                        chunk,
                        cut: d.base.roof ? d.sea + d.high + 2 : null,
                      );
                    }
                  }),
          ),
        ]),
      rule(),
      label(d.base.title, bold: true),
      hint('Y ${d.floor} to ${d.ceiling - 1}   /   Sea Y ${d.sea}'),
      hint(
        '$regions ${regions == 1 ? "region" : "regions"}   /   $count ${count == 1 ? "biome" : "biomes"}',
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
