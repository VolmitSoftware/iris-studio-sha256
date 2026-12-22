part of 'studio.dart';

class _GeographyState {
  Object? key;
  Uint8List? image;
  WorldMap? map;
  int fit = 0;
  _FieldArea area=(x:0,z:0,span:3072.0);
  String layer = 'BIOME_LAND';
  String error = '';
  void update(Pack pack, String file, int seed) {
    final next = (pack, file, layer, seed, area);
    if (key == next) return;
    key = next;
    image = null;
    map = null;
    error = '';
    try {
      if (!file.startsWith('biomes/')) {
        final region = file.startsWith('regions/');
        final source = region || file == pack.dimension
            ? pack
            : Pack(loadKey(file), pack.files);
        map = sketch(
          source,
          MapRequest(
            region ? layer : 'REGION',
            region: region ? loadKey(file) : null,
            size: 512,
            x:area.x,z:area.z,scale:area.span/512,
            water: false,
          ),
          seed,
        );
        image = map!.image;
      }
    } catch (e) {
      error = 'Could not draw the sketch. $e';
    }
  }
}

extension _GeographyEditor on _Studio {
  void geographyFile(String file) {
    if (tab == 'Tool' && view == 'Geography' && toolFiles.contains(file)) {
      selectToolFile(file);
    } else {
      openResource(file, section: 'Design');
    }
  }

  void createRegion(String file) {
    String name = '', key = '', weather = 'Temperate';
    String biome = pack.firstLandBiome(file) ?? '';
    void show() => panel(
      'Create region',
      (w, h) => scroll(
        stack([
          TextInput(
            label: 'Region name',
            value: name,
            onChanged: (s) => setState(() => name = s),
          ),
          TextInput(
            label: 'Region key',
            value: key,
            onChanged: (s) => setState(() => key = s),
          ),
          enumRow(
            'First land biome',
            biome,
            index.targets('biomes').map(loadKey),
            (s) {
              biome = s;
              show();
            },
          ),
          group('Rainfall and ponds'),
          bar([
            for (final s in climates.keys)
              tool(s, () => setState(() => weather = s), active: weather == s),
          ]),
          hint(
            'This adds the region to $file. The starting biome stays shared with any other regions that use it.',
          ),
          if (pack.files.containsKey('regions/$key.json'))
            hint('This region key is already taken.'),
          bar([
            action(
              'Add region',
              identifier.hasMatch(key) &&
                      name.trim().length >= 2 &&
                      biome.isNotEmpty &&
                      !pack.files.containsKey('regions/$key.json')
                  ? () {
                      try {
                        final next = pack.addRegion(
                          file,
                          key,
                          name,
                          weather,
                          biome,
                        );
                        closePanel();
                        change(() => history!.edit(next));
                        geographyFile('regions/$key.json');
                      } catch (e) {
                        setState(() => message = e.toString());
                      }
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
    show();
  }

  void planBiome(String region) {
    final plan = BiomePlan(region);
    String? style = 'Forest';
    bool inRegion = false;
    Object? last;
    Pack? sample;
    String? samplePath, previewIssue;
    String search = '';
    ({
      String title,
      String value,
      List<String> options,
      void Function(String) change,
    })?
    picker;
    void show() => panel('Create biome', (w, h) {
      // Keep the live surface mounted while a choice is open, including
      // during searches through the Minecraft registry.
      Widget choose(
        String title,
        String value,
        Iterable<String> options,
        void Function(String) change,
      ) => choiceButton(
        title,
        value,
        () => setState(() {
          search = '';
          picker = (
            title: title,
            value: value,
            options: options.toList(),
            change: change,
          );
        }),
        title: title,
      );
      final owner = geographyDimension(pack, plan.region);
      final dimension = pack.read(owner);
      final hydro = objectOrEmpty(dimension['hydrology']);
      final sea = WorldHeight.read(dimension, pack).sea;
      final neighbor = plan.neighbor(pack);
      String band(int min, int max) =>
          min == max ? 'Y ${sea + min}' : 'Y ${sea + min}–${sea + max}';
      final enabled = hydro['enabled'] == true;
      final fluids = activeFluids(hydro);
      final shared = index.sharedFluids(plan.region);
      if (shared != null) fluids.retainAll(shared);
      final issue = plan.error(pack);
      final key = (
        pack,
        plan.region,
        plan.terrain,
        plan.heightShift,
        plan.surface,
        plan.vegetation,
        plan.cover,
        plan.climate,
        plan.derivative,
        plan.cave,
        plan.water,
        plan.enableHydrology,
        plan.waterPlant,
        plan.fluid,
      );
      if (last != key) {
        last = key;
        final example = BiomePlan(plan.region)
          ..id = 'studio-preview'
          ..name = 'Biome preview'
          ..terrain = plan.terrain
          ..heightShift = plan.heightShift
          ..surface = plan.surface
          ..vegetation = plan.vegetation
          ..cover = plan.cover
          ..climate = plan.climate
          ..derivative = plan.derivative
          ..water = plan.water
          ..enableHydrology = plan.enableHydrology
          ..fluid = plan.fluid
          ..waterPlant = plan.waterPlant
          ..cave = plan.cave;
        for (int i = 1; example.files.any(pack.files.containsKey); i++) {
          example.id = 'studio-preview-$i';
        }
        previewIssue = example.error(pack);
        sample = previewIssue == null ? example.build(pack) : null;
        samplePath = example.biomePath;
      }
      final wide = w >= 740;
      final presets = bar([
        for (final s in BiomePlan.presets.keys)
          tool(
            s,
            () => setState(() {
              style = s;
              plan.preset(s);
              picker = null;
            }),
            active: style == s,
          ),
        Container(
          width: 1,
          height: 18,
          margin: const EdgeInsets.symmetric(horizontal: 7),
          color: paint.border,
        ),
        tool(
          'Biome only',
          () => setState(() => inRegion = false),
          active: !inRegion,
          tip: 'Use the new biome across the entire preview',
        ),
        tool(
          'In region',
          () => setState(() => inRegion = true),
          active: inRegion,
          tip: 'Mix the new biome with the other biomes in ${plan.region}',
        ),
      ], gap: 2);
      final policy = plan.policy;
      final form = stack([
        if (!wide) presets,
        TextInput(
          label: 'Biome name',
          value: plan.name,
          onChanged: (s) => setState(() => plan.name = s),
        ),
        TextInput(
          label: 'Biome key',
          value: plan.id,
          onChanged: (s) => setState(() => plan.id = s),
        ),
        choose('Land region', plan.region, index.targets('regions'), (s) {
          plan.region = s;
          if (geographyDimension(pack, s) != owner) {
            plan.enableHydrology = false;
            plan.fluid = null;
          } else if (index.sharedFluids(s)?.contains(plan.fluid) == false) {
            plan.fluid = null;
          }
        }),
        choose('Terrain', plan.terrain, terrainShapes.keys, (s) {
          plan.terrain = s;
          plan.heightShift = 0;
        }),
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: inspectorField(
                'Elevation shift',
                plan.heightShift,
                (n) => setState(() => plan.heightShift = n.toInt()),
              ),
            ),
            if (neighbor != null)
              tool(
                'Align height',
                plan.heightShift == neighbor.shift
                    ? null
                    : () => setState(() => plan.heightShift = neighbor.shift),
                tip:
                    'Match the middle of the terrain range to ${neighbor.biome} and keep this shape',
              ),
            if (plan.heightShift != 0)
              tool(
                'Reset elevation shift',
                () => setState(() => plan.heightShift = 0),
                icon: ArcaneIcon.undo2,
              ),
          ],
        ),
        hint(
          [
            'Terrain ${band(plan.low, plan.high)}',
            if (neighbor != null)
              '${neighbor.biome} ${band(neighbor.low, neighbor.high)}',
          ].join('   ·   '),
        ),
        choose(
          'Surface layers',
          plan.surface,
          materialPresets.keys,
          (s) => plan.surface = s,
        ),
        choose('Climate', plan.climate, climates.keys, (s) => plan.climate = s),
        choose(
          'Minecraft biome',
          plan.derivative,
          widget.schemas.registryValues({'x-registry': 'worldgen/biome'}),
          (s) => plan.derivative = s,
        ),
        choose('Object', plan.vegetation, [
          'None',
          ...recipeTemplates,
        ], (s) => plan.vegetation = s),
        choose('Ground cover', plan.cover, [
          'None',
          ...groundCover.keys,
        ], (s) => plan.cover = s),
        choose('Underground', plan.cave, [
          'None',
          ...caveTemplates.keys,
        ], (s) => plan.cave = s),
        rule(),
        if (!enabled)
          _switch(
            label: 'Enable hydrology in ${loadKey(owner)}',
            value: plan.enableHydrology,
            onChanged: (value) => setState(() => plan.enableHydrology = value),
          ),
        choose('Water policy', plan.water, [
          'From climate',
          ...waterPolicies.keys,
        ], (s) => plan.water = s),
        if (fluids.isNotEmpty)
          choose('Fluid profile', plan.fluid ?? 'Inherit', [
            'Inherit',
            ...fluids,
          ], (s) => plan.fluid = s == 'Inherit' ? null : s),
        choose('Water plants', plan.waterPlant, [
          'Inherit',
          'None',
          ...waterPlants.keys,
        ], (s) => plan.waterPlant = s),
        if (!enabled && !plan.enableHydrology)
          hint(
            'Hydrology is off. This biome’s water settings will be saved for later.',
          )
        else
          hint(
            'Rainfall ×${policy['rainfall']}   ·   Pond density ×${policy['pondDensity']}',
          ),
        if ((enabled || plan.enableHydrology) && hydro['density'] == 0)
          hint('Water density is zero in $owner.'),
        if (plan.cave != 'None') hint('Enables carving in $owner.'),
        if (issue != null && plan.id.isNotEmpty)
          Text(issue, color: TextColor.error),
      ], gap: 4);
      Widget body(double height) {
        final previewHeight = wide
            ? height
            : math.min(360.0, math.max(246.0, w * .82));
        final preview = SizedBox(
          height: previewHeight,
          child: sample == null
              ? hint(previewIssue ?? 'Check the biome settings.')
              : _ResourcePreview(
                  this,
                  sample!,
                  samplePath!,
                  seed,
                  previewHeight,
                  false,
                  embedded: true,
                  previewRegion: inRegion ? plan.region : null,
                  key: ValueKey(samplePath),
                ),
        );
        Widget fields() {
          final menu = picker;
          if (menu == null) {
            return scroll(
              wide ? form : stack([form, preview]),
              height,
              id: 'create-biome',
            );
          }
          final options = menu.options
              .where((s) => s.toLowerCase().contains(search.toLowerCase()))
              .toList();
          return stack([
            Row(
              children: [
                Expanded(child: heading(menu.title)),
                tool(
                  'Close choices',
                  () => setState(() => picker = null),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            searchBox(
              'Search choices',
              search,
              (s) => setState(() => search = s),
              autofocus: true,
            ),
            if (options.isEmpty)
              hint('No matching choices.')
            else
              ListView.builder(
                key: ValueKey((menu.title, search)),
                height: math.max(28, height - 76),
                itemExtent: 28,
                itemCount: options.length,
                itemBuilder: (_, i) => rowItem(
                  options[i],
                  () => setState(() {
                    menu.change(options[i]);
                    style = null;
                    picker = null;
                  }),
                  active: menu.value == options[i],
                ),
              ),
          ], gap: 6);
        }

        return wide
            ? Row(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: math.min(392.0, w * .43), child: fields()),
                  Expanded(child: preview),
                ],
              )
            : fields();
      }

      return SizedBox(
        height: h,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (wide) presets,
            Expanded(
              child: LayoutBuilder(
                builder: (_, bounds) => body(math.max(1.0, bounds.maxHeight)),
              ),
            ),
            Row(
              spacing: 8,
              children: [
                action(
                  'Create biome',
                  issue == null && picker == null
                      ? () {
                          try {
                            final next = plan.build(pack);
                            closePanel();
                            change(() => history!.edit(next));
                            geographyFile(plan.biomePath);
                          } catch (e) {
                            setState(() => message = e.toString());
                          }
                        }
                      : null,
                  primary: true,
                ),
                action('Cancel', closePanel),
                Expanded(
                  child: label(
                    '${plan.files.length} new files   ·   ${plan.region}',
                    size: 12,
                    muted: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    });
    show();
  }

  Widget buildLimits(_Fields f) {
    final world = WorldHeight.read(f.doc, pack);
    final raw = f.get('dimensionHeight');
    final file = raw is String ? snippetFile('snippet/range', raw) : null;
    return stack([
      rowItem(
        'Edit build limits',
        () => editBuildLimits(f.file),
        text: 'Build limits',
        trailing: label(
          'Y ${world.floor} … ${world.ceiling - 1}',
          mono: true,
          size: 12,
          color: paint.link,
        ),
      ),
      hint('Sea Y ${world.sea}   ·   Logical height ${world.logical}'),
      if (file != null && pack.files.containsKey(file))
        rowItem('Linked height range', () => openResource(file), text: file),
      if (world.issue case final issue?) hint(issue),
    ], gap: 4);
  }

  void editBuildLimits(String file) {
    final doc = pack.read(file);
    final original = WorldHeight.read(doc, pack);
    final linked = doc['dimensionHeight'] is String;
    var floor = original.floor, ceiling = original.ceiling;
    var logical = original.logical, sea = original.sea;
    var full = logical == original.span;
    var override = !linked;
    void resize(int bottom, int top) => setState(() {
      floor = bottom;
      ceiling = top;
      if (full && top > bottom) logical = top - bottom;
    });
    panel('Build limits', (w, h) {
      final value = WorldHeight(floor, ceiling, logical, sea);
      final span = value.span;
      final boundsChanged =
          original.boundsIssue != null ||
          original.floor != floor ||
          original.ceiling != ceiling;
      final issue = linked && boundsChanged && !override
          ? 'Choose a local range to replace the linked limits.'
          : value.issue;
      final canSetSea = value.minSea <= value.maxSea;
      final outside = sea < value.minSea || sea > value.maxSea;
      final needsSea =
          outside && (sea != original.sea || boundsChanged && canSetSea);
      final changed =
          boundsChanged ||
          original.logicalError != null ||
          original.logical != logical ||
          original.sea != sea;
      Widget endpoint(String title, int y, void Function(int) change) => Row(
        spacing: 4,
        children: [
          Expanded(
            child: inspectorField(
              title,
              y,
              (n) => change(n.toInt()),
              width: 78,
            ),
          ),
          tool(
            'Lower $title',
            () => change(((y - 1) / 16).floor() * 16),
            icon: ArcaneIcon.chevronDown,
          ),
          tool(
            'Raise $title',
            () => change(((y + 1) / 16).ceil() * 16),
            icon: ArcaneIcon.chevronUp,
          ),
        ],
      );
      return scroll(
        stack([
          label(file, mono: true, size: 12, muted: true),
          if (linked) ...[
            label(
              '${doc["dimensionHeight"]}',
              mono: true,
              wrap: true,
              size: 12,
            ),
            _switch(
              label: 'Use a local height range',
              value: override,
              onChanged: (v) {
                setState(() => override = v);
                if (!v) resize(original.floor, original.ceiling);
              },
            ),
            if (override)
              hint(
                'Changing the limits here leaves the shared snippet untouched.',
              ),
          ],
          if (override) ...[
            bar([
              for (final (name, low, high) in [
                ('Standard', -64, 320),
                ('Classic', 0, 256),
                ('Deep', -256, 320),
                ('Tall', -64, 512),
              ])
                tool(
                  name,
                  () => resize(low, high),
                  active: floor == low && ceiling == high,
                ),
            ]),
            endpoint('Floor', floor, (v) => resize(v, ceiling)),
            endpoint('Ceiling', ceiling, (v) => resize(floor, v)),
          ],
          if (value.boundsIssue == null) ...[
            label(
              'Y $floor … ${ceiling - 1}   ·   $span blocks',
              mono: true,
              size: 12,
            ),
            hint('The ceiling is exclusive. Use steps of 16 blocks.'),
            rule(),
            inspectorField(
              'Sea level',
              sea,
              (v) => setState(() => sea = v.toInt()),
              width: 100,
            ),
            if (canSetSea && value.minSea < value.maxSea)
              Slider(
                label: 'Sea level Y',
                min: value.minSea.toDouble(),
                max: value.maxSea.toDouble(),
                value: sea.clamp(value.minSea, value.maxSea).toDouble(),
                onChanged: (v) => setState(() => sea = v.round()),
              ),
            if (outside) ...[
              hint(
                canSetSea
                    ? 'Choose a sea level from Y ${value.minSea} to ${value.maxSea}.'
                    : 'This world is outside Y 0 to 1024. Keep the existing sea level or adjust the limits.',
              ),
              if (canSetSea)
                bar([
                  tool(
                    'Fit sea level',
                    () => setState(
                      () => sea = sea.clamp(value.minSea, value.maxSea),
                    ),
                  ),
                ]),
            ] else
              hint(
                'Water surface at Y $sea   ·   ${ceiling - sea - 1} blocks above',
              ),
            rule(),
            _switch(
              label: 'Use full height for teleportation',
              value: full && logical == span,
              onChanged: (v) => setState(() {
                full = v;
                if (v) logical = span;
              }),
            ),
            inspectorField(
              'Logical height',
              logical,
              (v) => setState(() {
                full = false;
                logical = v.toInt();
              }),
              width: 110,
            ),
            hint(
              'Logical height counts blocks from the floor. It can range from 0 to $span.',
            ),
          ],
          if (issue != null) Text(issue, color: TextColor.error),
          bar([
            action(
              'Apply limits',
              issue != null || !changed || needsSea
                  ? null
                  : () {
                      closePanel();
                      mutate(
                        (latest) => value.apply(latest, original),
                        resource: file,
                      );
                    },
              primary: true,
            ),
            action('Cancel', closePanel, quiet: true),
          ]),
        ], gap: 8),
        h,
      );
    });
  }

  Widget geographyDesigner(double w, double h, Json doc) {
    final f = _Fields(this, doc);
    final dimension = fileType == 'dimensions', biome = fileType == 'biomes';
    geography.update(pack, path, seed);
    final image = geography.image, map = geography.map;
    final wide = w >= 680;
    final height = wide ? math.max(150.0,h - 98) : math.max(150.0,h*.5);
    final title = dimension
        ? 'Region assignments'
        : 'Biome assignments';
    return splitView(
      w,
      h,
      biome ? _ResourcePreview(this, pack, path, seed,
          tab == 'Tool' ? h - _editorRow : h, false, embedded: true,
          key: ValueKey(path)) : inset(
        stack([
          Row(children:[
            Expanded(child:label('${doc["name"] ?? loadKey(path)}',bold:true)),
            if (dimension)
              tool('Create region', () => createRegion(path))
            else if (!biome)
              tool('Create biome', () => planBiome(path)),
            if (!biome)
              tool(
                'View map',
                () => showView(dimension ? 'Regions' : 'Biomes'),
                icon:ArcaneIcon.externalLink,
              ),
            tool('Fit sketch',()=>setState((){
              geography.fit++;
              geography.area=(x:0,z:0,span:3072.0);
            }),icon:ArcaneIcon.maximize),
            tool('Save as template', () => saveTemplate(path),icon:ArcaneIcon.save),
          ]),
          rule(),
          if (!dimension && !biome)
            bar([
              for (final (key, title) in [
                ('BIOME_LAND', 'Land'),
                ('BIOME_SEA', 'Sea'),
                ('CAVE_LAND', 'Cave'),
              ])
                tool(
                  title,
                  () => setState(() => geography.layer = key),
                  active: geography.layer == key,
                ),
          ]),
          if (geography.error.isNotEmpty) hint(geography.error),
          if (image != null)
            LayoutBuilder(builder:(_,bounds)=>_FieldView(image,title,bounds.maxWidth,height,
              geography.area,(area)=>setState(()=>geography.area=area),
              key:ValueKey((path,geography.fit)),overscan:1.28)),
          hint(
            '$title   ·   Estimate   ·   Seed $seed',
          ),
        ],gap:7),
      ),
      stack([
        heading(words(fileType)),
        f.text('name'),
          if (map != null)
            bar([
              for (final share in map.shares.take(12))
                _Press(
                  'Locate ${share.subject.path}',
                  () => geographyFile(share.subject.path),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        color: Color(0xff000000 | share.subject.color),
                      ),
                      label(
                        '${share.subject.name}  ${(share.fraction * 100).toStringAsFixed(1)}%',
                        size: 12,
                      ),
                    ],
                  ),
                ),
            ]),
          if (biome) vegetationEditor(f),
          bar([
            if (dimension || biome)
              tool('Edit material layers', () {
                final file = path;
                showView('Palettes');
                selectToolFile(file);
              }),
            tool('Edit hydrology', () => editWaterAt(path)),
          ]),
          rule(),
        if (dimension) ...[
          assignmentList(f, 'regions', 'Regions'),
          group('World settings'),
          buildLimits(f),
          f.options('environment', 'NORMAL'),
          f.toggle('decorate', true),
          f.toggle('carvingEnabled', true),
          group('Geography'),
          f.numeric('landChance', .625),
          for (final key in [
            'continentZoom',
            'regionZoom',
            'biomeZoom',
            'landZoom',
            'seaZoom',
          ])
            f.numeric(key, 1),
          f.style('regionStyle', fallback: 'CELLULAR_IRIS_DOUBLE'),
          f.style('continentalStyle', fallback: 'CELLULAR_IRIS_DOUBLE'),
        ] else ...[
          f.numeric('rarity', 1),
          if (!biome) ...[
            for (final (key, title) in [
              ('landBiomes', 'Land'),
              ('seaBiomes', 'Sea'),
              ('shoreBiomes', 'Shore'),
              ('caveBiomes', 'Caves'),
            ])
              assignmentList(f, key, title),
            group('Biome scale'),
            for (final key in [
              'landBiomeZoom',
              'seaBiomeZoom',
              'shoreBiomeZoom',
              'caveBiomeZoom',
            ])
              f.numeric(key, 1),
            f.numeric('shoreMinimumWidth', 0, title: 'Shore width'),
          ] else ...[
            f.options('derivative', 'minecraft:the_void', title: 'Biome'),
            f.options(
              'vanillaDerivative',
              'minecraft:the_void',
              title: 'Vanilla biome',
            ),
            terrainEditor(f),
            f.references('caves', 'caves', single: 'cave'),
          ],
          climateEditor(f),
        ],
        rule(),
        assistant(fileType),
      ], gap: 7),
      width: (w*.32).clamp(350.0,470.0),
      id: 'geography-$path',
    );
  }

  Widget assignmentList(_Fields f, String field, String title) {
    final kind = field == 'regions' ? 'regions' : 'biomes';
    final name = kind == 'regions' ? 'region' : 'biome';
    final rows = f.get(field);
    final required = field == 'regions' || field == 'landBiomes';
    final weighted = rows is List && rows.any((v) => v is Json);
    Widget row(int i, dynamic entry) {
      final key = entry is Json ? entry[name] : entry;
      final file = '$kind/$key.json';
      final weight = entry is Json ? entry['weight'] ?? 1 : 1;
      return Row(
        spacing: 3,
        children: [
          Expanded(
            child: rowItem(
              'Design $field $key',
              () => geographyFile(file),
              text: '$key',
              leading: fileIcon(file),
            ),
          ),
          SizedBox(
            width: 68,
            child: inspectorField(
              '$field ${i + 1} weight',
              weight,
              (v) => f.update((d) {
                final list = d[field], old = list[i];
                list[i] = <String, dynamic>{
                  if (old is Json) ...old else name: old,
                  'weight': v,
                };
              }),
              title: '×',
              width: 10,
              min: 1,
              max: 1000,
            ),
          ),
          if (entry is Json)
            tool(
              'Use rarity for $field ${i + 1}',
              () => f.update((d) => d[field][i] = key),
              icon: ArcaneIcon.undo2,
            ),
          if (i > 0)
            tool(
              'Move up $field ${i + 1}',
              () => f.update((d) {
                final list = d[field] as List;
                list.insert(i - 1, list.removeAt(i));
              }),
              icon: ArcaneIcon.chevronsUp,
            ),
          if (!required || rows.length > 1)
            tool(
              'Remove $field ${i + 1}',
              () => f.removeAt(field, i),
              icon: ArcaneIcon.x,
            ),
        ],
      );
    }

    return stack([
      Row(
        children: [
          Expanded(child: group(title)),
          tool(
            'Add $field',
            () => f.addReference(field, kind, title: title),
            icon: ArcaneIcon.plus,
          ),
          if (rows is List && rows.isNotEmpty)
            tool(
              'Edit $field list',
              () => f.open(field),
              icon: ArcaneIcon.pencil,
            ),
        ],
      ),
      if (rows is List)
        for (final (i, item) in rows.indexed) row(i, item),
      if (rows is List && rows.isNotEmpty)
        hint(
          weighted ? 'Weights apply to the entire list.' : 'Using rarity. Set a weight to switch the list to weighted selection.',
        ),
      if (rows is! List || rows.isEmpty)
        bar([
          action(
            'Choose $title',
            () => f.addReference(field, kind, title: title),
          ),
        ]),
    ], gap: 3);
  }

  Widget climateEditor(_Fields f) {
    final policy = f.child('hydrologyPolicy');
    return stack([
      group('Local climate'),
      if (f.get('hydrologyPolicy') is String)
        rowItem('Linked policy', () => f.open('hydrologyPolicy'))
      else ...[
        bar([
          for (final name in climates.keys)
            tool(
              name,
              () => policy.update((d) => d.addAll(climatePolicy(name))),
              active:
                  policy.get('rainfall') == climates[name]!.$1 &&
                  policy.get('pondDensity') == climates[name]!.$2,
            ),
        ]),
        policy.numeric('rainfall', 1),
        policy.numeric('pondDensity', 1),
        hint(
          'Rainfall and pond settings take effect when hydrology is enabled in the dimension.',
        ),
      ],
    ], gap: 5);
  }

  Widget terrainEditor(_Fields f) {
    final rows = f.get('generators');
    return stack([
      group('Terrain offsets'),
      if (rows is List)
        for (final (i, entry) in rows.indexed)
          if (entry is Json) ...[
            f
                .child('generators')
                .child(i, prefix: 'Terrain ${i + 1}')
                .reference('generator', 'generators', optional: false),
            for (final key in ['min', 'max'])
              f
                  .child('generators')
                  .child(i, prefix: 'Terrain ${i + 1}')
                  .numeric(key, 0),
            if (pack.files.containsKey('generators/${entry["generator"]}.json'))
              bar([
                action('Edit noise ${i + 1}', () {
                  showView('Noise');
                  selectToolFile('generators/${entry["generator"]}.json');
                }),
              ]),
          ] else
            rowItem('$entry', () => f.open('generators')),
      bar([
        action(
          'Add generator',
          () => f.addReference(
            'generators',
            'generators',
            unique: false,
            wrap: (key) => {'generator': key, 'min': 2, 'max': 8},
          ),
        ),
      ]),
    ], gap: 4);
  }

  Widget vegetationEditor(_Fields f) {
    final rows = f.get('decorators');
    final links = index.uses[path] ?? [];
    return stack([
      group('Vegetation and objects'),
      for (final file
          in links
              .map((e) => e.to)
              .toSet()
              .where(
                (p) => p.startsWith('procedural/') || p.startsWith('objects/'),
              ))
        rowItem(
          'Design $file',
          () => geographyFile(file),
          leading: fileIcon(file),
          text: loadKey(file),
          trailing: ArcaneIcon.externalLink(size: IconSize.xs),
        ),
      bar([
        action(
          'Add ground cover',
          () => pickValue('Ground cover', '', [
            for (final e in groundCover.entries)
              _Option(e.key, e.value.$2.join(' · ')),
          ], (s) => f.append('decorators', coverRecipe(s))),
        ),
        if (rows is List && rows.isNotEmpty)
          tool('All decorators', () => f.open('decorators')),
      ]),
      if (rows is List)
        for (final (i, row) in rows.indexed)
          if (row is Json)
            Row(spacing:4,children:[
              Expanded(child:Row(children:[
                if (row['palette'] is List)
                for (final block
                    in (row['palette'] as List).whereType<Json>().take(2))
                  if (block['block'] is String)
                    _Press(
                      'Decorator ${i + 1} ${block["block"]}',
                      () => f.child('decorators').child(i).open('palette'),
                      height: 32,
                      padding: 2,
                      child: blockIcon(block['block'], 32),
                    ),
                if (row['palette'] is List && row['palette'].length > 2)
                  tool('+${row["palette"].length-2}',()=>f.child('decorators').child(i).open('palette')),
              ])),
              SizedBox(
                width: 164,
                child: f
                    .child('decorators')
                    .child(i, prefix: 'Cover ${i + 1}')
                    .number('chance', .1, min: 0, max: 1, width: 55),
              ),
              tool(
                'Remove cover ${i + 1}',
                () => f.removeAt('decorators', i),
                icon: ArcaneIcon.x,
              ),
            ])
          else
            rowItem('$row', () => pack.files.containsKey('$row.json')
                ? openResource('$row.json') : f.open('decorators'),
                text:'$row'.split('/').last,leading:fileIcon('$row.json'),
                trailing:ArcaneIcon.externalLink(size:IconSize.xs)),
    ], gap: 5);
  }
}
