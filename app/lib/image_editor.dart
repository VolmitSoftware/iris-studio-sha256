part of 'studio.dart';

class _ImageState {
  String file = '',
      section = 'Map',
      dimension = '',
      binding = '',
      issue = '',
      readout = '';
  PngSource? source;
  ImagePreview? preview;
  NoiseGrid? sample;
  NoiseRequest? sampleGrid;
  Uint8List? sampleImage;
  void clearSample() {
    sample = null;
    sampleGrid = null;
    sampleImage = null;
  }

  ImageField? field;
  Object? cached, rendered;
  int? chosen;
  String channel = 'SURFACE_BLOCK';
  bool chunks = false, regions = false, border = true;
  double zoom = 1, x = 0, z = 0;
  void reset() {
    zoom = 1;
    x = z = 0;
    readout = '';
  }

  void load(
    Pack pack,
    String path,
    Json? doc,
    MapBindings bindings,
    Json? current,
  ) {
    if (file != path) {
      reset();
      chosen = null;
      section = 'Map';
      file = path;
    }
    final png = doc == null ? path : 'images/${doc["source"]}.png';
    final bytes = pack.files[png];
    final key = (path, pack.files[path], bytes);
    if (key != cached) {
      issue = '';
      cached = key;
      field = null;
      readout = '';
      if (source?.bytes != bytes) source = null;
      try {
        if (bytes == null) {
          throw FormatException('Choose a source PNG. Missing $png.');
        }
        source ??= PngSource(bytes);
        if (doc != null) field = ImageField(source!, doc);
      } on FormatException catch (e) {
        issue = e.message;
      }
    }
    final state = (
      cached,
      pack,
      dimension,
      binding,
      chunks,
      regions,
      border,
      zoom,
      x,
      z,
    );
    if (state != rendered) {
      clearSample();
      rendered = state;
      preview = null;
      if (field != null) {
        issue = '';
        try {
          final boundary = bindings.dimension['worldBoundary'];
          preview = ImagePreview(
            pack,
            field!,
            bindings,
            current,
            zoom: zoom,
            offsetX: x,
            offsetZ: z,
            grid: chunks,
            regions: regions,
            boundary: border && boundary is Json ? boundary : null,
          );
        } on FormatException catch (e) {
          issue = e.message;
        }
      }
    }
  }
}

extension _ImageEditor on _Studio {
  void revealImage(String dest) {
    if (tab == 'Tool' && view == 'Image maps') {
      selectToolFile(dest);
    } else {
      openResource(dest, section: 'Design');
    }
  }

  void imageFromNoise() {
    final source = noiseUI.grid!;
    final bytes = grayscaleMap(source);
    createImageMap(
      PngSource(bytes),
      null,
      span: noiseUI.span,
      centerX: noiseUI.x,
      centerZ: noiseUI.z,
    );
  }

  void createImageMap(
    PngSource source,
    String? raw, {
    double? span,
    int centerX = 0,
    int centerZ = 0,
  }) {
    var name = raw == null ? '' : loadKey(raw);
    var type = source.types.first;
    final base = pack.read(pack.dimension)['dimensionHeight'];
    panel('Create image map', (w, h) {
      final image = raw ?? 'images/$name.png';
      final dest = 'image-maps/$name.json';
      final valid =
          name.split('/').every(identifier.hasMatch) &&
          !pack.files.containsKey(dest) &&
          (raw != null || !pack.files.containsKey(image));
      return scroll(
        stack([
          TextInput(
            label: 'Map key',
            value: name,
            onChanged: (s) => setState(() => name = s),
          ),
          hint('$image   →   $dest'),
          if (!valid && name.isNotEmpty) hint('Use an unused resource key.'),
          group('Interpretation'),
          bar([
            for (final s in source.types)
              tool(s, () => setState(() => type = s), active: type == s),
          ]),
          hint(
            '${source.width} × ${source.height} · ${source.depth}-bit ${source.layout}',
          ),
          bar([
            action(
              'Create map',
              !valid
                  ? null
                  : () {
                      final doc = <String, dynamic>{
                        'source': loadKey(image),
                        'type': type,
                        'outOfBounds': 'CLAMP',
                        'sourceOrigin': {
                          'x': source.width ~/ 2,
                          'z': source.height ~/ 2,
                        },
                        'origin': {'x': centerX, 'z': centerZ},
                        if (span != null) 'blocksPerPixel': span / source.width,
                        'sampling': type == 'COLOR_MAP' || type == 'BINARY_MASK'
                            ? 'NEAREST'
                            : 'BILINEAR',
                        if (type.endsWith('_HEIGHT')) ...{
                          'minimumHeight': base is Json
                              ? base['min'] ?? -64
                              : -64,
                          'maximumHeight': base is Json && base['max'] is num
                              ? base['max'] - 1
                              : 319,
                        },
                        if (type == 'COLOR_MAP') 'colors': <String, dynamic>{},
                      };
                      closePanel();
                      final data = raw == null
                          ? pack.write(image, source.bytes)
                          : pack;
                      change(() => history!.edit(data.write(dest, doc)));
                      revealImage(dest);
                    },
              primary: true,
            ),
            tool('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  void replaceImage(String image) => run(() async {
    final bytes = await host.pick('png');
    if (bytes == null) return;
    final src = PngSource(bytes);
    panel(
      'Replace PNG',
      (w, h) => scroll(
        stack([
          heading(image),
          Image.memory(
            bytes,
            alt: 'Replacement pixels',
            height: math.min(310.0, h * .55),
            fillWidth: true,
          ),
          hint(
            '${src.width} × ${src.height}   ${src.depth}-bit ${src.layout}. This changes ${index.usedBy[image]?.length ?? 0} linked maps.',
          ),
          bar([
            action('Replace in draft', () {
              closePanel();
              change(() => history!.edit(pack.write(image, bytes)));
            }, primary: true),
            tool('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  });

  void sampleImage(ImagePreview world) {
    final ui = imageUI;
    final request = NoiseRequest(
      path,
      size: 480,
      x: world.center.x.round(),
      z: world.center.z.round(),
      span: (world.step * world.size).clamp(4, 65536).toDouble(),
    );
    generateView<Float32List>(
      (report) => renderTool(
        NoiseTool(seed, request),
        report,
        () => host.noise(pack, seed, request, report: report),
      ),
      (samples) {
        if (ui.preview != world || path != request.path) return;
        ui.sampleGrid = request;
        ui.sample = NoiseGrid(samples, request.size);
        ui.sampleImage = ui.sample!.image(
          colours: world.field.heights
              ? NoiseColours.terrain
              : NoiseColours.grayscale,
        );
      },
    );
  }

  Widget imagePanels(double h, Json? doc) {
    final ui = imageUI,
        source = ui.source,
        field = ui.field,
        world = ui.preview;
    final raw = doc == null ? path : 'images/${doc['source']}.png';
    void read(int i, int j, {PlanePoint? location}) {
      if (source == null) return;
      final inside = i >= 0 && i < source.width && j >= 0 && j < source.height;
      final rgb = inside ? source.rgb(i, j) : null;
      final sample =
          location ?? field?.placement.world(i.toDouble(), j.toDouble());
      var result = inside ? 'Pixel $i, $j   ${rgbKey(rgb!)}' : 'Outside image';
      if (inside) result += '   α ${source.opacity(i, j).toStringAsFixed(3)}';
      if (field != null && sample != null) {
        final x = sample.x, z = sample.z;
        result += '   X ${x.toStringAsFixed(2)}  Z ${z.toStringAsFixed(2)}';
        try {
          result += field.categorical
              ? '   ${field.target(x, z) ?? 'Unassigned'}'
              : field.heights
              ? '   Y ${field.height(x, z).toStringAsFixed(2)}'
              : '   Weight ${field.sample(x, z).toStringAsFixed(3)}';
          if (world != null && world.masks.layers.isNotEmpty) {
            result += '   Mask ${world.masks.weight(x, z).toStringAsFixed(3)}';
          }
        } on FormatException catch (e) {
          result += '   ${e.message}';
        }
      }
      setState(() {
        ui.readout = result;
        ui.chosen = rgb;
        if (rgb != null && field?.categorical == true) ui.section = 'Legend';
      });
    }

    Widget sourceArea(double width) {
      if (source == null) return hint('No image');
      final factor = math.min(
        width / source.width,
        math.min(440.0, h * .57) / source.height,
      );
      final w = source.width * factor, hh = source.height * factor;
      return Center(
        child: Surface(
          source.bytes,
          w,
          hh,
          'Source pixels',
          pick: (x, y) => read((x / factor).floor(), (y / factor).floor()),
        ).widget(),
      );
    }

    Widget resultArea(double width) {
      if (world == null || field == null) {
        return hint('Choose a compatible type.');
      }
      final side = math.min(width, math.min(440.0, h * .57));
      return Center(
        child: Surface(
          world.png,
          side,
          side,
          'World sampling',
          pick: (x, y) {
            final p = world.worldAt(x / side, y / side);
            final pt = field.placement.image(p.x, p.z);
            read(pt.x.floor(), pt.z.floor(), location: p);
          },
          drag: (x, z) => setState(() {
            ui.x -= x * world.step * world.size / side;
            ui.z -= z * world.step * world.size / side;
          }),
          wheel: (delta) => setState(
            () => ui.zoom = (ui.zoom * (delta > 0 ? .8 : 1.25)).clamp(.125, 64),
          ),
        ).widget(),
      );
    }

    return inset(
      stack([
        previewToolbar([
          if (world != null && !world.field.categorical && canSampleTools)
            action(
              'Sample with Iris',
              generating ? null : () => sampleImage(world),
              primary: true,
            ),
          tool('Import PNG', () => newResource(type: 'images')),
          if (pack.files.containsKey(raw))
            tool('Replace PNG', () => replaceImage(raw)),
          if (source != null) ...[
            action(
              'Create image map',
              () => createImageMap(source, raw),
              primary: doc == null,
            ),
            tool(
              'Save source',
              () => run(() async {
                await host.save(raw.split('/').last, source.bytes);
              }),
            ),
          ],
          if (world != null)
            tool(
              'Save interpretation',
              () => run(() async {
                await host.save(
                  '${loadKey(path).split("/").last}-world.png',
                  world.png,
                );
              }),
              icon: ArcaneIcon.download,
            ),
        ], available: world != null && !world.field.categorical),
        if (viewError.isNotEmpty) hint(viewError),
        if (ui.issue.isNotEmpty) hint(ui.issue),
        if (source != null) ...[
          label(
            '$raw   ·   ${source.width} × ${source.height}   ·   ${source.depth}-bit ${source.layout}',
            muted: true,
            wrap: true,
            size: 12,
          ),
          LayoutBuilder(
            builder: (_, bounds) {
              final w = bounds.maxWidth;
              final compact = w < 490 || world == null;
              final width = compact ? w : (w - 10) / 2;
              final children = [
                stack([heading('Source pixels'), sourceArea(width)], gap: 5),
                if (world != null)
                  stack([heading('World sampling'), resultArea(width)], gap: 5),
              ];
              return compact
                  ? stack(children)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [for (final c in children) Expanded(child: c)],
                    );
            },
          ),
          if (world != null)
            bar([
              tool(
                'Chunks',
                () => setState(() => ui.chunks = !ui.chunks),
                active: ui.chunks,
              ),
              tool(
                'Regions grid',
                () => setState(() => ui.regions = !ui.regions),
                active: ui.regions,
              ),
              tool(
                'World boundary',
                () => setState(() => ui.border = !ui.border),
                active: ui.border,
              ),
              tool('Reset view', () => setState(ui.reset)),
            ]),
          if (ui.sampleGrid case final grid?) ...[
            rule(),
            bar([
              heading('Iris samples'),
              hint('X ${grid.x}   Z ${grid.z}   ${grid.span.round()} blocks'),
              tool(
                'Close samples',
                () => setState(ui.clearSample),
                icon: ArcaneIcon.x,
              ),
            ]),
            hint(
              'Normalized source before masks and overlays   ·   ${ui.sample!.min.toStringAsFixed(4)} – ${ui.sample!.max.toStringAsFixed(4)}',
            ),
            Image.memory(
              ui.sampleImage!,
              alt: 'Iris normalized source',
              height: math.min(360, h * .42),
              fillWidth: true,
            ),
          ],
          if (ui.readout.isEmpty)
            hint(
              'Select a pixel to inspect its value.${world == null ? "" : " Drag the world view to pan and scroll to zoom."}',
            )
          else
            label(ui.readout, mono: true, size: 12, wrap: true),
          if (field != null) ...[
            rule(),
            if (field.categorical)
              hint(
                '${field.legend.length} legend entries   ·   ${field.unknown} unknown pixels   ·   ${field.conflicts} ambiguous',
              )
            else if (field.heights)
              hint(
                'Y ${field.min} to ${field.max}   ·   offset ${field.shift}',
              ),
            hint(
              '${field.sampling}   ·   ${field.bounds}   ·   ${field.placement.scale} blocks/pixel',
            ),
            for (final message in field.diagnostics)
              label(
                message,
                color: const Color(0xffd89d41),
                wrap: true,
                size: 12,
              ),
          ],
          if (doc == null)
            for (final ref in index.usedBy[raw] ?? const <Link>[])
              rowItem(ref.from, () => revealImage(ref.from)),
        ],
      ], gap: 8),
    );
  }

  Widget imageSettings(Json doc) {
    final ui = imageUI, source = ui.source;
    final type = '${doc['type'] ?? 'GRAYSCALE_HEIGHT'}';
    final exact = type == 'COLOR_MAP' || type == 'BINARY_MASK';
    void update(String field, dynamic v) => mutate((d) => d[field] = v);
    Widget number(
      String key,
      num fallback, {
      bool integer = false,
      num? min,
      num? max,
    }) => inspectorField(
      key,
      doc[key] ?? fallback,
      (v) => update(key, v),
      title: words(key),
      width: 130,
      decimal: !integer,
      min: min,
      max: max,
    );
    Widget toggle(String key, [bool fallback = false]) => Checkbox(
      label: words(key),
      value: (doc[key] ?? fallback) == true,
      onChanged: (v) => update(key, v),
    );
    return stack([
      rowItem(
        'Choose PNG',
        () => selectAsset(
          'Select PNG',
          index.byType['images'] ?? [],
          'images/${doc["source"]}.png',
          (file) => update('source', loadKey(file)),
        ),
        text: '${doc['source'] ?? 'Select PNG'}',
        leading: art('image-maps'),
        trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
      ),
      enumRow(
        'map type',
        type,
        source?.types ??
            [
              'GRAYSCALE_HEIGHT',
              'BINARY_MASK',
              'GRAYSCALE_MASK',
              'RGB_HEIGHT',
              'COLOR_MAP',
              'ALPHA_MASK',
            ],
        (next) => mutate((d) {
          d['type'] = next;
          if (next == 'BINARY_MASK' || next == 'COLOR_MAP') {
            d['sampling'] = 'NEAREST';
          }
          if (next == 'ALPHA_MASK') d['alpha'] = 'IGNORE';
          if (next == 'COLOR_MAP') d['smoothingRadius'] = 0;
        }),
      ),
      enumRow('sampling', doc['sampling'] ?? 'NEAREST', [
        'NEAREST',
        if (!exact) ...['BILINEAR', 'BICUBIC'],
      ], (s) => update('sampling', s)),
      enumRow('outOfBounds', doc['outOfBounds'] ?? 'FALLBACK', [
        'FALLBACK',
        'CLAMP',
        'REPEAT',
        'MIRROR',
        'ERROR',
      ], (s) => update('outOfBounds', s)),
      if (type != 'ALPHA_MASK')
        enumRow('alpha', doc['alpha'] ?? 'IGNORE', [
          'IGNORE',
          'MASK',
          'TRANSPARENT_IS_FALLBACK',
          'ERROR',
        ], (s) => update('alpha', s)),
      if (type == 'COLOR_MAP') ...[
        group('Color matching'),
        number('colorTolerance', 0, min: 0, max: 441.672956),
        enumRow('unknownColor', doc['unknownColor'] ?? 'ERROR', [
          'ERROR',
          'FALLBACK',
          'IGNORE',
        ], (s) => update('unknownColor', s)),
        rowItem(
          'Fallback target',
          () => imageTarget(null),
          text: 'Fallback target',
          trailing: label('${doc['fallbackTarget'] ?? 'Choose'}', size: 11),
        ),
        bar([
          action('Map colors', () => setState(() => ui.section = 'Legend')),
        ]),
      ] else ...[
        if (type.endsWith('_HEIGHT')) ...[
          group('Height'),
          number('minimumHeight', -64),
          number('maximumHeight', 320),
          number('verticalOffset', 0),
          toggle('clamp', true),
        ],
        if (type == 'BINARY_MASK') ...[
          group('Threshold'),
          number('threshold', .5, min: 0, max: 1),
          number('falloff', 0, min: 0, max: 1),
        ],
        toggle('inverted'),
        number('curveExponent', 1, min: .000001),
        number('smoothingRadius', 0, integer: true, min: 0, max: 32),
        number('fallbackValue', 0, min: 0, max: 1),
      ],
    ], gap: 7);
  }

  Widget coordinateSettings(Json doc) {
    final ui = imageUI, source = ui.source;
    return stack([
      heading('World placement'),
      inspectorField(
        'Blocks per pixel',
        doc['blocksPerPixel'] ?? 1,
        (n) => mutate((d) => d['blocksPerPixel'] = n),
        min: .000001,
        decimal: true,
      ),
      enumRow('rotation', doc['rotation'] ?? 'DEG_0', [
        'DEG_0',
        'DEG_90',
        'DEG_180',
        'DEG_270',
      ], (v) => mutate((d) => d['rotation'] = v)),
      for (final k in ['mirrorX', 'mirrorZ'])
        Checkbox(
          label: words(k),
          value: doc[k] == true,
          onChanged: (v) => mutate((d) => d[k] = v),
        ),
      for (final pair in ['origin', 'sourceOrigin']) ...[
        group(pair == 'origin' ? 'World origin' : 'Source pixel'),
        for (final key in ['x', 'z'])
          inspectorField(
            '$pair $key',
            doc[pair] is Json ? doc[pair][key] ?? 0 : 0,
            (v) => mutate((d) {
              final origin = d.putIfAbsent(pair, () => <String, dynamic>{});
              origin[key] = v;
            }),
            decimal: true,
            title: key.toUpperCase(),
            width: 45,
          ),
      ],
      if (source != null)
        bar([
          action(
            'Center source',
            () => mutate(
              (d) => d['sourceOrigin'] = {
                'x': source.width ~/ 2,
                'z': source.height ~/ 2,
              },
            ),
          ),
        ]),
      hint(
        'Positive X points east. Positive Z points south. Rotation turns clockwise around the source anchor.',
      ),
    ], gap: 6);
  }

  void imageTarget(int? colour) {
    final ui = imageUI;
    void done(String key) => mutate((d) {
      if (colour == null) {
        d['fallbackTarget'] = key;
        return;
      }
      final colors = d.putIfAbsent('colors', () => <String, dynamic>{}) as Json;
      colors.removeWhere((k, v) => k.toUpperCase() == rgbKey(colour));
      colors[rgbKey(colour)] = key;
    });
    if (ui.channel == 'SURFACE_BLOCK') {
      browse(
        (block) => done(
          block.contains(':') ||
                  index.byType['blocks']?.contains('blocks/$block.json') == true
              ? block
              : 'minecraft:$block',
        ),
        'grass_block',
      );
    } else {
      final type = ui.channel == 'REGION' ? 'regions' : 'biomes';
      selectAsset(
        'Choose $type',
        index.byType[type] ?? [],
        '',
        (s) => done(loadKey(s)),
      );
    }
  }

  Widget legendSettings() {
    final ui = imageUI, src = ui.source!, model = ui.field!;
    final colors = <int>{
      ?ui.chosen,
      ...model.legend.keys,
      ...src.colours.keys,
    }.toList();
    final selected = ui.chosen;
    return stack([
      enumRow('legend targets', ui.channel, [
        'SURFACE_BLOCK',
        'REGION',
        'BIOME',
      ], (s) => setState(() => ui.channel = s)),
      hint(
        'Choose a source color to assign its target. Click the image for colors outside this list.',
      ),
      if (selected != null)
        bar([
          swatch(selected, 26),
          label(rgbKey(selected), mono: true),
          action('Assign target', () => imageTarget(selected)),
        ]),
      bar([
        action(
          'Add color',
          () => pickColor('Legend color', '#548D42', (s) {
            setState(() => ui.chosen = colorCode(s));
            imageTarget(ui.chosen);
          }),
        ),
      ]),
      if (colors.length > 64 || src.omitted > 0)
        hint('First 64 colors shown. Select additional colors in the source.'),
      for (final rgb in colors.take(64))
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: _Press(
                'Assign ${rgbKey(rgb)}',
                () => imageTarget(rgb),
                height: 46,
                fill: true,
                active: rgb == selected,
                child: Row(
                  spacing: 8,
                  children: [
                    swatch(rgb, 27),
                    Expanded(
                      child: stack([
                        label(
                          '${rgbKey(rgb)}   ·   ${src.colours[rgb] ?? 0} px',
                          size: 12,
                        ),
                        label(
                          model.match(rgb) ?? 'Choose target',
                          size: 12,
                          color: paint.link,
                        ),
                      ], gap: 2),
                    ),
                    if (ui.channel == 'SURFACE_BLOCK' &&
                        (model.match(rgb) ?? '').startsWith('minecraft:'))
                      blockIcon(model.match(rgb)!, 30),
                  ],
                ),
              ),
            ),
            if (model.legend.containsKey(rgb))
              tool(
                'Remove ${rgbKey(rgb)}',
                () => mutate(
                  (d) => (d['colors'] as Json).removeWhere(
                    (key, v) => key.toUpperCase() == rgbKey(rgb),
                  ),
                ),
                icon: ArcaneIcon.x,
              ),
          ],
        ),
    ], gap: 5);
  }

  void addBinding(Json doc, MapBindings model) {
    final ui = imageUI;
    final applications = imageApplications(
      '${doc["type"] ?? "GRAYSCALE_HEIGHT"}',
    );
    var name = loadKey(path).replaceAll('/', '-');
    var app = applications.contains(ui.channel)
        ? ui.channel
        : applications.first;
    panel('Bind to dimension', (w, h) {
      final duplicate = model.binding(name) != null;
      final occupied =
          !['MASK', 'CUSTOM'].contains(app) &&
          model.items.any((e) => e['application'] == app);
      return scroll(
        stack([
          heading(ui.dimension),
          TextInput(
            label: 'Binding key',
            value: name,
            onChanged: (v) => setState(() => name = v),
          ),
          bar([
            for (final item in applications)
              tool(item, () => setState(() => app = item), active: app == item),
          ]),
          if (duplicate)
            hint('This key already exists in ${loadKey(ui.dimension)}.'),
          if (occupied) hint('This dimension already has a $app binding.'),
          bar([
            action(
              'Add binding',
              name.trim().isEmpty || occupied || duplicate
                  ? null
                  : () {
                      closePanel();
                      mutate((d) {
                        MapBindings(d).add(name, loadKey(path), app);
                        ui.binding = name;
                        if ([
                          'SURFACE_BLOCK',
                          'REGION',
                          'BIOME',
                        ].contains(app)) {
                          ui.channel = app;
                        }
                      }, resource: ui.dimension);
                    },
              primary: true,
            ),
            tool('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  Widget bindingControls(Json doc, MapBindings model, Json? current) {
    final ui = imageUI;
    final name = ui.binding;
    final refs = current?['masks'];
    void edit(void Function(MapBindings) work) =>
        mutate((d) => work(MapBindings(d)), resource: ui.dimension);
    void masks(void Function(List) work) => edit((m) {
      final owner = m.binding(name)!;
      final list = owner['masks'] as List;
      work(list);
      if (list.isEmpty) owner.remove('masks');
    });
    void layer(int i, String field, dynamic v) =>
        masks((items) => items[i][field] = v);
    return stack([
      rowItem(
        'Choose dimension',
        () => selectAsset(
          'Choose dimension',
          index.byType['dimensions'] ?? [],
          ui.dimension,
          (v) => setState(() => ui.dimension = v),
        ),
        text: loadKey(ui.dimension),
        leading: fileIcon(ui.dimension),
        trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
      ),
      bar([
        action(
          'Bind to dimension',
          () => addBinding(doc, model),
          primary: true,
        ),
      ]),
      if (model.items.isNotEmpty) group('${loadKey(ui.dimension)} bindings'),
      for (final entry in model.items)
        rowItem(
          'Binding ${entry["key"]}',
          () {
            final target = 'image-maps/${entry["map"]}.json';
            setState(() => ui.binding = '${entry['key']}');
            if (target != path && pack.files.containsKey(target)) {
              revealImage(target);
            }
          },
          text: '${entry["key"]}',
          active: entry == current,
          trailing: label(
            '${entry["application"] ?? "CUSTOM"}',
            muted: true,
            size: 11,
          ),
        ),
      if (current != null) ...[
        rule(),
        inspectorField(
          'Binding name',
          name,
          (v) => edit((m) {
            m.rename(name, v);
            ui.binding = v;
          }),
        ),
        bar([
          tool(
            'All binding settings',
            () => openResource(
              ui.dimension,
              trail: ['imageMaps', model.list.indexOf(current)],
            ),
          ),
          tool('Remove binding', () => edit((m) => m.remove(name))),
        ]),
        if (current['application'] != 'MASK') ...[
          group('Composed masks'),
          bar([
            action(
              'Add mask',
              () => pickValue('Mask binding', '', [
                for (final mask in model.items)
                  if (mask['application'] == 'MASK' && mask['key'] is String)
                    _Option(mask['key'], 'image-maps/${mask["map"]}.json'),
              ], (s) => edit((m) => m.applyMask(name, s))),
            ),
          ]),
          if (!model.items.any((e) => e['application'] == 'MASK'))
            hint('Bind a mask in this dimension to compose it with this map.'),
          if (refs is List)
            for (final (i, mask) in refs.indexed)
              if (mask is Json) ...[
                Row(
                  children: [
                    Expanded(child: label('${mask["map"]}', bold: true)),
                    tool(
                      'Move mask up',
                      i == 0
                          ? null
                          : () => masks(
                              (list) => list.insert(i - 1, list.removeAt(i)),
                            ),
                      icon: ArcaneIcon.arrowUp,
                    ),
                    tool(
                      'Move mask down',
                      i + 1 == refs.length
                          ? null
                          : () => masks(
                              (list) => list.insert(i + 1, list.removeAt(i)),
                            ),
                      icon: ArcaneIcon.arrowDown,
                    ),
                    tool(
                      'Remove mask',
                      () => masks((list) => list.removeAt(i)),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                ),
                enumRow('operation', mask['operation'] ?? 'MULTIPLY', [
                  'MULTIPLY',
                  'MINIMUM',
                  'MAXIMUM',
                  'ADD',
                  'SUBTRACT',
                ], (s) => layer(i, 'operation', s)),
                Checkbox(
                  label: 'Invert mask',
                  value: mask['inverted'] == true,
                  onChanged: (v) => layer(i, 'inverted', v),
                ),
                for (final k in ['threshold', 'falloff'])
                  inspectorField(
                    'Mask ${i + 1} $k',
                    mask[k] ?? 0,
                    (v) => layer(i, k, v),
                    title: words(k),
                    min: 0,
                    max: 1,
                    decimal: true,
                  ),
              ],
        ],
      ],
      for (final issue in model.errors(pack)) hint(issue),
    ], gap: 7);
  }

  Widget imageEditor(double w, double h, Json? doc) {
    final ui = imageUI;
    if (!pack.files.containsKey(ui.dimension)) ui.dimension = pack.dimension;
    final bindings = MapBindings(pack.read(ui.dimension));
    final matches = bindings.items.where(
      (entry) => entry['map'] == loadKey(path),
    );
    final current =
        matches.where((item) => item['key'] == ui.binding).firstOrNull ??
        matches.firstOrNull;
    ui.binding = '${current?['key'] ?? ''}';
    if (ui.file != path &&
        current != null &&
        ['BIOME', 'REGION', 'SURFACE_BLOCK'].contains(current['application'])) {
      ui.channel = current['application'];
    }
    ui.load(pack, path, doc, bindings, current);
    final panels = imagePanels(h, doc);
    if (doc == null) return scroll(panels, h, id: 'png-$path');
    final tabs = [
      'Map',
      'Position',
      if (ui.field?.categorical == true) 'Legend',
      'Bindings',
    ];
    if (!tabs.contains(ui.section)) ui.section = 'Map';
    return splitView(
      w,
      h,
      panels,
      stack([
        bar([
          for (final name in tabs)
            tool(
              name,
              () => setState(() => ui.section = name),
              active: ui.section == name,
              tab: true,
              padding: 6,
            ),
        ], gap: 2),
        switch (ui.section) {
          'Position' => coordinateSettings(doc),
          'Legend' => legendSettings(),
          'Bindings' => bindingControls(doc, bindings, current),
          _ => imageSettings(doc),
        },
      ], gap: 9),
      width: 352,
      id: 'image-$path',
    );
  }
}
