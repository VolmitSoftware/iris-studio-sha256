part of 'studio.dart';

const _toolTypes = {
  'Palettes': [
    'biomes',
    'dimensions',
    'snippet/biome-palette',
    'snippet/palette',
  ],
  'Objects': ['objects'],
  'Procedural': ['procedural'],
  'Noise': ['generators', 'expressions'],
  'Entities and loot': ['spawners', 'entities', 'loot', 'markers'],
  'Hydrology': ['dimensions', 'regions', 'biomes'],
  'Image maps': ['image-maps', 'images'],
  'Cave explorer': [
    'caves',
    'snippet/cave-profile',
    'snippet/cave-field-module',
  ],
  'Compare objects': ['objects', 'procedural'],
  'Object designer': ['procedural'],
  'Jigsaw replay': ['structures'],
  'Jigsaw connections': ['jigsaw-pieces', 'jigsaw-pools', 'structures'],
};

const _designGroups = <String, List<String>>{
  'dimensions': [
    'dimensionHeight',
    'fluidHeight',
    'environment',
    'regions',
    'regionStyle',
    'continentalStyle',
    'continentZoom',
    'landChance',
    'rockPalette',
    'fluidPalette',
    'hydrology',
    'caves',
    'structures',
    'entitySpawners',
  ],
  'biomes': [
    'layers',
    'seaLayers',
    'caveCeilingLayers',
    'generators',
    'derivative',
    'color',
    'proceduralObjects',
    'objects',
    'decorators',
    'deposits',
    'structures',
    'entitySpawners',
  ],
  'regions': [
    'landBiomes',
    'seaBiomes',
    'shoreBiomes',
    'caveBiomes',
    'hydrologyPolicy',
    'deposits',
    'objects',
    'structures',
  ],
  'generators': [
    'seed',
    'zoom',
    'interpolator',
    'composite',
    'cliffHeightGenerator',
  ],
  'caves': [
    'depth',
    'surfaceClearance',
    'cavern',
    'tunnel',
    'gallery',
    'profile',
  ],
  'procedural': [
    'variants',
    'materials',
    'parts',
    'decorations',
    'leafDecay',
    'rootRole',
    'canopyRole',
  ],
  'jigsaw-pieces': ['object', 'connectors'],
  'jigsaw-pools': ['pieces', 'fallback'],
  'structures': ['startPool', 'maxDepth', 'maxSizeChunks', 'startJigsawName'],
  'spawners': ['spawns', 'maxEntitiesPerChunk', 'group', 'timeBlock'],
  'entities': [
    'type',
    'surface',
    'loot',
    'attributes',
    'mainHand',
    'passengers',
  ],
  'loot': ['loot', 'minPicked', 'maxPicked', 'maxTries'],
  'expressions': ['variables', 'functions', 'expression'],
  'image-maps': ['source', 'type', 'sampling', 'colors', 'mask'],
};

extension _Design on _Studio {
  void openTool(String name) {
    final previous = path;
    setState(() {
      tab = 'Tool';
      view = name;
      query = '';
      sideViews = true;
      mobileMenu = false;
    });
    final files = toolFiles;
    if (files.isNotEmpty) {
      if (name == 'Jigsaw connections' && previous.startsWith('structures/')) {
        final graph = jigUI.prepare(pack, previous);
        final pool = graph.doc(previous)?['startPool'];
        final linked = pool is String
            ? graph
                  .closure(pool)
                  .where(
                    (f) =>
                        f.startsWith('jigsaw-pieces/') &&
                        pack.files.containsKey(f),
                  )
                  .firstOrNull
            : null;
        selectToolFile(linked ?? files.first);
        return;
      }
      if (name == 'Jigsaw replay' &&
          files.contains(jigUI.root) &&
          !files.contains(previous)) {
        selectToolFile(jigUI.root);
        return;
      }
      final sameType =
          files.contains(previous) &&
          !(name == 'Palettes' && previous == pack.dimension);
      selectToolFile(sameType ? previous : files.first);
    }
  }

  Widget specialist(double w, double h) {
    final types = _toolTypes[view]!;
    final files = toolFiles;
    if (files.isEmpty || !files.contains(path)) {
      return scroll(
        inset(
          stack([
            heading(view),
            if (files.isEmpty) hint('Choose a resource to start designing.'),
            if (view == 'Entities and loot')
              bar([
                action(
                  'Create spawn group',
                  () => newPopulation(),
                  primary: true,
                ),
              ]),
            bar([
              for (final type in types.where((t) => !t.contains('/')))
                action(
                  type == 'objects'
                      ? 'Import .iob'
                      : type == 'images'
                      ? 'Import .png'
                      : 'New $type',
                  () => newResource(type: type),
                ),
              if (types.contains('structures'))
                action('Structure templates', createKit, primary: true),
              if (types.contains('caves')) action('Cave templates', createCave),
              if (types.contains('procedural'))
                action('New template', createRecipe),
              if (files.isNotEmpty)
                action(
                  'Select resource',
                  () => selectAsset(view, files, '', selectToolFile),
                ),
            ]),
          ]),
        ),
        h,
      );
    }
    if (view == 'Compare objects') return objectCompare(w, h);
    Widget body() {
      final height = math.max(1.0, h - 38);
      if (path.endsWith('.iob')) return fixedView(w, height);
      if (path.endsWith('.png')) return imageEditor(w, height, null);
      if (!path.endsWith('.json')) return resource(w, height);
      try {
        final doc = pack.read(path);
        return switch (view) {
          'Palettes' => paletteView(w, height, doc),
          'Hydrology' => waterDesigner(w, height, doc),
          _ => design(w, height, doc),
        };
      } on FormatException catch (error) {
        return inset(
          stack([heading('Cannot read $path'), hint(error.message)]),
        );
      }
    }

    return stack([toolPicker(w), body()], gap: 0);
  }

  Widget design(double w, double h, Json doc) {
    if (_toolTypes['Entities and loot']!.contains(fileType)) {
      return populationDesigner(w, h, doc);
    }
    if (fileType == 'structures') return jigReplayView(w, h, doc);
    if (fileType == 'jigsaw-pieces') return jigPieceView(w, h, doc);
    if (fileType == 'jigsaw-pools') return jigPoolView(w, h, doc);
    if (fileType == 'caves' || fileType.startsWith('snippet/cave-')) {
      return caveDesigner(w, h, doc);
    }
    if (fileType == 'image-maps') return imageEditor(w, h, doc);
    if (fileType == 'procedural') return recipeDesigner(w, h, doc);
    if (fileType == 'generators' || fileType == 'expressions') {
      return noiseDesigner(w, h, doc);
    }
    final cursor = _Cursor(this, doc);
    final keys = (_designGroups[fileType] ?? []).where(
      cursor.available.containsKey,
    );
    return scroll(
      inset(
        stack([
          if (['biomes', 'regions', 'dimensions'].contains(fileType))
            bar([action('Edit hydrology', () => openTool('Hydrology'))]),
          if (fileType == 'biomes' || fileType == 'dimensions')
            bar([
              action('Edit material layers', () {
                final current = path;
                openTool('Palettes');
                selectToolFile(current);
              }, primary: true),
            ]),
          if (doc['layers'] is List) ...[
            heading('Surface layers'),
            for (final (i, layer) in (doc['layers'] as List).indexed)
              if (layer is Map && layer['palette'] is List)
                bar([
                  tool('Layer ${i + 1}', () => jump(['layers', i])),
                  for (final (j, item) in (layer['palette'] as List).indexed)
                    if (item is Json && item['block'] is String)
                      _Press(
                        item['block'],
                        () => jump(['layers', i, 'palette', j]),
                        height: 46,
                        child: blockIcon(item['block'], 42),
                      ),
                ]),
          ],
          heading('${words(fileType)} settings'),
          for (final key in keys)
            rowItem(
              key,
              () {
                if (tab == 'Tool') openResource(path);
                if (doc[key] is List || doc[key] is Json) {
                  jump([key]);
                } else if (!doc.containsKey(key)) {
                  setState(() => pane = 'Settings');
                  chooseProperty(cursor, key, cursor.choices(key).first);
                } else {
                  setState(() {
                    pane = 'Settings';
                    filter = key;
                    selectedKey = key;
                  });
                }
              },
              text: words(key),
              trailing: SizedBox(
                width: math.min(220, w * .4),
                child: label(
                  doc.containsKey(key) ? summary(doc[key]) : 'Add',
                  size: 12,
                  muted: true,
                ),
              ),
            ),
          if (['regions', 'biomes', 'dimensions'].contains(fileType)) ...[
            rule(),
            assistant(fileType),
          ],
        ], gap: 5),
      ),
      h,
      id: 'design-$path',
    );
  }

  void jump(List<dynamic> trail) {
    if (tab == 'Tool') {
      openResource(path, trail: trail);
      return;
    }
    setState(() {
      crumbs
        ..clear()
        ..addAll(trail);
      filter = '';
      pane = 'Settings';
      selectedKey = '';
    });
  }
}
