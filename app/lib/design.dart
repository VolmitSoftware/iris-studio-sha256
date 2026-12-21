part of 'studio.dart';

const _toolTypes = {
  'Palettes': ['biomes', 'blocks', 'snippet/biome-palette', 'snippet/palette'],
  'Objects': ['objects'],
  'Procedural': ['procedural'],
  'Noise': ['generators', 'expressions'],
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
    setState(() {
      tab = 'Tool';
      view = name;
      query = '';
      sideViews = true;
      mobileMenu = false;
    });
  }

  Widget specialist(double w, double h) {
    final types = _toolTypes[view]!;
    final files = [for (final type in types) ...?index.byType[type]]
        .where((k) => k.toLowerCase().contains(query.toLowerCase()))
        .toList();
    return inset(
      stack([
        bar([
          art(_views.firstWhere((v) => v.name == view).icon),
          heading(view),
          hint('${files.length} resources'),
        ]),
        searchBox('Search $view', query, (s) => setState(() => query = s)),
        bar([
          for (final type in types.where((e) => !e.contains('/')))
            action(
              type == 'objects'
                  ? 'Import .iob'
                  : type == 'images'
                  ? 'Import .png'
                  : 'New $type',
              () => newResource(type: type),
            ),
        ]),
        if (files.isEmpty)
          hint(
            query.isEmpty
                ? 'Add a resource to start designing.'
                : 'Clear the search to see the rest of the pack.',
          )
        else
          ListView.builder(
            itemExtent: 34,
            itemCount: files.length,
            height: math.max(32, h - 170),
            itemBuilder: (_, i) {
              final dest = files[i];
              return rowItem(
                dest,
                () => openResource(dest, section: 'Design'),
                height: 34,
                leading: fileIcon(dest),
                trailing: label(
                  '${index.usedBy[dest]?.length ?? 0} links',
                  muted: true,
                  size: 11,
                ),
              );
            },
          ),
      ]),
      x: 14,
      y: 12,
    );
  }

  Widget design(double w, double h, Json doc) {
    final cursor = _Cursor(this, doc);
    final keys = (_designGroups[fileType] ?? []).where(
      cursor.available.containsKey,
    );
    return scroll(
      inset(
        stack([
          if (fileType == 'procedural') lab(recipe: doc),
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
          if (fileType == 'image-maps')
            if (pack.files['images/${doc["source"]}.png']
                case final Uint8List image)
              Image.memory(image, alt: 'Source image', height: 240),
          heading('${words(fileType)} settings'),
          for (final key in keys)
            rowItem(
              key,
              () {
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
