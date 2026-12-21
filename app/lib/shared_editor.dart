part of 'studio.dart';

extension _SharedEditor on _Studio {
  Widget blockDesigner(double w, double h, Json doc) {
    final f = _Fields(this, doc);
    final raw = f.get('block', 'minecraft:air').toString();
    final values = blockStates(raw, doc['data']);
    final model = appearance(raw, values);
    final options = widget.schemas.states(model.id, widget.atlas);
    final links = index.usedBy[path] ?? [];
    final related = 'blocks/${raw.split("[").first}.json';
    final fallback = f.get('backup');
    void editBackup() => pickMaterialBlock(
      fallback is Json ? fallback : null,
      (d) => f.set('backup', d),
    );
    return splitView(
      w,
      h,
      inset(
        stack([
          bar([
            heading(loadKey(path)),
            action(
              'Edit block and states',
              () => pickMaterialBlock(
                doc,
                (d) => f.update((current) {
                  current.remove('data');
                  current.addAll(d);
                }),
              ),
              primary: true,
            ),
          ]),
          Center(child: blockIcon(raw, math.min(232, w * .53), values)),
          label(blockWithState(doc), mono: true, wrap: true),
          if (related != path && pack.files.containsKey(related))
            rowItem(
              'Open $related',
              () => openResource(related, section: 'Design'),
              leading: fileIcon(related),
            ),
          if (model.cyclic)
            const Text(
              'Circular reference. Choose a different base block.',
              color: TextColor.error,
            )
          else if (pack.files.containsKey(related))
            label('Resolved block   ${model.key}', wrap: true, muted: true),
          group('Block states'),
          if (options.isEmpty && values.isEmpty)
            hint('No states in the bundled block catalog.'),
          for (final name in {...options.keys, ...values.keys})
            enumRow(
              'State $name',
              values[name] ?? 'Default',
              {'Default', ...?options[name], ?values[name]},
              (s) {
                f.update((data) {
                  final props = <String, dynamic>{
                    ...inlineStates(raw),
                    if (data['data'] is Json) ...data['data'],
                  };
                  if (s == 'Default') {
                    props.remove(name);
                  } else {
                    props[name] = s;
                  }
                  data['block'] = raw.split('[').first;
                  if (props.isEmpty) {
                    data.remove('data');
                  } else {
                    data['data'] = props;
                  }
                });
              },
              title: words(name),
            ),
          rule(),
          group('Used by   ·   ${links.length}'),
          if (links.isEmpty)
            hint(
              'Choose this key from the block browser to use it in a material.',
            ),
          for (final link in links.take(12))
            rowItem(
              '${link.from}   /   ${link.trail.join(" › ")}',
              () => openResource(
                link.from,
                trail: link.trail.take(link.trail.length - 1).toList(),
              ),
              leading: fileIcon(link.from),
            ),
          if (links.length > 12)
            action(
              'All references',
              () => openResource(path, section: 'References'),
            ),
        ]),
      ),
      stack([
        heading('Reusable block'),
        f.block('block', 'minecraft:air', data: true),
        f.numeric('weight', 1),
        f.toggle('debug'),
        group('Backup'),
        if (fallback is Json) ...[
          f
              .child('backup', prefix: 'Backup')
              .block('block', 'minecraft:air', data: true),
          action('Clear backup', () => f.set('backup', null)),
        ] else if (fallback != null)
          rowItem('Open linked backup', () => f.open('backup'))
        else
          action('Choose backup', editBackup),
        hint('Iris tries this block if it cannot create the primary block.'),
        if (doc['tileData'] is Json)
          action('Tile data', () => f.open('tileData'))
        else
          action('Add tile data', () => f.set('tileData', <String, dynamic>{})),
        bar([
          action('Save as template', () => saveTemplate(path)),
          action('New block', () => newResource(type: 'blocks')),
        ]),
      ]),
      id: 'block-$path',
    );
  }

  Widget modDesigner(double w, double h, Json doc) {
    final f = _Fields(this, doc);
    Widget entry(String field, int i, String title) => Row(
      children: [
        Expanded(
          child: rowItem(
            'Review $field ${i + 1}',
            () => f.child(field).open(i),
            text: title,
            trailing: ArcaneIcon.pencil(size: IconSize.xs),
          ),
        ),
        tool(
          'Remove $field ${i + 1}',
          () => f.removeAt(field, i),
          icon: ArcaneIcon.x,
        ),
      ],
    );

    Widget blockRule(int i, dynamic value) {
      final prefix = 'Block rule ${i + 1}';
      final rule = f.child('blockReplacers').child(i, prefix: prefix);
      return stack([
        entry('blockReplacers', i, value is Json ? prefix : '$value'),
        if (value is Json) ...[
          rule.blocks(key: 'find', title: 'Match blocks', required: true),
          if (value['replace'] is String)
            rowItem(
              'Replacement palette',
              () => rule.open('replace'),
              text: value['replace'],
            )
          else
            rule
                .child('replace')
                .blocks(title: 'Replacement palette', required: true),
          rule.toggle('exact', false, 'Match block states exactly'),
          rule.numeric('chance', 1),
        ],
      ]);
    }

    void inject(String target) {
      final choices = index.targets('objects').toList();
      if (choices.isEmpty) {
        setState(
          () => message =
              'Import a fixed object or create a procedural object first.',
        );
        return;
      }
      selectAsset('Choose a $target', index.targets('${target}s'), '', (file) {
        selectAsset('Choose an object', choices, '', (object) {
          f.append('${target}ObjectPlacementInjectors', {
            // Both Iris injector classes serialize the owner under "biome".
            'biome': loadKey(file),
            'place': [
              {
                'place': [referenceKey('objects', object)],
                'chance': .1,
                'density': 1,
              },
            ],
          });
        });
      });
    }

    Widget placements(String target) {
      final field = '${target}ObjectPlacementInjectors';
      final rows = doc[field];
      Widget placement(int i, int j) {
        final rule = f
            .child(field)
            .child(i)
            .child('place')
            .child(j, prefix: '${words(target)} ${i + 1} placement ${j + 1}');
        if (rule.object is! Json) {
          return rowItem('${rule.object}', () => rule.open());
        }
        return stack([
          rule.references('place', 'objects', title: 'Objects'),
          rule.numeric('chance', .1),
          rule.numeric('density', 1),
          action('Placement settings ${i + 1}.${j + 1}', () => rule.open()),
        ]);
      }

      return stack([
        if (rows is List)
          for (final (i, row) in rows.indexed) ...[
            entry(
              field,
              i,
              row is Json ? '${words(target)}   /   ${row["biome"]}' : '$row',
            ),
            if (row is Json) ...[
              f
                  .child(field)
                  .child(i, prefix: '${words(target)} injector ${i + 1}')
                  .reference(
                    'biome',
                    '${target}s',
                    title: words(target),
                    optional: false,
                  ),
              if (row['place'] is List)
                for (int j = 0; j < row['place'].length; j++) placement(i, j),
            ],
          ],
      ]);
    }

    Widget rules(String field, String type) {
      final rows = doc[field];
      final section = f.child(field);
      void add() {
        final choices = type == 'style'
            ? noiseAtlas.names
            : [
                for (final file in index.targets(type))
                  referenceKey(type, file),
              ];
        if (choices.length < 2) {
          setState(
            () =>
                message = 'Create two $type resources to set up a replacement.',
          );
          return;
        }
        pickValue('Find $type', '', [for (final id in choices) _Option(id)], (
          first,
        ) {
          pickValue(
            'Replace with',
            '',
            [
              for (final id in choices)
                if (id != first) _Option(id),
            ],
            (last) {
              f.append(
                field,
                type == 'style'
                    ? {
                        'find': first,
                        'replace': {'style': last},
                        'replaceTypeOnly': true,
                      }
                    : {
                        'find': [first],
                        'replace': last,
                      },
              );
            },
          );
        });
      }

      return stack([
        Row(
          children: [
            Expanded(child: group(words(field))),
            tool('Add $field', add, icon: ArcaneIcon.plus),
          ],
        ),
        if (rows is List)
          for (final (i, row) in rows.indexed)
            if (row is Json) ...[
              entry(
                field,
                i,
                '${summary(row["find"])}  →  ${summary(row["replace"])}',
              ),
              if (type == 'style')
                section
                    .child(i, prefix: 'Style ${i + 1}')
                    .toggle('replaceTypeOnly')
              else
                section
                    .child(i, prefix: '$field ${i + 1}')
                    .reference(
                      'replace',
                      type,
                      title: 'Replacement',
                      optional: false,
                    ),
            ] else
              rowItem('$row', () => section.open(i)),
      ], gap: 2);
    }

    return splitView(
      w,
      h,
      inset(
        stack([
          heading('Replacement rules'),
          hint(
            'Each rule belongs to this mod resource. The original resource files stay unchanged.',
          ),
          for (final (field, type) in [
            ('biomeReplacers', 'biomes'),
            ('regionReplacers', 'regions'),
            ('objectReplacers', 'objects'),
            ('styleReplacers', 'style'),
          ])
            rules(field, type),
          group('Block replacements'),
          bar([
            action(
              'Replace blocks',
              () => pickMaterialBlock(null, (find) {
                pickMaterialBlock(
                  null,
                  (replace) => f.append('blockReplacers', {
                    'find': [find],
                    'replace': {
                      'palette': [replace],
                    },
                    'exact': find.containsKey('data'),
                    'chance': 1,
                  }),
                );
              }),
            ),
          ]),
          if (doc['blockReplacers'] is List)
            for (final (i, row) in (doc['blockReplacers'] as List).indexed)
              blockRule(i, row),
          group('Injections'),
          bar([
            action(
              'Inject biome',
              () => selectAsset(
                'Choose a region',
                index.targets('regions'),
                '',
                (region) {
                  selectAsset('Choose a biome', index.targets('biomes'), '', (
                    biome,
                  ) {
                    f.append('biomeInjectors', {
                      'region': loadKey(region),
                      'inject': [loadKey(biome)],
                    });
                  });
                },
              ),
            ),
            for (final target in ['biome', 'region'])
              action('Place object in $target', () => inject(target)),
          ]),
          if (doc['biomeInjectors'] is List)
            for (final (i, row) in (doc['biomeInjectors'] as List).indexed)
              entry(
                'biomeInjectors',
                i,
                row is Json
                    ? '${row["region"]}   ←   ${summary(row["inject"])}'
                    : '$row',
              ),
          placements('biome'),
          placements('region'),
          bar([
            action('All mod settings', () => openResource(path)),
            action('Save as template', () => saveTemplate(path)),
          ]),
        ], gap: 7),
      ),
      stack([
        heading('Pack modification'),
        f.text('name'),
        f.reference('forDimension', 'dimensions', title: 'Dimension'),
        f.numeric('overrideFluidHeight', -1, title: 'Sea level'),
        hint(
          'Leave the dimension empty to allow any target. Use −1 to keep the original fluid height.',
        ),
        for (final (field, type) in [
          ('injectRegions', 'regions'),
          ('removeBiomes', 'biomes'),
          ('removeRegions', 'regions'),
          ('removeObjects', 'objects'),
        ])
          f.references(field, type, single: type),
      ]),
      id: 'mod-$path',
    );
  }
}
