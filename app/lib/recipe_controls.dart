part of 'studio.dart';

extension _RecipeControls on _Studio {
  Widget enumRow(
    String name,
    String value,
    Iterable<String> choices,
    void Function(String) update, {
    String? title,
  }) => choiceButton(
    name,
    value,
    () => pickValue(words(name), value, [
      for (final s in choices) _Option(s),
    ], update),
    title: title,
  );

  Widget choiceButton(
    String name,
    String value,
    void Function() open, {
    String? title,
  }) => rowItem(
    'Choose $name',
    open,
    text: title ?? words(name),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 152),
          child: label(value, size: 12, color: paint.link),
        ),
        ArcaneIcon.chevronDown(size: IconSize.xs),
      ],
    ),
  );

  Widget partInspector(Recipe recipe, RecipePart part) {
    final data = part.data, shape = part.shape;
    void edit(
      String name,
      dynamic value, {
      String group = 'shape',
    }) => partEdit(part, (current) {
      final target = switch (group) {
        'part' => current.data,
        'offset' =>
          current.data.putIfAbsent('offset', () => <String, dynamic>{}) as Json,
        'along' =>
          current.shape.putIfAbsent('along', () => <String, dynamic>{}) as Json,
        _ => current.shape,
      };
      if (value == null) {
        target.remove(name);
      } else {
        target[name] = value;
      }
    });
    Widget valueField(
      String key,
      num fallback, {
      String group = 'shape',
      String? title,
    }) {
      final owner = switch (group) {
        'part' => data,
        'offset' => data['offset'],
        _ => shape,
      };
      final value = owner is Map ? owner[key] ?? fallback : fallback;
      final name = group == 'offset' ? 'offset $key' : key;
      final mode = _curveKind(value);
      void write(dynamic v) => edit(key, v, group: group);
      void curve() => curveEditor(name, value, write);
      final formatted = mode == 'Keyframes' || mode == 'Curve';
      return stack([
        Row(
          spacing: 3,
          children: [
            Expanded(
              child: mode == 'Constant'
                  ? inspectorField(
                      name,
                      value,
                      write,
                      title: title ?? name,
                      decimal: true,
                      width: 76,
                    )
                  : rowItem(
                      'Edit $name',
                      curve,
                      text: title ?? name,
                      trailing: label(
                        formatted ? mode : summary(value),
                        size: 12,
                        color: paint.link,
                      ),
                    ),
            ),
            tool('Curve $name', curve, icon: ArcaneIcon.pencil, padding: 4),
            if (owner is Map && owner.containsKey(key))
              tool(
                'Reset $name',
                () => write(null),
                icon: ArcaneIcon.x,
                padding: 3,
              ),
          ],
        ),
        if (formatted)
          _Press(
            'Edit $name graph',
            curve,
            fill: true,
            height: 78,
            padding: 1,
            child: Image.memory(
              _CurveGraph(value, dark).png,
              alt: '$name graph',
              height: 74,
              fillWidth: true,
            ),
          ),
      ], gap: 1);
    }

    final options = shape['along'];
    return stack([
      Row(
        children: [
          Expanded(child: heading(part.title)),
          tool('Part settings', () => jump(part.trail)),
        ],
      ),
      enumRow(
        'role',
        data['role'] ?? 'Inherit',
        ['Inherit', ...recipe.roles],
        (name) => edit('role', name == 'Inherit' ? null : name, group: 'part'),
      ),
      enumRow('mode', data['mode'] ?? 'ADD', [
        'ADD',
        'FILL',
        'CARVE',
      ], (v) => edit('mode', v, group: 'part')),
      inspectorField(
        'density',
        data['density'] ?? 1,
        (v) => edit('density', v, group: 'part'),
        decimal: true,
        min: 0,
        max: 1,
      ),
      group('Attachment'),
      if (!part.isCopy) valueField('at', 1, group: 'part', title: 'Along'),
      for (final key in ['x', 'y', 'z']) valueField(key, 0, group: 'offset'),
      group(part.kind),
      if (part.kind == 'stem') ...[
        valueField('length', 8),
        valueField('radius', .5),
        valueField('taper', 1),
        valueField('lean', 0),
        valueField('bend', 0),
        valueField('droop', 0),
        valueField('sway', 0),
        valueField('pitch', 90),
        valueField('azimuth', 0),
        valueField('facing', 0),
        valueField('leanCurve', 1),
        valueField('bendCurve', 1),
        valueField('wave', 0),
        valueField('wavePeriods', 1),
        valueField('helixRadius', 0),
        valueField('helixTurns', 1),
        inspectorField(
          'lengthScale',
          shape['lengthScale'] ?? 0,
          (v) => edit('lengthScale', v),
          decimal: true,
          min: 0,
        ),
      ],
      if (part.kind == 'blob') ...[
        valueField('radius', 2),
        valueField('height', recipeValue(shape['radius'], .5, fallback: 2)),
        valueField(
          'depth',
          recipeValue(shape['height'] ?? shape['radius'], .5, fallback: 2),
        ),
        valueField('profile', 1),
        valueField('shell', 0),
        for (final key in ['stretchX', 'stretchZ'])
          inspectorField(
            key,
            shape[key] ?? 1,
            (v) => edit(key, v),
            decimal: true,
            min: .01,
          ),
        _switch(
          label: 'Open shell',
          value: shape['open'] == true,
          onChanged: (v) => edit('open', v),
        ),
      ],
      if (part.kind == 'branches') ...[
        valueField('count', 4),
        valueField('chance', 1),
        if (shape.containsKey('chance'))
          hint('Chance overrides count. Reset chance to use count.'),
        for (final name in ['from', 'to'])
          inspectorField(
            'along $name',
            options is Map
                ? options[name] ?? (name == 'from' ? 0 : 1)
                : name == 'from'
                ? 0
                : 1,
            (v) => edit(name, v, group: 'along'),
            decimal: true,
            min: 0,
            max: 1,
          ),
        enumRow('azimuth', shape['azimuth'] ?? 'RANDOM', [
          'RANDOM',
          'GOLDEN',
          'ALTERNATE',
          'WHORL',
          'EVEN',
          'FAN',
        ], (v) => edit('azimuth', v)),
        valueField('azimuthOffset', 0),
        valueField('pitch', 0),
        if (shape['azimuth'] == 'WHORL')
          inspectorField(
            'whorl',
            shape['whorl'] ?? 4,
            (v) => edit('whorl', v),
            min: 1,
          ),
        if (shape['azimuth'] == 'FAN')
          inspectorField(
            'fan',
            shape['fan'] ?? 40,
            (v) => edit('fan', v),
            decimal: true,
          ),
        inspectorField(
          'depth',
          shape['depth'] ?? 1,
          (v) => edit('depth', v),
          min: 1,
          max: 6,
        ),
        _switch(
          label: 'Relative to parent',
          value: shape['relative'] == true,
          onChanged: (v) => edit('relative', v),
        ),
      ],
      if (part.kind == 'cluster') ...[
        valueField('count', 5),
        valueField('radius', 2),
        valueField('tilt', 0),
        enumRow('layout', shape['layout'] ?? 'RANDOM', [
          'RANDOM',
          'RING',
          'LINE',
          'GOLDEN',
        ], (v) => edit('layout', v)),
      ],
      if (['blob', 'stem'].contains(part.kind)) ...[
        enumRow('section', shape['section'] ?? 'ROUND', [
          'ROUND',
          'SQUARE',
          'DIAMOND',
          'HEX',
        ], (v) => edit('section', v)),
        for (final name in ['roughness', 'jitter'])
          inspectorField(
            name,
            shape[name] ?? 0,
            (v) => edit(name, v),
            decimal: true,
            min: 0,
            max: 1,
          ),
      ],
      bar([
        tool('All part settings', () => jump(part.trail)),
        tool('Edit parts', () => jump(['parts'])),
      ]),
    ], gap: 5);
  }

  void materialRole({String? old}) {
    var name = old ?? '';
    panel(
      old == null ? 'Add role' : 'Rename role',
      (w, h) => scroll(
        stack([
          TextInput(
            label: 'Material role',
            value: name,
            onChanged: (s) => setState(() => name = s.trim()),
          ),
          if (old != null)
            hint(
              'Update all parts, role assignments and decorations that use this name.',
            ),
          bar([
            action(
              old == null ? 'Create role' : 'Rename role',
              name.isEmpty || name == old
                  ? null
                  : () {
                      closePanel();
                      recipeEdit((r) {
                        if (old != null) {
                          r.renameRole(old, name);
                          return;
                        }
                        if (r.roles.contains(name)) {
                          throw StateError(
                            'This material role is already in use.',
                          );
                        }
                        (r.doc.putIfAbsent('materials', () => []) as List).add({
                          'role': name,
                          'block': 'minecraft:stone',
                        });
                      });
                    },
              primary: true,
            ),
          ]),
        ]),
        h,
      ),
    );
  }

  Widget recipeMaterials(Recipe recipe) {
    void blockFor(Json item, void Function(Json root, String name) apply) {
      pickMaterialBlock(
        item,
        (next) => mutate((root) => apply(root, blockWithState(next))),
      );
    }

    final decorations = recipe.doc['decorations'];
    return stack([
      bar([
        action('Add role', () => materialRole()),
        tool('Edit materials', () => jump(['materials'])),
      ]),
      for (final (i, m) in recipe.materials.indexed)
        if (m is Json) ...[
          rule(),
          Row(
            children: [
              Expanded(child: heading('${m["role"]}')),
              tool(
                'Rename role ${m["role"]}',
                () => materialRole(old: m['role']),
                icon: ArcaneIcon.pencil,
              ),
              tool(
                'Material ${i + 1} settings',
                () => jump(['materials', i]),
                icon: ArcaneIcon.ellipsis,
              ),
            ],
          ),
          rowItem(
            'Block for ${m["role"]}',
            () => blockFor(m, (d, b) => d['materials'][i]['block'] = b),
            leading: blockIcon(blockWithState(m), 40),
            height: 46,
            text: normalizeBlock(blockWithState(m)),
          ),
          if (m['palette'] != null)
            rowItem(
              'Role palette ${m["role"]}',
              () => jump(['materials', i, 'palette']),
              text: 'Palette · ${summary(m["palette"])}',
            ),
          bar([
            tool(
              'Add rule',
              () => blockFor(
                <String, dynamic>{'block': 'minecraft:moss_block'},
                (d, b) {
                  final rules = d['materials'][i].putIfAbsent(
                    'rules',
                    () => <dynamic>[],
                  ) as List;
                  rules.add({'block': b, 'chance': .5, 'face': 'UP'});
                },
              ),
            ),
            if (m['rules'] is List)
              tool('Edit rules', () => jump(['materials', i, 'rules'])),
          ]),
          if (m['rules'] is List)
            for (final (j, rule) in (m['rules'] as List).indexed)
              if (rule is Json) ...[
                rowItem(
                  'Rule $i.$j',
                  () => jump(['materials', i, 'rules', j]),
                  leading: blockIcon(blockWithState(rule), 28),
                  text: summary(rule),
                ),
                enumRow(
                  'face',
                  rule['face'] ?? 'ANY',
                  ['ANY', 'UP', 'DOWN', 'SIDE'],
                  (v) =>
                      mutate((d) => d['materials'][i]['rules'][j]['face'] = v),
                ),
                rowItem(
                  'Rule chance $i.$j',
                  () => curveEditor(
                    'chance',
                    rule['chance'] ?? 1,
                    (n) => mutate(
                      (d) => d['materials'][i]['rules'][j]['chance'] = n,
                    ),
                  ),
                  text: 'Chance',
                  trailing: label(summary(rule['chance'] ?? 1)),
                ),
              ],
        ],
      group('Decorations'),
      bar([
        action(
          'Add decoration',
          () => blockFor({'block': 'minecraft:vine'}, (root, b) {
            final list =
                root.putIfAbsent('decorations', () => <dynamic>[]) as List;
            list.add({
              'block': b,
              'at': 'BOTTOM',
              'chance': .2,
              'length': [1, 3],
            });
          }),
        ),
      ]),
      if (decorations is List)
        for (final (i, item) in decorations.indexed)
          if (item is Json) ...[
            rowItem(
              'Decoration ${i + 1}',
              () => jump(['decorations', i]),
              text: summary(item),
              leading: blockIcon(blockWithState(item), 28),
            ),
            enumRow('at', item['at'] ?? 'SIDE', [
              'ABOVE',
              'BELOW',
              'SIDE',
              'TOP',
              'BOTTOM',
              'TIPS',
              'GROUND',
            ], (v) => mutate((d) => d['decorations'][i]['at'] = v)),
            inspectorField(
              'Chance ${i + 1}',
              item['chance'] ?? .3,
              (v) => mutate((d) => d['decorations'][i]['chance'] = v),
              min: 0,
              max: 1,
              decimal: true,
            ),
          ],
    ], gap: 5);
  }

  Widget variationSettings(Recipe recipe) {
    final ui = designer;
    final doc = recipe.doc;
    final seed = doc['seed'] ?? 1337;
    return stack([
      heading('Variations'),
      inspectorField(
        'Variants',
        doc['variants'] ?? 6,
        (n) => mutate((d) => d['variants'] = n),
        min: 1,
        max: 64,
      ),
      inspectorField(
        'Recipe seed',
        seed,
        (n) => mutate((d) {
          d['seed'] = n;
          ui.previewSeed = null;
        }),
      ),
      inspectorField(
        'Preview seed',
        ui.previewSeed ?? seed,
        (n) => setState(() => ui.previewSeed = n),
      ),
      if (ui.previewSeed != null)
        bar([
          tool(
            'Use seed',
            () => mutate((d) {
              d['seed'] = ui.previewSeed;
              ui.previewSeed = null;
            }),
          ),
          tool('Reset preview', () => setState(() => ui.previewSeed = null)),
        ]),
      group('Mutation locks'),
      hint(
        'Lock the parameters to keep. Mutation changes the other values by up to 20% and preserves the material roles.',
      ),
      bar([
        for (final key in Recipe.mutableKeys)
          tool(
            key,
            () => setState(() {
              if (!ui.locked.remove(key)) ui.locked.add(key);
            }),
            active: ui.locked.contains(key),
          ),
      ], gap: 3),
      bar([
        action(
          'Mutate',
          () => recipeEdit(
            (r) => r.vary(math.Random().nextInt(2147483647), ui.locked),
          ),
          primary: true,
        ),
        tool('Unlock all', () => setState(ui.locked.clear)),
      ]),
      rule(),
      _switch(
        label: 'Leaf decay',
        value: doc['leafDecay'] != false,
        onChanged: (v) => mutate((d) => d['leafDecay'] = v),
      ),
      _switch(
        label: 'Waterlogged',
        value: doc['waterlogged'] == true,
        onChanged: (v) => mutate((d) => d['waterlogged'] = v),
      ),
      inspectorField(
        'Root extension',
        doc['rootExtension'] ?? 4,
        (n) => mutate((d) => d['rootExtension'] = n),
        min: 0,
        max: 16,
      ),
      inspectorField(
        'Sink',
        doc['sink'] ?? 0,
        (n) => mutate((d) => d['sink'] = n),
        min: 0,
        max: 1,
        decimal: true,
      ),
      for (final key in ['rootRole', 'canopyRole'])
        enumRow(
          key,
          doc[key] ?? 'Default',
          ['Default', ...recipe.roles],
          (v) => mutate((d) {
            if (v == 'Default') {
              d.remove(key);
            } else {
              d[key] = v;
            }
          }),
        ),
    ], gap: 7);
  }
}
