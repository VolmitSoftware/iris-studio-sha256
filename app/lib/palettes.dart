part of 'studio.dart';

const _biomeChannels = {
  'layers': 'Surface',
  'seaLayers': 'Sea floor',
  'caveCeilingLayers': 'Cave ceiling',
  'wall': 'Walls',
  'slab': 'Slabs',
};
const _dimensionChannels = {
  'rockPalette': 'Base rock',
  'fluidPalette': 'Fluid',
};

class _PaletteState {
  String channel = 'layers';
  int layer = 0, salt = 0;
  bool solo = false;
  String? signature;
  PaletteSample? sample;
  Pack? pack;
  void select(String key) {
    channel = key;
    layer = 0;
  }
}

extension _Palettes on _Studio {
  void pickMaterialBlock(Json? source, void Function(Json) receive) {
    final block = source?['block'] is String
        ? source!['block'] as String
        : 'minecraft:stone';
    final data = source?['data'];
    browse(
      (selected) {
        final name =
            selected.contains(':') ||
                pack.files.containsKey('blocks/$selected.json')
            ? selected
            : 'minecraft:$selected';
        final next = <String, dynamic>{...?source, 'block': name}
          ..remove('data');
        if (state.isNotEmpty) {
          next['data'] = {
            for (final e in state.entries)
              e.key:
                  data is Map &&
                      data.containsKey(e.key) &&
                      '${data[e.key]}' == e.value
                  ? data[e.key]
                  : e.value,
          };
        }
        receive(next);
      },
      block,
      {
        ...inlineStates(block),
        if (data is Map)
          for (final e in data.entries) '${e.key}': '${e.value}',
      },
    );
  }

  void paletteTemplate(String channel) {
    panel(
      'Material templates',
      (w, h) => scroll(
        stack([
          hint(
            'Append a stack below the current layers or replace the entire stack. Each template is an editable copy.',
          ),
          for (final preset in materialPresets.keys) ...[
            rule(),
            heading(preset),
            bar([
              for (final layer in materialPresets[preset]!)
                for (final block in layer.$3.keys) blockIcon(block, 36),
            ]),
            bar([
              for (final replace in [false, true])
                tool('${replace ? "Replace with" : "Append"} $preset', () {
                  closePanel();
                  mutate((doc) {
                    final list = doc[channel];
                    final start = replace || list is! List ? 0 : list.length;
                    doc[channel] = [
                      if (!replace && list is List) ...list,
                      ...materialLayers(preset),
                    ];
                    paletteUI.layer = start;
                  });
                }),
            ]),
          ],
        ], gap: 7),
        h,
      ),
    );
  }

  Widget paletteView(double w, double h, Json doc) {
    final ui = paletteUI;
    final channels = switch (fileType) {
      'biomes' => _biomeChannels,
      'dimensions' => _dimensionChannels,
      _ => const {'': 'Palette'},
    };
    final channel = channels.containsKey(ui.channel)
        ? ui.channel
        : channels.keys.first;
    final multiple = const [
      'layers',
      'seaLayers',
      'caveCeilingLayers',
    ].contains(channel);
    final thickness =
        fileType == 'biomes' || fileType == 'snippet/biome-palette';
    final layers = layersFor(doc, channel);
    final layerIndex = ui.layer
        .clamp(0, math.max(0, layers.length - 1))
        .toInt();
    final trail = <dynamic>[
      if (channel.isNotEmpty) channel,
      if (multiple) layerIndex,
    ];
    final raw = layers.isEmpty ? null : layers[layerIndex];
    final layer = resolveMaterial(pack, raw);
    final entries = layer?['palette'] is List
        ? layer!['palette'] as List
        : const [];
    final weights = [
      for (final entry in entries) weightOf(resolveMaterial(pack, entry)),
    ];
    final total = weights.fold<int>(0, (a, b) => a + b);
    final signature = jsonEncode([
      path,
      channel,
      layers,
      seed,
      ui.salt,
      if (ui.solo) layerIndex,
    ]);
    if (ui.signature != signature || ui.pack != pack) {
      ui.pack = pack;
      ui.signature = signature;
      ui.sample = PaletteSample(
        pack,
        layers,
        seed + ui.salt,
        isolate: ui.solo ? layerIndex : null,
      );
    }
    final monitor = toolModel;
    final target = path, salt = ui.salt, solo = ui.solo ? layerIndex : null;
    final model = ui.sample!.model;
    monitor.bind(pack,seed,'Palette cross-section',model,(source,worldSeed) {
      final stack=layersFor(source.read(target),channel);
      return PaletteSample(source,stack,worldSeed+salt,isolate:solo).model;
    });
    void editLayer(void Function(Json target) write) {
      mutate((root) {
        final target = layersFor(root, channel)[layerIndex];
        if (target is! Json) {
          throw const FormatException('Open the referenced layer to edit it.');
        }
        write(target);
      });
    }

    void updateList(void Function(List) edit) {
      mutate((root) {
        final list = root.putIfAbsent(channel, () => <dynamic>[]);
        if (list is! List) {
          throw const FormatException('Expected a layer list.');
        }
        edit(list);
        if (list.isEmpty && channel != 'layers') root.remove(channel);
      });
    }

    void addLayer() {
      pickMaterialBlock(null, (block) {
        final item = <String, dynamic>{
          'palette': [block],
        };
        if (multiple) {
          updateList((list) {
            list.add(item);
            ui.layer = list.length - 1;
          });
        } else {
          mutate((root) => root[channel] = item);
        }
      });
    }

    void move(int where) => updateList((list) {
      list.insert(where, list.removeAt(layerIndex));
      ui.layer = where;
    });
    Widget layerRow(int i) {
      final entry = resolveMaterial(pack, layers[i]);
      final list = entry?['palette'];
      final min = entry?['minHeight'] ?? 1, max = entry?['maxHeight'] ?? 1;
      return _Press(
        'Layer ${i + 1}',
        () => setState(() => ui.layer = i),
        fill: true,
        height: 46,
        active: i == layerIndex,
        child: Row(
          spacing: 6,
          children: [
            label('${i + 1}', muted: true, size: 12),
            if (list is List)
              for (final item in list.take(3))
                if (resolveMaterial(pack, item) case final Json block)
                  blockIcon(blockWithState(block), 34),
            Expanded(
              child: label(
                entry == null
                    ? 'Missing layer'
                    : layers[i] is String
                    ? '${layers[i]}'
                    : summary(list),
                size: 12,
              ),
            ),
            if (thickness)
              label(
                '$min${max == min ? "" : "–$max"} ${min==1 && max==1 ? "block" : "blocks"}',
                muted: true,
                size: 11,
              ),
          ],
        ),
      );
    }

    final tabs=bar([
          for (final entry in channels.entries)
            tool(
              entry.value,
              () => setState(() => ui.select(entry.key)),
              active: entry.key == channel,
              tab: true,
            ),
        ], gap: 2);
    final inlineTabs=tab=='Tool' && w>=968;
    final scene = inset(
      stack([
        if(!inlineTabs) tabs,
        if (model.voxels.isNotEmpty)
          if(!previewDetached) monitor.preview(this,math.max(172.0,h*.49))
          else const SizedBox.shrink()
        else
          SizedBox(
            height: 140,
            child: Center(
              child: hint('Add a layer to see the material cross-section.'),
            ),
          ),
        bar([
          if (layers.length > 1)
            tool(
              'Only this layer',
              () => setState(() => ui.solo = !ui.solo),
              active: ui.solo,
            ),
          tool('Resample', () => setState(() => ui.salt++),icon:ArcaneIcon.repeat),
          if (model.voxels.isNotEmpty)
            tool(
              'Save palette image',
              () => run(() async {
                await monitor.save(this,'${loadKey(path).split("/").last}-palette.png');
              }),
              icon:ArcaneIcon.download,
            ),
        ]),
        hint(
          'Material sketch at seed ${seed + ui.salt} · up to 30 blocks deep. Slope and generator conditions are evaluated by Iris.',
        ),
        if (ui.sample!.unresolved.isNotEmpty)
          hint(
            'Unresolved material references · ${ui.sample!.unresolved.length}',
          ),
        rule(),
        bar([
          heading(channels[channel]!),
          if (multiple || raw == null) action('Add layer', addLayer),
          if (multiple)
            action('Material templates', () => paletteTemplate(channel)),
        ]),
        for (var i = 0; i < layers.length; i++) layerRow(i),
      ], gap: 5),
      x: 14,
      y: 10,
    );

    final inspector = stack([
      heading(multiple ? 'Layer ${layerIndex + 1}' : '${channels[channel]}'),
      if (raw == null) ...[
        hint('This material is optional. Choose the first block to create it.'),
        bar([action('Choose first block', addLayer, primary: true)]),
      ] else ...[
        bar([
          tool('Layer settings', () => jump(trail)),
          if (multiple) ...[
            tool(
              'Move layer up',
              layerIndex == 0 ? null : () => move(layerIndex - 1),
              icon: ArcaneIcon.arrowUp,
            ),
            tool(
              'Move layer down',
              layerIndex + 1 == layers.length
                  ? null
                  : () => move(layerIndex + 1),
              icon: ArcaneIcon.arrowDown,
            ),
            tool(
              'Duplicate layer',
              () => updateList((list) {
                list.insert(layerIndex + 1, Schemas.copy(list[layerIndex]));
                ui.layer = layerIndex + 1;
              }),
              icon: ArcaneIcon.copy,
            ),
            tool(
              'Remove layer',
              layers.length == 1 && channel == 'layers'
                  ? null
                  : () => updateList((list) => list.removeAt(layerIndex)),
              icon: ArcaneIcon.x,
            ),
          ],
        ], gap: 1),
        if (raw is String) ...[
          label(raw, mono: true, wrap: true),
          bar([
            action(
              'Open snippet',
              layer == null
                  ? null
                  : () =>
                        openResource(raw.endsWith('.json') ? raw : '$raw.json'),
            ),
            if (layer != null)
              action(
                'Inline layer',
                () => mutate((d) {
                  if (multiple) {
                    d[channel][layerIndex] = layer;
                  } else {
                    d[channel] = layer;
                  }
                }),
              ),
          ]),
        ] else if (layer != null) ...[
          if (thickness) ...[
            inspectorField(
              'Minimum thickness',
              layer['minHeight'] ?? 1,
              (value) => editLayer((target) {
                target['minHeight'] = value;
                if (value > (target['maxHeight'] ?? 1)) {
                  target['maxHeight'] = value;
                }
              }),
              title: 'Min thickness',
              min: 0,
              max: 2032,
            ),
            inspectorField(
              'Maximum thickness',
              layer['maxHeight'] ?? 1,
              (value) => editLayer((target) {
                target['maxHeight'] = value;
                if (value < (target['minHeight'] ?? 1)) {
                  target['minHeight'] = value;
                }
              }),
              title: 'Max thickness',
              min: 1,
              max: 2032,
            ),
          ],
          inspectorField(
            'Layer zoom',
            layer['zoom'] ?? 5,
            (value) => editLayer((target) => target['zoom'] = value),
            decimal: true,
            min: .0001,
          ),
          rowItem(
            'Layer noise',
            () {
              if (layer['style'] == null) {
                editLayer((target) => target['style'] = {'style': 'STATIC'});
              }
              jump([...trail, 'style']);
            },
            leading: art('noise'),
            trailing: label(
              layer['style'] == null ? 'Static' : summary(layer['style']),
              muted: true,
            ),
          ),
          rule(),
          Row(
            children: [
              Expanded(child: heading('Blocks')),
              tool(
                'Add block',
                () => pickMaterialBlock(
                  null,
                  (block) => editLayer((target) {
                    (target.putIfAbsent('palette', () => []) as List).add(
                      block,
                    );
                  }),
                ),
                icon: ArcaneIcon.plus,
              ),
            ],
          ),
          if (total > 0) hint('Relative weights · $total total'),
          for (final (i, entry) in entries.indexed) ...[
            if (entry is Json) ...[
              Row(
                spacing: 4,
                children: [
                  Expanded(
                    child: _Press(
                      'Change block ${i + 1}',
                      () => pickMaterialBlock(
                        entry,
                        (next) => editLayer((d) => d['palette'][i] = next),
                      ),
                      fill: true,
                      height: 52,
                      padding: 2,
                      child: Row(
                        spacing: 6,
                        children: [
                          blockIcon(blockWithState(entry), 42),
                          Expanded(
                            child: stack([
                              label(
                                normalizeBlock(blockWithState(entry)),
                                bold: true,
                              ),
                              label(
                                '${(weights[i] * 100 / total).toStringAsFixed(1)}%${entry["data"] is Map ? " · ${stateSuffix(inlineStates(blockWithState(entry)))}" : ""}',
                                size: 11,
                                muted: true,
                              ),
                            ], gap: 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  tool(
                    'Block ${i + 1} settings',
                    () => jump([...trail, 'palette', i]),
                    icon: ArcaneIcon.pencil,
                  ),
                  tool(
                    'Remove block ${i + 1}',
                    entries.length <= 1
                        ? null
                        : () => editLayer(
                            (target) => target['palette'].removeAt(i),
                          ),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
              inspectorField(
                'Weight ${i + 1}',
                entry['weight'] ?? 1,
                (value) => editLayer(
                  (target) => target['palette'][i]['weight'] = value,
                ),
                min: 1,
                max: 1000,
                title: 'Weight',
              ),
            ] else
              rowItem('$entry', () => jump([...trail, 'palette'])),
            rule(),
          ],
          bar([
            action(
              'Add material',
              () => pickMaterialBlock(
                null,
                (block) => editLayer(
                  (target) => (target.putIfAbsent('palette', () => []) as List)
                      .add(block),
                ),
              ),
            ),
          ]),
        ],
      ],
    ], gap: 7);
    return splitView(
      w,
      h,
      scene,
      inspector,
      id: 'palette-$path-$channel-$layerIndex',
      tabs:inlineTabs ? tabs : null,
      keepScene: true,
    );
  }
}
