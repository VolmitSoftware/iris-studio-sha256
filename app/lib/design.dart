part of 'studio.dart';

const _toolTypes = {
  'Geography': ['dimensions', 'regions', 'biomes'],
  'Palettes': [
    'biomes',
    'dimensions',
    'snippet/biome-palette',
    'snippet/palette',
  ],
  'Objects': ['objects'],
  'Blocks and mods': ['blocks', 'mods'],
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

extension _Design on _Studio {
  void openTool(String name) {
    rememberEditor();
    final previous = path;
    if (name == 'Compare objects') comparison.requested = null;
    setState(() {
      tab = 'Tool';
      view = name;
      query = '';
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
    if (view == 'Cave explorer') {
      final region = caveUI.region;
      return stack([
        inset(Row(spacing: 4,children: [
          for (final mode in [true,false])
            tool(mode ? 'Region caves' : 'Cave design', () {
              if(mode && windows.containsKey(_caveWindow)) dock(_caveWindow);
              setState(()=>caveUI.region=mode);
            },active:mode==region,tab:true),
          const Spacer(),
          if(region) tool('Cave templates',createCave,icon:ArcaneIcon.plus),
        ]),x:8,y:5),
        rule(),
        if(region) scroll(regionExplorer(w,h-39,caves:true),h-39,id:'cave-region')
        else specialistContent(w,h-39),
      ],gap:0);
    }
    return specialistContent(w,h);
  }

  Widget specialistContent(double w, double h) {
    toolListVisible=w>=860 && view!='Compare objects';
    if(!toolListVisible) return toolContent(w,h);
    final side=paneWidth('Tool files',224,186,w-650);
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:side-6,height:h,color:paint.panel,
        child:toolBrowser(side-6,h)),
      paneDivider('Tool files',side,h,186,w-650,left:true),
      Expanded(child:toolContent(w-side,h)),
    ]);
  }

  Widget toolContent(double w,double h) {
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
      final height = h;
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

    return body();
  }

  Widget design(double w, double h, Json doc) {
    if (fileType == 'blocks') return blockDesigner(w, h, doc);
    if (fileType == 'mods') return modDesigner(w, h, doc);
    if (_toolTypes['Geography']!.contains(fileType)) {
      return geographyDesigner(w, h, doc);
    }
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
    return inset(hint('Open this file in Settings.'));
  }

  void jump(List<dynamic> trail) {
    if (tab == 'Tool') {
      openResource(path, trail: trail);
      return;
    }
    setState(() {
      revealBranch = true;
      crumbs
        ..clear()
        ..addAll(trail);
      filter = '';
      pane = 'Settings';
      selectedKey = '';
    });
  }
}
