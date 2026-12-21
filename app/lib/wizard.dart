part of 'studio.dart';

const _steps = [
  'Project',
  'Foundation',
  'World settings',
  'Geography',
  'Regions',
  'Biomes',
  'Materials',
  'Water',
  'Underground',
  'Vegetation',
  'Structures',
  'Review',
];

extension _Wizard on _Studio {
  Widget number(
    String label,
    num value,
    void Function(num) change, {
    bool decimal = false,
    num? min,
    num? max,
  }) => SizedBox(
    width: 174,
    child: TextInput(
      key: ValueKey(label),
      label: label,
      value: numbers[label] ?? '$value',
      error: invalid.contains(label) ? 'Check this number' : null,
      onChanged: (text) {
        final n = decimal ? double.tryParse(text) : int.tryParse(text);
        setState(() {
          numbers[label] = text;
          if (n == null ||
              !n.isFinite ||
              n < (min ?? -double.infinity) ||
              n > (max ?? double.infinity)) {
            invalid.add(label);
          } else {
            invalid.remove(label);
            change(n);
          }
        });
      },
    ),
  );
  Widget material(
    String label,
    String value,
    void Function(String) change, {
    Map<String, String>? data,
  }) {
    return bar([
      Image.memory(
        widget.atlas.icon(value, data ?? {}),
        alt: value,
        width: 46,
        height: 46,
      ),
      action(
        '$label · ${value.replaceAll('_', ' ')}',
        () => browse(
          (next) => setState(() {
            change(next);
            if (data != null) {
              data
                ..clear()
                ..addAll(state);
            }
          }),
          value,
          data,
        ),
      ),
    ]);
  }

  Widget wizard(double width, double height) {
    final d = draft!;
    final errors = [...d.errors, for (final field in invalid) 'Check $field'];
    final ready = errors.isEmpty;
    final review = step == _steps.length - 1;
    final preview = stack([
      Image.memory(
        landscape.diagram(d),
        alt: 'Illustrative surface and geology',
        height: 236,
        fillWidth: true,
      ),
      heading(d.name.isEmpty ? d.base.title : d.name),
      hint(
        'Terrain sketch · ${d.surface.replaceAll('_', ' ')} over ${d.rock.replaceAll('_', ' ')}',
      ),
      hint('Y ${d.floor} to ${d.ceiling - 1}   /   Sea Y ${d.sea}'),
      hint(
        '${d.regions.length + 1} regions   /   ${d.biomes.length + 1} biomes',
      ),
      if (step == 0)
        hint(
          'packs/${d.key.isEmpty ? "…" : d.key}/dimensions/${d.key.isEmpty ? "…" : d.key}.json',
        ),
    ]);
    final fields = stack([
      heading('${step + 1}   ${_steps[step]}'),
      ...switch (step) {
        0 => [
          TextInput(
            label: 'Dimension name',
            value: d.name,
            placeholder: 'River Valley',
            onChanged: (v) => setState(() {
              if (d.key.isEmpty || d.key == slug(d.name)) d.key = slug(v);
              d.name = v;
            }),
          ),
          TextInput(
            label: 'Identifier',
            value: d.key,
            onChanged: (v) => setState(() => d.key = v),
          ),
          TextInput(
            label: 'Author',
            value: d.author,
            onChanged: (v) => d.author = v,
          ),
          TextInput(
            label: 'Description',
            value: d.description,
            onChanged: (v) => d.description = v,
          ),
        ],
        1 => [
          hint('Choose a starting surface and elevation range.'),
          bar([
            for (final t in Foundation.values)
              action(
                t.title,
                () => setState(() {
                  d.preset(t);
                  for (final key in ['Low offset', 'High offset']) {
                    numbers.remove(key);
                    invalid.remove(key);
                  }
                }),
                primary: d.base == t,
              ),
          ]),
          action(
            'Use an existing ZIP',
            () => run(() async {
              final input = await host.open();
              if (input != null) load(input);
            }),
          ),
        ],
        2 => [
          hint(
            'Use multiples of 16 for build limits. The ceiling is exclusive.',
          ),
          bar([
            number('Floor', d.floor, (v) => d.floor = v.toInt()),
            number('Ceiling', d.ceiling, (v) => d.ceiling = v.toInt()),
            number('Sea level', d.sea, (v) => d.sea = v.toInt()),
          ]),
          bar([
            for (final env in ['NORMAL', 'NETHER', 'THE_END'])
              action(
                env,
                () => setState(() => d.environment = env),
                primary: d.environment == env,
              ),
          ]),
        ],
        3 => [
          hint(
            'Set terrain offsets in blocks above sea level. Negative values put land underwater.',
          ),
          bar([
            number('Low offset', d.low, (v) => d.low = v.toInt()),
            number('High offset', d.high, (v) => d.high = v.toInt()),
            number(
              'Terrain scale',
              d.scale,
              (v) => d.scale = v.toDouble(),
              decimal: true,
              min: .01,
            ),
            number('Generator seed', d.seed, (v) => d.seed = v.toInt()),
          ]),
        ],
        4 => [
          hint(
            'Starter draws from all land biomes. Each extra region favors a single biome.',
          ),
          TextInput(
            label: 'Region identifier',
            value: region,
            onChanged: (v) => setState(() => region = v),
          ),
          bar([
            action(
              'Add region',
              identifier.hasMatch(region) &&
                      region != 'starter' &&
                      !d.regions.contains(region)
                  ? () => setState(() {
                      d.regions.add(region);
                      region = '';
                    })
                  : null,
            ),
            for (final key in d.regions)
              action(
                'Remove $key',
                () => setState(() => d.regions.remove(key)),
              ),
          ]),
          number(
            'Rainfall',
            d.rainfall,
            (v) => d.rainfall = v.toDouble(),
            decimal: true,
            min: 0,
          ),
          hint('Rainfall applies when rivers and lakes are enabled.'),
        ],
        5 => [
          TextInput(
            label: 'Biome identifier',
            value: biome,
            onChanged: (v) => setState(() => biome = v),
          ),
          bar([
            for (final type in Foundation.values)
              action(
                type.title,
                () => setState(() => biomePreset = type),
                primary: type == biomePreset,
              ),
          ]),
          bar([
            action(
              'Add biome',
              identifier.hasMatch(biome) &&
                      biome != 'starter' &&
                      !d.biomes.containsKey(biome)
                  ? () => setState(() {
                      d.biomes[biome] = biomePreset;
                      biome = '';
                    })
                  : null,
            ),
            for (final key in d.biomes.keys)
              action('Remove $key', () => setState(() => d.biomes.remove(key))),
          ]),
        ],
        6 => [
          material(
            'Starter surface',
            d.surface,
            (v) => d.surface = v,
            data: d.surfaceState,
          ),
          material('Base rock', d.rock, (v) => d.rock = v, data: d.rockState),
        ],
        7 => [
          Checkbox(
            label: 'Rivers, ponds and lakes',
            value: d.rivers,
            onChanged: (v) => setState(() => d.rivers = v),
          ),
          number(
            'Density (0–1)',
            d.waterDensity,
            (v) => d.waterDensity = v.toDouble(),
            decimal: true,
            min: 0,
            max: 1,
          ),
          hint('Iris follows the terrain to route streams and fill hollows.'),
        ],
        8 => [
          Checkbox(
            label: 'Caverns with stone pillars',
            value: d.caves,
            onChanged: (v) => setState(() => d.caves = v),
          ),
          hint(
            'Chambers form between Y −48 and 30. Open caves/halls after creation to adjust the depth and pillar spacing.',
          ),
        ],
        9 => [
          Checkbox(
            label: 'Procedural trees',
            value: d.trees,
            onChanged: (v) => setState(() => d.trees = v),
          ),
          bar([
            number(
              'Trunk height',
              d.treeHeight,
              (v) => d.treeHeight = v.toInt(),
              min: 2,
              max: 128,
            ),
            number(
              'Branches',
              d.branches,
              (v) => d.branches = v.toInt(),
              min: 1,
              max: 64,
            ),
          ]),
          material('Trunk', d.trunk, (v) => d.trunk = v),
          material('Canopy', d.foliage, (v) => d.foliage = v),
          Checkbox(
            label: 'Poppies',
            value: d.flowers,
            onChanged: (v) => setState(() => d.flowers = v),
          ),
        ],
        10 => [
          action(
            d.model == null
                ? 'Import a fixed model (.iob)'
                : 'Replace landmark.iob',
            () => run(() async {
              final bytes = await host.pick('iob');
              if (bytes != null) {
                objectUI.fixed(bytes);
                d.model = bytes;
              }
            }),
          ),
          if (d.model != null) ...[
            Image.memory(
              objectUI.icon(d.model!, widget.atlas),
              alt: 'Imported object',
              height: 122,
            ),
            hint(
              '${objectUI.fixed(d.model!).model.voxels.length} visible blocks',
            ),
            action('Remove model', () => setState(() => d.model = null)),
            Checkbox(
              label: 'Build a jigsaw structure',
              value: d.jigsaw,
              onChanged: (v) => setState(() => d.jigsaw = v),
            ),
            if (d.jigsaw)
              number(
                'Spacing in chunks',
                d.spacing,
                (v) => d.spacing = v.toInt(),
                min: 9,
              )
            else
              hint('The model has a 3% placement chance per chunk.'),
          ],
          Checkbox(
            label: 'Night spawner with zombie drops',
            value: d.spawns,
            onChanged: (v) => setState(() => d.spawns = v),
          ),
        ],
        _ => [
          if (ready) ...[
            hint('These files will be created in a local draft.'),
            for (final file in d.build().files.keys)
              Text(file, family: FontFamily.mono, size: FontSize.sm),
          ],
        ],
      },
      if (review || step == 2 || step == 3)
        for (final error in errors) Text(error, color: TextColor.warning),
      bar([
        if (step > 0) action('Back', () => setState(() => step--)),
        if (!review)
          action('Next', () => setState(() => step++), primary: true),
        if (!review)
          action('Review', () => setState(() => step = 11), quiet: true)
        else
          action(
            'Create project',
            ready ? () => setState(() => load(d.build())) : null,
            primary: true,
          ),
      ]),
    ]);
    final wide = width >= 800;
    final steps = stack([
      group('Dimension'),
      for (final (i, name) in _steps.indexed)
        rowItem(
          name,
          () => setState(() => step = i),
          leading: keycap('${i + 1}'),
          active: i == step,
        ),
      rule(),
      rowItem(
        'Cancel',
        () => setState(() => draft = null),
        leading: ArcaneIcon.x(size: IconSize.sm),
      ),
    ], gap: 2);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (wide)
          SizedBox(
            width: 232,
            height: height,
            child: inset(island(scroll(steps, height - 20)), x: 6, y: 6),
          ),
        Expanded(
          child: scroll(
            inset(
              stack([
                if (!wide)
                  bar([
                    tool('Cancel', () => setState(() => draft = null)),
                    for (final (i, name) in _steps.indexed)
                      tool(
                        name,
                        () => setState(() => step = i),
                        active: i == step,
                      ),
                  ]),
                if (width >= 1020)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 22,
                    children: [
                      Expanded(child: fields),
                      SizedBox(
                        width: math.min(408, width * .30),
                        child: island(inset(preview, x: 14, y: 12)),
                      ),
                    ],
                  )
                else ...[
                  fields,
                  preview,
                ],
              ]),
              x: 18,
              y: 14,
            ),
            height,
            id: 'step-$step',
          ),
        ),
      ],
    );
  }

  String slug(String text) =>
      text.toLowerCase().trim().replaceAll(RegExp('[^a-z0-9_]+'), '-');
}
