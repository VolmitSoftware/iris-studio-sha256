part of 'studio.dart';

class _CaveState {
  String tab = 'Shape', channel = 'Geometry', info = '', file = '';
  int x = 0, y = 0, z = 0, offset = 0, slice = 63;
  CavePlane axis = CavePlane.cutaway;
  bool region = true;
  RegionVolume? openings;
  Pixels? frame;
  Object? revision, render;
  CaveVolume? design, combined;
  bool together = false;
  Uint8List? image;
  CaveVolume get volume => together && combined != null ? combined! : design!;
  void prepare(Pack pack, String path, Json doc, int seed) {
    if (file != path) {
      file = path;
      y = 0;
      final depth = doc['depth'];
      if (depth is Json) {
        y = ((caveNumber(depth['min'], -40) + caveNumber(depth['max'], 40)) / 2)
            .round();
      }
      if (doc['noise'] is Json) y = 0;
      tab = doc.containsKey('noise') ? 'Profile' : 'Shape';
      channel = 'Geometry';
    }
    final key = (pack, path, x, y, z, seed, offset);
    if (revision != key) {
      revision = key;
      design = caveSketch(
        doc,
        pack.read(pack.dimension),
        CavePosition(path, x: x, y: y, z: z, offset: offset),
        seed,
        pack: pack,
      );
      combined = null;
      together = false;
      info = '';
      if (channel == 'Difference' ||
          (channel == 'Density' && design?.density == null)) {
        channel = 'Geometry';
      }
    }
    if (channel == 'Density' && volume.density == null) channel = 'Geometry';
    final visual = (
      volume,
      combined,
      axis,
      axis == CavePlane.cutaway ? null : slice,
      channel,
    );
    if (visual != render) {
      if (axis == CavePlane.cutaway) {
        openings = volume.openings(channel, other: combined);
      } else {
        image = volume.render(axis, slice, channel: channel, other: combined);
      }
      render = visual;
      info = '';
    }
  }
}

extension _CaveEditor on _Studio {
  void createCave() => pickValue('Cave templates', '', [
    for (final e in caveTemplates.entries)
      _Option(e.key, e.value.keys.map(words).join(' · ')),
  ], (s) => newResource(type: 'caves', initial: caveTemplates[s]));

  void sampleCave({bool combined = false}) {
    final ui = caveUI, source = pack, key = ui.revision;
    final point = CavePosition(
      combined ? null : path,
      x: ui.x,
      y: ui.y,
      z: ui.z,
      offset: combined ? 0 : ui.offset,
    );
    generateView<CaveVolume>(
      (report) => renderTool(
        CaveTool(seed, point),
        report,
        () => host.cave(source, seed, point, report: report),
      ),
      (cube) {
        if (key != ui.revision) return;
        if (combined) {
          ui.combined = cube;
        } else {
          ui.design = cube;
        }
        ui.channel = 'Geometry';
        ui.together = combined;
      },
    );
  }

  void useCave() {
    final cave = path;
    selectAsset(
      'Place ${loadKey(cave)}',
      [
        for (final type in ['dimensions', 'regions', 'biomes'])
          ...?index.byType[type],
      ],
      '',
      (file) {
        var mode = pack.read(file)['caveMode'] ?? 'ADD';
        panel(
          'Cave assignment',
          (w, h) => scroll(
            stack([
              heading(file),
              hint(
                'Choose how this host combines its shapes with inherited caves.',
              ),
              bar([
                for (final value in ['ADD', 'REPLACE', 'DISABLE'])
                  tool(
                    value,
                    () => setState(() => mode = value),
                    active: mode == value,
                  ),
              ]),
              if (mode == 'DISABLE')
                hint('This mode clears inherited shapes and skips this list.'),
              bar([
                action('Assign cave', () {
                  closePanel();
                  try {
                    final next = pack.placeCave(cave, file, mode: mode);
                    change(() => history!.edit(next));
                  } catch (e) {
                    setState(() => message = e.toString());
                  }
                }, primary: true),
              ]),
            ]),
            h,
          ),
        );
      },
    );
  }

  Widget caveValue(
    _Fields owner,
    String key,
    num fallback,
    num min,
    num max, {
    String? title,
  }) {
    final raw = owner.get(key, fallback);
    final name = owner.name(key);
    if (raw is Json) {
      final group = owner.child(key, prefix: name);
      return stack([
        bar([
          label(title ?? words(key), bold: true),
          tool(
            'Fix $name',
            () => owner.set(key, caveNumber(raw, fallback.toDouble())),
          ),
          tool('Edit $name', () => group.open(), icon: ArcaneIcon.pencil),
        ]),
        group.number('min', fallback, min: min, max: max),
        group.number('max', fallback, min: min, max: max),
        if (caveNumber(raw['min'], 0) > caveNumber(raw['max'], 0))
          hint('Minimum exceeds maximum.'),
        group.style('style', title: 'Range'),
      ], gap: 5);
    }
    return Row(
      spacing: 2,
      children: [
        Expanded(
          child: owner.number(
            key,
            fallback,
            title: title,
            min: min,
            max: max,
            width: 98,
          ),
        ),
        tool(
          'Vary $name',
          () => owner.set(key, {'min': raw, 'max': raw}),
          icon: ArcaneIcon.slidersHorizontal,
        ),
      ],
    );
  }

  Widget caveControls(Json doc) {
    final ui = caveUI, root = _Fields(this, doc);
    final profile = fileType == 'snippet/cave-profile' || doc['noise'] != null;
    final field = fileType == 'snippet/cave-field-module';
    final tabs = field
        ? ['Module']
        : profile
        ? ['Profile', 'Modules', 'Position']
        : ['Shape', 'Limits', 'Fluids', 'Position'];
    if (!tabs.contains(ui.tab)) ui.tab = tabs.first;
    final cave = doc.containsKey('noise') ? root.child('noise') : root;
    final room = root.child('cavern', prefix: 'Cavern'),
        pillars = room.child('pillars', prefix: 'Pillars'),
        tunnel = root.child('tunnel', prefix: 'Tunnel');
    final spacing = tunnel.child('spacing', prefix: 'Spacing');
    Widget section(_Fields f, String key, Json value) {
      final enabled = f.get(key) != null;
      final label = words(key);
      final removable =
          key == 'pillars' || (doc['cavern'] != null && doc['tunnel'] != null);
      return Row(
        children: [
          Expanded(child: heading(label)),
          if (enabled)
            tool('Edit $label', () => f.open(key), icon: ArcaneIcon.pencil),
          if (!enabled || removable)
            tool(
              '${enabled ? 'Remove' : 'Add'} $key',
              () => f.set(key, enabled ? null : value),
              icon: enabled ? ArcaneIcon.x : ArcaneIcon.plus,
            ),
        ],
      );
    }

    Widget module(_Fields f) => stack([
      f.style('style', fallback: 'CELLULAR_IRIS_DOUBLE'),
      f.number('weight', 1, min: 0),
      f.number('threshold', 0, min: -1, max: 1),
      f.toggle('invert'),
      f.child('verticalRange').number('min', 0, title: 'Bottom offset'),
      f.child('verticalRange').number('max', 384, title: 'Top offset'),
    ], gap: 6);
    final modules = cave.get('modules');
    return stack([
      bar([
        for (final name in tabs)
          tool(
            name,
            () => setState(() => ui.tab = name),
            active: ui.tab == name,
            tab: true,
            padding: 7,
          ),
      ], gap: 2),
      if (field)
        module(cave)
      else if (ui.tab == 'Position') ...[
        group('Sample center'),
        for (final key in ['X', 'Y', 'Z'])
          inspectorField(
            'Cave $key',
            switch (key) {
              'X' => ui.x,
              'Y' => ui.y,
              _ => ui.z,
            },
            (v) => setState(() {
              if (key == 'X') {
                ui.x = v;
              } else if (key == 'Y') {
                ui.y = v;
              } else {
                ui.z = v;
              }
            }),
            title: key,
            min: -30000000,
            max: 30000000,
          ),
        if (!profile)
          inspectorField(
            'Seed offset',
            ui.offset,
            (v) => setState(() => ui.offset = v),
          ),
        bar([
          tool(
            'Map center',
            () => setState(() {
              ui.x = mapX;
              ui.z = mapZ;
            }),
          ),
          tool(
            'Origin',
            () => setState(() {
              ui.x = ui.y = ui.z = ui.offset = 0;
            }),
          ),
        ]),
        if (!profile)
          hint('The seed offset affects only the named shape in this preview.'),
      ] else if (profile && cave.object is String)
        rowItem('Open profile', () => openResource('${cave.object}.json'))
      else if (ui.tab == 'Profile') ...[
        if (fileType != 'caves' || cave.get('enabled') != true)
          cave.toggle('enabled')
        else
          hint(
            'Named noise profiles stay enabled. Remove the assignment to disable this one.',
          ),

        group('Height above floor'),
        cave.child('verticalRange').number('min', 0),
        cave.child('verticalRange').number('max', 384),
        cave.number('surfaceClearance', 4, min: 0, max: 64, decimal: false),
        cave.toggle('allowSurfaceBreak', true),
        group('Density'),
        cave.style(
          'baseDensityStyle',
          title: 'Base',
          fallback: 'CELLULAR_IRIS_DOUBLE',
        ),
        cave.number('baseWeight', 1, min: 0),
        cave.style('detailDensityStyle', title: 'Detail'),
        cave.number('detailWeight', .35, min: 0),
        cave.style('warpStyle', title: 'Warp', fallback: 'FLAT'),
        cave.number('warpStrength', 0, min: 0),
        cave.number('thresholdBias', .16, min: 0, max: 1),
        cave.number('sampleStep', 1, min: 1, max: 8, decimal: false),
        cave.toggle('adaptiveSampling', true),
        bar([tool('Profile settings', () => cave.open())]),
      ] else if (ui.tab == 'Modules') ...[
        bar([
          action(
            'Add module',
            () => chooseNoise(
              'CELLULAR_IRIS_DOUBLE',
              (id) => cave.append('modules', {
                'style': {'style': id},
                'weight': 1,
                'threshold': 0,
              }),
            ),
          ),
        ]),
        if (modules is List)
          for (final (i, v) in modules.indexed) ...[
            Row(
              children: [
                Expanded(child: heading('Module ${i + 1}')),
                tool(
                  'Module settings',
                  () => cave.child('modules').open(i),
                  icon: ArcaneIcon.pencil,
                ),
                tool(
                  'Remove module',
                  () => cave.removeAt('modules', i),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            if (v is Json)
              module(cave.child('modules').child(i, prefix: 'Module ${i + 1}'))
            else
              rowItem('$v', () => openResource('$v.json')),
          ],
      ] else if (ui.tab == 'Limits') ...[
        group('Absolute world Y'),
        if (doc['depth'] == null)
          bar([
            action(
              'Limit depth',
              () => root.set('depth', {'min': -48, 'max': 30}),
            ),
          ])
        else ...[
          caveValue(
            root.child('depth'),
            'min',
            16,
            -4096,
            4096,
            title: 'Bottom',
          ),
          caveValue(root.child('depth'), 'max', 32, -4096, 4096, title: 'Top'),
          tool('All heights', () => root.set('depth', null)),
        ],
        caveValue(root, 'fade', 12, 0, 128),
        root.toggle('opensToSurface'),
        caveValue(root, 'surfaceClearance', 8, 0, 128, title: 'Cover'),
        caveValue(root, 'ceilingFade', 8, 0, 128),
        root.number('priority', 0, decimal: false),
        if (doc.containsKey('seed')) ...[
          root.number('seed', 0, decimal: false),
          tool('Seed from cave key', () => root.set('seed', null)),
        ] else
          tool('Set explicit seed', () => root.set('seed', seed)),
        root.reference('biome', 'biomes'),
      ] else if (ui.tab == 'Fluids') ...[
        root.toggle('allowFluid'),
        root.choice('fluid', 'DIMENSION', ['DIMENSION', 'WATER', 'LAVA']),
        root.number('fluidLevel', 63, decimal: false),
        root.number(
          'fluidMinDepthBelowSurface',
          12,
          min: 0,
          max: 64,
          decimal: false,
          title: 'Min cover',
        ),
        root.toggle('fluidRequiresFloor', true),
        rule(),
        root.toggle('allowLava', true),
        root.number('lavaLevel', -56, decimal: false),
        tool(
          'Inherit fluid levels',
          () => root.update(
            (d) => d
              ..remove('fluidLevel')
              ..remove('lavaLevel'),
          ),
        ),
        hint('Lava below its cutoff takes priority over pockets.'),
      ] else ...[
        section(root, 'cavern', {'size': 56, 'height': 22, 'coverage': .1}),
        if (room.object is Json) ...[
          caveValue(room, 'size', 56, 16, 512),
          caveValue(room, 'height', 22, 8, 256),
          caveValue(room, 'coverage', .1, 0, .6),
          caveValue(room, 'roughness', .3, 0, 1),
          room.style('style', title: 'Room'),
          section(room, 'pillars', {'spacing': 22, 'thickness': 4, 'flare': 4}),
          if (pillars.object is Json) ...[
            caveValue(pillars, 'spacing', 22, 6, 256),
            caveValue(pillars, 'thickness', 4, 1, 64),
            caveValue(pillars, 'flare', 4, 1, 16),
            if (pillars.get('vertical') != null) ...[
              caveValue(pillars, 'vertical', 32, 8, 512),
              tool('Continuous pillars', () => pillars.set('vertical', null)),
            ] else
              tool(
                'Break pillars vertically',
                () => pillars.set('vertical', 32),
              ),
            pillars.style('style', title: 'Pillars'),
          ],
        ],
        rule(),
        section(root, 'tunnel', {'width': 6}),
        if (tunnel.object is Json) ...[
          caveValue(tunnel, 'width', 5.5, 1, 64),
          if (tunnel.get('height') != null) ...[
            caveValue(tunnel, 'height', 6, 1, 64),
            tool('Round tunnel', () => tunnel.set('height', null)),
          ] else
            tool(
              'Set tunnel height',
              () => tunnel.set('height', tunnel.get('width', 6)),
            ),
          spacing.number(
            'horizontal',
            96,
            min: 16,
            max: 512,
            decimal: false,
            title: 'Horizontal gap',
          ),
          spacing.number(
            'vertical',
            69,
            min: 8,
            max: 512,
            decimal: false,
            title: 'Vertical gap',
          ),
          caveValue(tunnel, 'verticalWarp', .5, 0, 1),
          tunnel.style('warp', title: 'Warp'),
          if (tunnel.get('coverage') is Json) ...[
            caveValue(tunnel.child('coverage'), 'share', 1, 0, 1),
            caveValue(tunnel.child('coverage'), 'softness', .1, 0, 1),
            tunnel.child('coverage').style('style', title: 'Coverage'),
          ] else ...[
            tunnel.number('coverage', 1, min: 0, max: 1),
            tool(
              'Shape coverage',
              () => tunnel.set('coverage', {
                'share': tunnel.get('coverage', 1),
                'softness': .1,
              }),
            ),
          ],
        ],
      ],
    ], gap: 7);
  }

  Widget caveDesigner(double w, double h, Json doc) {
    final ui = caveUI, named = fileType == 'caves';
    ui.prepare(pack, path, named ? doc : {'noise': doc}, seed);
    final cube = ui.volume;
    final axis = ui.axis;
    final slice = ui.slice;
    final current = switch (axis) {
      CavePlane.x => 'Z ${cube.z + slice}',
      CavePlane.z => 'X ${cube.x + slice}',
      _ => 'Y ${cube.y + slice}',
    };
    final scene = inset(
      stack([
        previewToolbar([
          if (canSampleTools && named) ...[
            action(
              'Sample design',
              generating ? null : sampleCave,
              primary: true,
            ),
            action(
              'Combined carving',
              generating ? null : () => sampleCave(combined: true),
            ),
          ],
          action('Cave templates', createCave),
          if (named) action('Assign cave', useCave),
          tool(
            'Save cave image',
            () => run(() async {
              await host.save(
                '${loadKey(path).split("/").last}-cave.png',
                axis == CavePlane.cutaway ? ui.frame!.png() : ui.image!,
              );
            }),
            icon: ArcaneIcon.download,
          ),
        ], available: named),
        if (ui.combined != null)
          bar([
            for (final combined in [false, true])
              tool(
                combined ? 'Combined' : 'Design',
                () => setState(() {
                  ui.together = combined;
                  ui.channel = 'Geometry';
                }),
                active: ui.together == combined,
              ),
          ]),
        if (viewError.isNotEmpty) hint(viewError),
        bar([
          for (final plane in CavePlane.values)
            tool(
              plane.title,
              () => setState(() {
                if (axis == CavePlane.cutaway && slice == 63 && plane != axis) {
                  ui.slice = 32;
                }
                if (axis != plane && plane == CavePlane.cutaway) ui.slice = 63;
                ui.axis = plane;
              }),
              active: axis == plane,
              tab: true,
            ),
        ], gap: 2),
        bar([
          for (final item in [
            'Geometry',
            'Biome',
            if (cube.density != null) 'Density',
            if (ui.combined != null && ui.design!.exact) 'Difference',
          ])
            tool(
              item,
              () => setState(() {
                ui.channel = item;
                if (item == 'Difference') ui.together = false;
              }),
              active: ui.channel == item,
            ),
          hint('64³   $current'),
        ], gap: 4),
        LayoutBuilder(
          builder: (_, bounds) {
            final side = math.min(bounds.maxWidth, math.max(206.0, h * .54));
            if (axis == CavePlane.cutaway) {
              return _TerrainView(
                key: ValueKey(path),
                area: ui.openings,
                minimal: true,
                initial: cube.y + slice,
                atlas: widget.atlas,
                height: side,
                caption: 'Cave volume',
                example: false,
                capture: (pixels) => ui.frame = pixels,
                save: (_) {},
              );
            }
            void point(double x, double y) {
              final u = (x * 64).floor().clamp(0, 63),
                  v = (y * 64).floor().clamp(0, 63);
              final text = cube.describe(axis, u, v, slice);
              if (ui.info != text) setState(() => ui.info = text);
            }

            return TerrainFrame.png(
              ui.image!,
              side,
              'Cave volume',
              (path, axis),
              pick: point,
              hover: point,
            ).widget();
          },
        ),
        Row(
          spacing: 5,
          children: [
            tool(
              'Previous slice',
              slice == 0 ? null : () => setState(() => ui.slice--),
              icon: ArcaneIcon.chevronLeft,
            ),
            Expanded(
              child: Slider(
                label: 'Cave slice',
                min: 0,
                max: 63,
                value: slice.toDouble(),
                onChanged: (n) => setState(() => ui.slice = n.round()),
              ),
            ),
            tool(
              'Next slice',
              slice == 63 ? null : () => setState(() => ui.slice++),
              icon: ArcaneIcon.chevronRight,
            ),
            label(current, size: 12, mono: true),
          ],
        ),
        if (axis == CavePlane.cutaway && !ui.openings!.hasOpenings)
          hint(
            'No openings in this sample. Move the sample or change the depth.',
          ),
        if (ui.info.isNotEmpty)
          label(ui.info, mono: true, size: 12, wrap: true),
        if (ui.channel == 'Difference')
          hint(
            'Mint · shared opening   Gold · design only   Pink · combined only',
          )
        else if (ui.channel == 'Density')
          hint('Blue · low density   Red · high density')
        else if (ui.channel == 'Biome')
          bar([
            for (final (i, key) in cube.biomes.indexed)
              if (key.isNotEmpty)
                rowItem(
                  key,
                  () => openResource('biomes/$key.json'),
                  leading: swatch(cube.biomeColors[i]),
                ),
            if (cube.biomes.where((s) => s.isNotEmpty).isEmpty)
              hint('No biome assignment in this sample.'),
          ])
        else
          bar([
            for (final cell in CaveCell.values)
              if (cube.counts[cell.index] > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    swatch(cell.rgb),
                    label(
                      '${cell.title}  ${cube.counts[cell.index]}',
                      size: 11,
                    ),
                  ],
                ),
          ], gap: 12),
        hint(
          cube.exact
              ? 'Iris   ·   ${ui.together ? "Combined carving" : loadKey(path)}   ·   seed ${cube.seed}'
              : 'Shape sketch · approximate spacing, openings and fluids. Sample in Iris for generated caves.',
        ),
        for (final link in index.usedBy[path] ?? const <Link>[])
          rowItem(
            link.from,
            () => openResource(
              link.from,
              trail: link.trail.take(link.trail.length - 1).toList(),
            ),
            leading: fileIcon(link.from),
          ),
      ], gap: 6),
    );
    return splitView(
      w,
      h,
      scene,
      caveControls(doc),
      width: 344,
      id: 'caves-$path',
    );
  }
}
