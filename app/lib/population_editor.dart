part of 'studio.dart';

extension _PopulationEditor on _Studio {
  void newPopulation({String? owner}) {
    final plan = Population(owner ?? pack.dimension);
    PopulationPreset? selected = PopulationPreset.pasture;
    final owners = [
      for (final kind in ['dimensions', 'regions', 'biomes'])
        ...index.targets(kind),
    ];
    void show() => panel('Create spawn group', (w, h) {
      final issue = plan.error(pack);
      Widget option(
        String title,
        String current,
        Iterable<String> choices,
        void Function(String) edit,
      ) => enumRow(title, current, choices, (s) {
        edit(s);
        show();
      }, title: title);
      return scroll(
        stack([
          bar([
            for (final p in PopulationPreset.values)
              tool(
                p.title,
                () => setState(() {
                  selected = p;
                  plan.preset(p);
                }),
                active: selected == p,
              ),
          ]),
          TextInput(
            label: 'Spawn key',
            value: plan.key,
            placeholder: 'forest/rangers',
            onChanged: (s) => setState(() => plan.key = s),
          ),
          TextInput(
            label: 'Name tag',
            value: plan.name,
            onChanged: (s) => setState(() => plan.name = s),
          ),
          option(
            'Creature',
            plan.entity,
            widget.schemas.registryValues({'x-registry': 'entity_type'}),
            (s) {
              plan.entity = s;
              selected = null;
            },
          ),
          option(
            'Position',
            plan.group,
            ['NORMAL', 'CAVE', 'UNDERWATER', 'BEACH'],
            (s) {
              plan.group = s;
              selected = null;
            },
          ),
          option(
            'Surface',
            plan.surface,
            List<String>.from(
              widget.schemas.resolve(
                'entities',
                widget.schemas.root('entities')['properties']['surface'],
              )['enum'],
            ),
            (s) {
              plan.surface = s;
              selected = null;
            },
          ),
          if (!plan.marker)
            option('Spawn in', plan.owner, owners, (s) => plan.owner = s),
          bar([
            Checkbox(
              label: 'Initial population',
              value: plan.initial,
              onChanged: (v) => setState(() => plan.initial = v),
            ),
            Checkbox(
              label: 'Use object marker',
              value: plan.marker,
              onChanged: (v) => setState(() => plan.marker = v),
            ),
            Checkbox(
              label: 'Replace vanilla drops',
              value: plan.replaceDrops,
              onChanged: (v) => setState(() => plan.replaceDrops = v),
            ),
          ]),
          if (plan.replaceDrops)
            option(
              'Drop item',
              plan.item,
              widget.schemas.registryValues({'x-registry': 'item'}),
              (s) => plan.item = s,
            ),
          if (plan.marker)
            hint(
              'After creation, tag a block on an object placement to activate the marker.',
            ),
          if (!plan.initial)
            hourStrip(plan.start, plan.end)
          else
            hint('Initial population runs once when the chunk is ready.'),
          hint(
            'Up to ${plan.amount} per group   ·   ${plan.documents.length} new files',
          ),
          if (plan.key.isNotEmpty && issue != null)
            Text(issue, color: TextColor.error),
          bar([
            action(
              'Create linked resources',
              issue == null
                  ? () {
                      try {
                        final next = plan.build(pack);
                        closePanel();
                        change(() => history!.edit(next));
                        showView('Entities and loot');
                        selectToolFile(
                          '${plan.marker ? "markers" : "spawners"}/${plan.key}.json',
                        );
                      } catch (e) {
                        setState(() => message = e.toString());
                      }
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ], gap: 6),
        h,
        id: 'new-population',
      );
    });
    show();
  }

  Widget hourStrip(num start, num end) => stack([
    label(
      start == end
          ? (start == -1 ? 'Never active' : 'All day')
          : 'Active from $start to $end${start > end ? " across midnight" : ""}',
      bold: true,
    ),
    Row(
      spacing: 2,
      children: [
        for (int i = 0; i < 24; i++)
          Expanded(
            child: Tooltip(
              message: '$i:00',
              child: Container(
                height: 18,
                color: activeHour(start, end, i) ? paint.link : paint.border,
              ),
            ),
          ),
      ],
    ),
    Row(
      children: [
        for (final hour in ['00', '06', '12', '18'])
          Expanded(child: label(hour, mono: true, size: 11, muted: true)),
      ],
    ),
  ], gap: 3);

  void populationFile(String file) {
    if (tab == 'Tool' && toolFiles.contains(file)) {
      selectToolFile(file);
    } else {
      openResource(file, section: 'Design');
    }
  }

  Widget populationDesigner(double w, double h, Json doc) {
    final fields = _Fields(this, doc);
    final incoming = index.usedBy[path] ?? [];
    final outgoing = index.uses[path] ?? [];
    final (scene, controls) = switch (fileType) {
      'spawners' => spawnerEditor(fields),
      'entities' => entityEditor(fields),
      'markers' => markerEditor(fields),
      _ => lootEditor(fields),
    };
    return splitView(
      w,
      h,
      inset(
        stack([
          bar([
            heading(words(loadKey(path).split('/').last)),
            action('Create spawn group', () => newPopulation()),
            action('New resource', () => newResource()),
          ]),
          hint(path),
          scene,
          rule(),
          for (final (title, files) in [
            ('Used by', incoming.map((e) => e.from).toSet()),
            ('Uses', outgoing.map((e) => e.to).toSet()),
          ]) ...[
            if (files.isNotEmpty) group(title),
            for (final file in files)
              rowItem(
                'Follow $file',
                pack.files.containsKey(file)
                    ? () => populationFile(file)
                    : null,
                text: file,
                leading: fileIcon(file),
                trailing: pack.files.containsKey(file)
                    ? ArcaneIcon.chevronRight(size: IconSize.sm)
                    : hint('Missing'),
              ),
          ],
          if (!index.reachable.contains(path))
            hint('This file has no link from a dimension.'),
          if (fileType == 'spawners')
            bar([
              action(
                'Assign spawner',
                () => selectAsset(
                  'Place spawner',
                  [
                    for (final type in ['dimensions', 'regions', 'biomes'])
                      ...index.targets(type),
                  ],
                  '',
                  (s) {
                    try {
                      final next = pack.attach(s, path);
                      change(() => history!.edit(next));
                    } catch (e) {
                      setState(() => message = e.toString());
                    }
                  },
                ),
              ),
            ]),
        ]),
      ),
      controls,
      id: 'population-$path',
      width: 340,
    );
  }

  (Widget, Widget) spawnerEditor(_Fields f) {
    final clock = f.child('timeBlock');
    final light = f.child('allowedLightLevels');
    final start = clock.get('startHour', 0), end = clock.get('endHour', 0);
    Widget pool(String key, String title) {
      final rows = f.get(key, []);
      return stack([
        Row(
          children: [
            Expanded(child: group(title)),
            tool(
              'Add $key',
              () => f.addReference(
                key,
                'entities',
                title: 'Choose an entity',
                unique: false,
                wrap: (s) => {
                  'entity': s,
                  'rarity': 1,
                  'minSpawns': 1,
                  'maxSpawns': 1,
                },
              ),
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        if (rows is List && rows.isEmpty) hint('No entries'),
        if (rows is List)
          for (final (i, value) in rows.indexed)
            if (value is Json)
              spawnRow(f, key, i)
            else
              rowItem('$value', () => f.open(key)),
      ], gap: 4);
    }

    return (
      stack([
        if (f.get('timeBlock') is String)
          rowItem('Linked time window', () => f.open('timeBlock'))
        else if (start is num && end is num)
          hourStrip(start, end),
        pool('spawns', 'Ongoing spawns'),
        hint('Lower rarity makes an entry more likely among eligible spawns.'),
        pool('initialSpawns', 'Initial population'),
        hint('Initial spawns ignore time, light, weather and rate limits.'),
        for (final issue in populationErrors('spawners', f.doc))
          Text(issue, color: TextColor.error),
      ]),
      stack([
        heading('Placement'),
        f.options('group', 'NORMAL'),
        f.numeric('maxEntitiesPerChunk', 1, title: 'Chunk limit'),
        f.options('weather', 'ANY'),
        group('Ongoing spawns'),
        if (f.get('timeBlock') is! String) ...[
          bar([
            for (final (name, a, b) in [
              ('Day', 6, 18),
              ('Night', 18, 6),
              ('Any time', 0, 0),
            ])
              tool(
                name,
                () => clock.update((d) {
                  d['startHour'] = a;
                  d['endHour'] = b;
                }),
                active: start == a && end == b,
              ),
          ]),
          clock.number('startHour', 0, min: -1, max: 24),
          clock.number('endHour', 0, min: -1, max: 24),
        ],
        if (f.get('allowedLightLevels') is String)
          rowItem('Linked light range', () => f.open('allowedLightLevels'))
        else ...[
          for (final (key, value) in [('min', 0), ('max', 15)])
            inspectorField(
              'Light $key',
              light.get(key, value),
              (v) => light.update((d) {
                d.putIfAbsent('min', () => 0);
                d.putIfAbsent('max', () => 15);
                d[key] = v;
              }),
              min: 0,
              max: 15,
            ),
        ],
        for (final key in ['maximumRate', 'maximumRatePerChunk'])
          if (f.get(key) != null)
            rowItem(words(key), () => f.open(key))
          else
            action(
              'Add ${words(key).toLowerCase()}',
              () => f.set(key, {
                'amount': 1,
                'per': {'seconds': 30},
              }),
            ),
      ]),
    );
  }

  Widget spawnRow(_Fields root, String key, int i) {
    final f = root.child(key).child(i, prefix: '$key ${i + 1}');
    return stack([
      Row(
        children: [
          Expanded(
            child: f.reference(
              'entity',
              'entities',
              title: 'Entity ${i + 1}',
              optional: false,
            ),
          ),
          tool(
            'Remove $key ${i + 1}',
            () => root.removeAt(key, i),
            icon: ArcaneIcon.x,
          ),
        ],
      ),
      bar([
        for (final (field, title) in [
          ('minSpawns', 'Min'),
          ('maxSpawns', 'Max'),
          ('rarity', 'Rarity'),
        ])
          SizedBox(
            width: 150,
            child: f.numeric(field, 1, title: title, width: 46),
          ),
      ]),
    ], gap: 3);
  }

  Widget itemPicker(
    String title,
    String current,
    void Function(String) update,
  ) => enumRow(
    title,
    current,
    widget.schemas.registryValues({'x-registry': 'item'}),
    update,
    title: title,
  );

  (Widget, Widget) entityEditor(_Fields f) {
    Widget gear(String key) {
      final slot = f.child(key, prefix: key);
      final exists = f.get(key) != null;
      if (f.get(key) is String) {
        return rowItem('$key   ·   ${f.get(key)}', () => f.open(key));
      }
      return stack([
        Row(
          children: [
            Expanded(
              child: itemPicker(
                words(key),
                slot.get('type', 'Empty'),
                (s) => slot.set('type', s),
              ),
            ),
            if (exists)
              tool('Clear $key', () => f.set(key, null), icon: ArcaneIcon.x),
          ],
        ),
        if (exists)
          bar([
            SizedBox(
              width: 196,
              child: slot.numeric('rarity', 1, title: '1 in', width: 42),
            ),
            action('Edit ${words(key)}', () => f.open(key)),
          ]),
      ], gap: 2);
    }

    return (
      stack([
        group('Equipment'),
        for (final slot in [
          'helmet',
          'chestplate',
          'leggings',
          'boots',
          'mainHand',
          'offHand',
        ])
          gear(slot),
        rule(),
        if (f.get('loot') is String)
          rowItem('Linked loot', () => f.open('loot'))
        else
          f
              .child('loot')
              .references(
                'tables',
                'loot',
                title: 'Drop tables',
                single: 'loot table',
              ),
        hint('Assigned loot replaces this creature’s vanilla drops.'),
      ]),
      stack([
        heading('Creature'),
        f.options('type', 'Choose entity'),
        f.options('surface', 'LAND'),
        f.text('customName', title: 'Name tag'),
        f.toggle('customNameVisible'),
        group('Behavior'),
        for (final key in [
          'ai',
          'aware',
          'gravity',
          'removable',
          'glowing',
          'baby',
          'silent',
          'pickupItems',
          'invulnerable',
          'keepEntity',
        ])
          f.toggle(key, ['ai', 'aware', 'gravity', 'removable'].contains(key)),
      ]),
    );
  }

  (Widget, Widget) lootEditor(_Fields f) {
    final rows = f.get('loot', []);
    Widget item(int i) {
      final row = f.child('loot').child(i, prefix: 'Drop ${i + 1}');
      final id = row.get('type', '');
      return stack([
        Row(
          children: [
            if (widget.atlas.blocks.contains(normalizeBlock(id)))
              blockIcon(id, 34),
            Expanded(
              child: itemPicker('Item ${i + 1}', id, (s) => row.set('type', s)),
            ),
            tool('Edit drop ${i + 1}', row.open, icon: ArcaneIcon.pencil),
            tool(
              'Remove drop ${i + 1}',
              () => f.removeAt('loot', i),
              icon: ArcaneIcon.x,
            ),
          ],
        ),
        bar([
          for (final (key, title) in [
            ('minAmount', 'Min'),
            ('maxAmount', 'Max'),
            ('rarity', '1 in'),
          ])
            SizedBox(
              width: 150,
              child: row.numeric(key, 1, title: title, width: 42),
            ),
        ]),
        rule(),
      ], gap: 4);
    }

    return (
      stack([
        bar([
          action(
            'Add item',
            () => pickValue(
              'Choose a drop',
              '',
              [
                for (final v in widget.schemas.registryValues({
                  'x-registry': 'item',
                }))
                  _Option(v),
              ],
              (s) => f.append('loot', {
                'type': s,
                'rarity': 1,
                'minAmount': 1,
                'maxAmount': 1,
              }),
            ),
            primary: true,
          ),
          action(
            'Add supplies',
            () => f.update((d) {
              final list = d.putIfAbsent('loot', () => <dynamic>[]);
              for (final id in ['bread', 'torch', 'iron_ingot']) {
                list.add({
                  'type': 'minecraft:$id',
                  'rarity': 1,
                  'minAmount': 1,
                  'maxAmount': 4,
                });
              }
            }),
          ),
        ]),
        hint(
          'Each attempt picks an entry and rolls its rarity. Use the pencil for enchantments and item details.',
        ),
        if (rows is List)
          for (final (i, row) in rows.indexed)
            if (row is Json) item(i) else rowItem('$row', () => f.open('loot')),
        for (final issue in populationErrors('loot', f.doc))
          Text(issue, color: TextColor.error),
      ]),
      stack([
        heading('Table rolls'),
        f.text('name'),
        f.numeric('rarity', 1, title: 'Table rarity'),
        f.numeric('minPicked', 1, title: 'Minimum picks'),
        f.numeric('maxPicked', 5, title: 'Maximum picks'),
        f.numeric('maxTries', 10, title: 'Attempts'),
        hint(
          'Failed rarity rolls use attempts. Leave more attempts than picks.',
        ),
      ]),
    );
  }

  (Widget, Widget) markerEditor(_Fields f) {
    void bind() {
      final entries = <String, ({String owner, int i})>{};
      for (final type in ['biomes', 'regions']) {
        for (final path in index.targets(type)) {
          try {
            final objects = pack.read(path)['objects'];
            if (objects is List) {
              for (final (i, value) in objects.indexed) {
                if (value is Json) {
                  entries['$path   #${i + 1}   ${summary(value["place"])}'] = (
                    owner: path,
                    i: i,
                  );
                }
              }
            }
          } on FormatException {
            continue;
          }
        }
      }
      if (entries.isEmpty) {
        setState(
          () => message = 'Add an object placement to a biome or region first.',
        );
        return;
      }
      final marker = loadKey(path);
      pickValue(
        'Object placement',
        '',
        [for (final key in entries.keys) _Option(key)],
        (s) {
          final dest = entries[s]!;
          final placement = pack.read(dest.owner)['objects'][dest.i];
          final models = placement['place'];
          final materials = <String, int>{};
          final previews = <String, Uint8List>{};
          if (models is List) {
            for (final model in models.whereType<String>()) {
              final file = targetPath('objects', model);
              if (file == null || !file.endsWith('.iob')) continue;
              final bytes = pack.files[file];
              if (bytes == null) continue;
              try {
                for (final entry
                    in objectUI.fixed(bytes).model.materials.entries) {
                  final id = entry.key.split('[').first;
                  if (!isAir(id)) {
                    materials[id] = (materials[id] ?? 0) + entry.value;
                  }
                }
                if (previews.length < 4) {
                  previews[file] = objectUI.icon(bytes, widget.atlas);
                }
              } on FormatException {
                continue;
              }
            }
          }
          void tag(Json block) {
            try {
              final next = pack.tagPlacement(dest.owner, dest.i, marker, block);
              closePanel();
              change(() => history!.edit(next));
            } catch (e) {
              setState(() => message = e.toString());
            }
          }

          if (materials.isEmpty) {
            pickMaterialBlock(null, tag);
            return;
          }
          final rows = materials.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          panel(
            'Blocks in this placement',
            (w, h) => scroll(
              stack([
                label(s, wrap: true, bold: true),
                bar([
                  for (final e in previews.entries)
                    Image.memory(e.value, width: 110, height: 110, alt: e.key),
                ]),
                hint(
                  'Select a block from the fixed models. Counts include all matching blocks before placement.',
                ),
                ListView.builder(
                  itemCount: rows.length,
                  itemExtent: 42,
                  height: math.min(294, 42.0 * rows.length),
                  itemBuilder: (_, i) {
                    final e = rows[i];
                    return rowItem(
                      'Mark ${e.key}',
                      () => tag({'block': e.key}),
                      text: e.key,
                      leading: blockIcon(e.key, 38),
                      height: 40,
                      trailing: hint('${e.value}'),
                    );
                  },
                ),
                bar([
                  action(
                    'Browse other blocks',
                    () => pickMaterialBlock(null, tag),
                  ),
                  action('Cancel', closePanel),
                ]),
              ]),
              h,
            ),
          );
        },
      );
    }

    return (
      stack([
        f.references('spawners', 'spawners', single: 'spawner'),
        bar([action('Tag placement block', bind, primary: true)]),
        hint(
          'Choose an object placement and a block type to tag. Each placement receives at most one matching marker for this entry.',
        ),
      ]),
      stack([
        heading('Marker'),
        f.toggle('emptyAbove', true),
        f.toggle('removeOnChange', true),
        f.number('exhaustionChance', 0, min: 0, max: 1),
        hint(
          'Zero keeps the marker after firing. One removes it on the first use.',
        ),
      ]),
    );
  }
}
