part of 'studio.dart';

String _percent(double value) => value > 0 && value < .001
    ? '<0.1%'
    : '${(value * 100).toStringAsFixed(value == 1 ? 0 : 1)}%';

final _chartCache = Expando<Uint8List>();
Uint8List _histogram(PickChart chart) => _chartCache[chart] ??= () {
  const w = 576, h = 136;
  final image = im.Image(width: w, height: h, numChannels: 4);
  final max = math.max(1, chart.counts.fold<int>(0, math.max));
  var end = 0.0;
  for (final band in chart.bands) {
    final start = (end * w).round();
    end += band.weight;
    final c = band.color;
    for (int x = start; x < math.min(w, (end * w).round()); x++) {
      final bin = chart.counts[x * chart.counts.length ~/ w];
      final top = h - 16 - ((h - 20) * bin / max).round();
      for (int y = 0; y < h; y++) {
        if (x == start && start > 0 || y == h - 16) continue;
        image.setPixelRgba(
          x,
          y,
          (c >> 16) & 255,
          (c >> 8) & 255,
          c & 255,
          y >= top ? 255 : 46,
        );
      }
    }
  }
  return im.encodePng(image, level: 1);
}();

extension _Picks on _Studio {
  bool get pickView => view == 'Biomes' || view == 'Regions';
  double inspectorWidth(double width) {
    final free = width - (showSide && !narrow ? panelWidth : 0);
    if (!legend || free < 610 || narrow) return 0;
    return paneWidth('Legend',pickView ? math.min(330, free * .42) : 250,240,free-350);
  }

  void highlight(String? next) {
    if (world == null || generating && (view != 'Rivers' || world!.complete)) return;
    highlighted = highlighted == next ? null : next;
    renderMap();
  }

  Widget swatch(int color, [double size = 12]) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Color(0xff000000 | color),
      borderRadius: Radius.xs,
    ),
  );

  void chooseRegion() {
    final regions = index.targets('regions');
    pickValue(
      'Preview a region',
      regionPreview ?? '',
      [
        const _Option('', 'Use the dimension’s region distribution'),
        for (final file in regions) _Option(loadKey(file), file, file),
      ],
      (value) {
        regionPreview = value.isEmpty ? null : value;
        highlighted = null;
        expandedRegions.clear();
        renderMap();
      },
    );
  }

  Widget _displays() => Row(
    spacing: 4,
    children: [
      for (final mode in ['PICKS', 'NOISE', 'BOTH'])
        Expanded(
          child: _Press(
            mode == 'PICKS'
                ? (regionPreview == null ? view : 'Biomes')
                : words(mode.toLowerCase()),
            () {
              display = mode;
              renderMap();
            },
            active: display == mode,
            outlined: display != mode,
            fill: true,
            padding: 5,
          ),
        ),
    ],
  );

  Widget _pickChart(PickChart chart, String regionKey) {
    final category = regionKey.isEmpty ? 'regions' : 'biomes';
    final owner = regionKey.isEmpty
        ? pack.dimension
        : 'regions/$regionKey.json';
    final field = regionKey.isEmpty
        ? 'regions'
        : '${chart.title.split(" ").first.toLowerCase()}Biomes';
    return stack([
      Row(
        children: [
          Expanded(child: label(chart.title, bold: true, size: 12)),
          if (pack.files.containsKey(owner))
            tool(
              'Edit $field',
              () => openResource(owner, trail: [field]),
              icon: ArcaneIcon.pencil,
              height: 24,
            ),
        ],
      ),
      Tooltip(
        message:
            '${chart.samples} samples. The width of each band comes from the configured weight. Bar height shows how often the noise falls there.',
        child: Image.memory(
          _histogram(chart),
          alt: chart.title,
          height: 68,
          fillWidth: true,
        ),
      ),
      Row(
        children: [
          Expanded(child: label(words(category), size: 11, muted: true)),
          SizedBox(width: 57, child: label('Weight', size: 11, muted: true)),
          SizedBox(width: 54, child: label('In view', size: 11, muted: true)),
        ],
      ),
      for (final row in chart.bands)
        _Press(
          'Edit $category/${row.key}',
          () => openResource('$category/${row.key}.json'),
          tip: '${row.name}  /  ${row.key}',
          height: 24,
          padding: 0,
          fill: true,
          child: Row(
            children: [
              swatch(row.color, 10),
              const SizedBox(width: 5),
              Expanded(child: label(row.name, size: 12)),
              SizedBox(width: 57, child: label(_percent(row.weight), size: 11)),
              SizedBox(
                width: 54,
                child: label(_percent(row.share), size: 11, bold: true),
              ),
            ],
          ),
        ),
    ], gap: 2);
  }

  Widget _picks(WorldMap map, double height) {
    final sections = map.picks;
    final samples = sections.fold(0, (n, section) => n + section.samples);
    // Insets, toolbar, caption gap and the 12 px label at 1.25 line height.
    const base = 12.0 + 24 + 4 + 15;
    final headerH = base + (map.exact ? 36 : 0);
    return stack([
      Container(
        height: headerH,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: stack([
          Row(
            children: [
              Expanded(
                child: label(regionPreview ?? view, size: 15, bold: true),
              ),
              if (view == 'Regions')
                tool('Preview region', chooseRegion, height: 24, padding: 4),
              tool(
                'Hide legend',
                () => setState(() => legend = false),
                icon: ArcaneIcon.x,
                height: 24,
              ),
            ],
          ),
          label(
            map.exact
                ? 'Noise by rarity or list weight'
                : 'Offline assignment sketch',
            muted: true,
            size: 12,
          ),
          if (map.exact) _displays(),
        ], gap: 4),
      ),
      rule(),
      scroll(
        stack([
          if (sections.isEmpty) ...[
            inset(
              stack([
                label(
                  map.exact ? 'No measured picks' : 'Edit assignments',
                  bold: true,
                ),
                rowItem(
                  'Dimension regions',
                  () => openResource(pack.dimension, trail: ['regions']),
                  leading: art('regions'),
                ),
                for (final file in index.targets('regions'))
                  rowItem(
                    loadKey(file),
                    () => openResource(file),
                    leading: art('biomes'),
                  ),
              ], gap: 0),
            ),
          ],
          for (final (i, section) in sections.indexed) ...[
            if (section.key.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: rowItem(
                      section.name,
                      () => setState(() {
                        expandedRegions[section.key] =
                            !(expandedRegions[section.key] ?? i == 0);
                      }),
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          ((expandedRegions[section.key] ?? i == 0)
                              ? ArcaneIcon.chevronDown
                              : ArcaneIcon.chevronRight)(size: IconSize.xs),
                          swatch(section.color),
                        ],
                      ),
                      height: 32,
                      trailing: label(
                        _percent(section.samples / math.max(1, samples)),
                        size: 11,
                      ),
                    ),
                  ),
                  tool(
                    'Open regions/${section.key}.json',
                    () => openResource('regions/${section.key}.json'),
                    icon: ArcaneIcon.externalLink,
                  ),
                ],
              ),
            if (section.key.isEmpty || (expandedRegions[section.key] ?? i == 0))
              for (final chart in section.charts)
                inset(_pickChart(chart, section.key)),
            rule(),
          ],
        ], gap: 0),
        height - headerH - 1,
        id: 'picks-$view-$regionPreview',
      ),
    ], gap: 0);
  }

  Uint8List mapPixels(WorldMap map) =>
      showSurfaceMaterials(map, riverMaterialOverride)
          ? waterMaterialImage(map, widget.atlas)
          : map.image;

  Widget waterMaterialsBar(
    MapStats stats, bool active, void Function() toggle, {bool legend = false}
  ) {
    final rows = stats.materials.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final button = tool(
      active ? 'Show water features' : 'Show surface materials', toggle,
      icon: ArcaneIcon.palette, active: active,
      tip: 'Switch between block colors and water feature colors',
    );
    Widget item(MapEntry<String, int> row) {
      final name = words(row.key.split('[').first.replaceFirst('minecraft:', ''));
      return Row(
        mainAxisSize: legend ? MainAxisSize.max : MainAxisSize.min,
        spacing: 5,
        children: [
          blockIcon(row.key, 17),
          if (legend) Expanded(child: label(name, size: 12))
          else label(name, size: 11),
          label(_percent(row.value / stats.box.samples), size: 11, muted: legend),
        ],
      );
    }
    if (!legend) return bar([button, ...rows.map(item)], gap: 10);
    return stack([
      Row(children: [Expanded(child: group('Surface materials')), button]),
      if (rows.isEmpty) hint('No surface material in this selection.'),
      for (final row in rows) inset(item(row), x: 6, y: 2),
    ], gap: 3);
  }

  Widget mapInspector(WorldMap map, double height) {
    final stats=measured??map.visible;
    final shares = stats.shares;
    final selection=measured!=null;
    final box=stats.box,r=map.request;
    final dx=(box.x1-box.x0)*r.scale,dz=(box.z1-box.z0)*r.scale;
    final levels=stats.levels.keys.toList()..sort();
    final range=levels.isEmpty ? 0 : levels.last-levels.first+1;
    final step=math.max(1,(range/6).ceil());
    final header=selection || levels.isNotEmpty;
    final headerHeight=header ? (selection ? 68.0 : 39.0) +
        (levels.isEmpty ? 0 : 24.0+20*(range/step).ceil()) : 0.0;
    Widget summary()=>inset(stack([
      if(selection)...[
        Row(children:[
          Expanded(child:label('Selection   ·   ${box.samples} samples',bold:true,size:12)),
          tool('Clear selection',()=>setState(()=>measured=null),icon:ArcaneIcon.x,
            height:24,tip:'Clear selection · Right-click the map'),
        ]),
        label('${dx.toStringAsFixed(1)} × ${dz.toStringAsFixed(1)} blocks',size:12),
      ],
      if(levels.isNotEmpty)...[
        label('Y ${levels.first} to ${levels.last}   ·   Mean ${stats.mean.toStringAsFixed(1)}',size:12,bold:true),
        for(int low=levels.first;low<=levels.last;low+=step)
          _heightBand(stats,low,math.min(low+step-1,levels.last)),
      ],
      if(!selection) label('Drag to measure an area',size:11,muted:true),
      rule(),
    ],gap:3),y:6);
    final summarySpace=math.min(headerHeight,math.max(0.0,height-110));
    if (view == 'Rivers') {
      final (rx, rz) = map.regionAt(measured?.box);
      final byBlock = showSurfaceMaterials(map, riverMaterialOverride);
      final fractions = {
        for (final row in shares) row.subject.path: row.fraction,
      };
      return Container(
        color: paint.panel,
        height: height,
        child: scroll(
          inset(
            stack([
              if(header) summary(),
              Row(
                children: [
                  Expanded(child: group('Water features')),
                  tool(
                    'Hide legend',
                    () => setState(() => legend = false),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
              hint('Seed $worldSeed   ·   ${_percent(shares.fold<double>(0, (total, row) => total + row.fraction))} ${map.complete ? "coverage" : "so far"}'),
              if (generating) hint(activity),
              for (final subject in map.subjects.values)
                rowItem(
                  subject.name,
                  () => highlight(subject.path),
                  leading: byBlock ? null : swatch(subject.color),
                  height: 26,
                  active: highlighted == subject.path,
                  trailing: label(
                    _percent(fractions[subject.path] ?? 0),
                    size: 11,
                    muted: true,
                  ),
                ),
              if (map.visible.materials.isNotEmpty) ...[
                rule(),
                waterMaterialsBar(
                  stats, byBlock,
                  () => setState(() => riverMaterialOverride = !byBlock),
                  legend: true,
                ),
              ],
              if (!map.complete && !generating)
                hint('Partial coverage. Refresh to continue planning.'),
              if (map.request.scale > 16)
                hint('Zoom to 16 blocks per pixel or closer to see water.'),
              if (!map.exact) hint('Approximate water sketch.'),
              rule(),
              bar([
                tool('View in 3D', () => inspectRiverRegion(map, measured?.box),
                    icon: ArcaneIcon.box,
                    tip: 'Open r.$rx.$rz at the selection or map center'),
                action('Edit hydrology', () {
                  closePanel();
                  editWaterAt(pack.dimension);
                }),
                tool('Refresh water', () => renderMap(force: true), icon: ArcaneIcon.rotateCw),
              ]),
            ], gap: 4),
          ),
          height,
        ),
      );
    }
    final summaryHeight = !pickView || selection || height < 312
        ? 0.0
        : paneWidth('Map picks',(height*.53).roundToDouble(),138,height-144);
    final bottom = height - summaryHeight - summarySpace;
    final seen = <String>{}, duplicates = <String>{};
    for (final row in shares) {
      if (!seen.add(row.subject.name)) duplicates.add(row.subject.name);
    }
    return Container(
      color: paint.panel,
      height: height,
      child: stack([
        if(header) scroll(summary(),summarySpace),
        if (summaryHeight > 0) ...[
          _picks(map, summaryHeight-6),
          rowDivider('Map picks',summaryHeight,138,height-144),
        ] else rule(),
        Row(
          children: [
            Expanded(child: group('${shares.length} in ${selection ? "selection" : "view"}')),
            if (highlighted != null)
              tool('Clear highlight', () => highlight(null)),
            if (summaryHeight == 0)
              tool(
                'Hide legend',
                () => setState(() => legend = false),
                icon: ArcaneIcon.x,
              ),
          ],
        ),
        if (shares.isEmpty)
          if(levels.isEmpty) inset(hint('No labeled samples in this area.'))
          else const SizedBox.shrink()
        else ...[
          ListView.builder(
            height: math.max(24.0, bottom - 61),
            itemExtent: 26,
            itemCount: shares.length,
            key: ValueKey('legend-$view-$regionPreview'),
            itemBuilder: (_, i) {
              final entry = shares[i].subject;
              return Row(
                children: [
                  Expanded(
                    child: rowItem(
                      entry.name,
                      () => highlight(entry.path),
                      active: highlighted == entry.path,
                      leading: swatch(entry.color),
                      height: 26,
                      text: duplicates.contains(entry.name)
                          ? '${entry.name} (${loadKey(entry.path)})'
                          : null,
                      trailing: label(
                        _percent(shares[i].fraction),
                        size: 11,
                        muted: true,
                      ),
                      tip: entry.path,
                    ),
                  ),
                  if (pack.files.containsKey(entry.path))
                    tool(
                      'Edit ${entry.path}',
                      () => openResource(entry.path),
                      icon: ArcaneIcon.pencil,
                      height: 24,
                    ),
                ],
              );
            },
          ),
          inset(
            label(selection ? 'Right-click to clear' : 'Drag to measure   ·   Middle-drag to pan', size: 11, muted: true),
            y: 7,
          ),
        ],
      ], gap: 0),
    );
  }

  Widget _heightBand(MapStats stats,int low,int high) {
    int count=0;
    for(int y=low;y<=high;y++) {
      count+=stats.levels[y]??0;
    }
    final fraction=count/stats.box.samples;
    return SizedBox(height:17,child:Row(children:[
      SizedBox(width:83,child:label(low==high?'Y $low':'$low – $high',mono:true,size:11)),
      Expanded(child:LayoutBuilder(builder:(_,bounds)=>Stack(children:[
        Container(width:bounds.maxWidth,height:6,color:paint.divider),
        if(fraction>0) Container(width:bounds.maxWidth*fraction,height:6,color:paint.accent),
      ]))),
      const SizedBox(width:8),
      SizedBox(width:46,child:label(_percent(fraction),size:11)),
    ]));
  }
}
