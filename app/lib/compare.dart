part of 'studio.dart';

class _Comparison {
  String left = '', right = '';
  final index = [0, 0];
  final samples = <String, Model>{};
  final images = <String, Uint8List>{};
  final exact = <String, List<Model>>{};
  Pack? source;
  int rotation = 0;
  void invalidate() {
    images.clear();
    samples.clear();
    exact.clear();
    source = null;
  }

  int count(Pack pack, String file) {
    if (file.endsWith('.iob')) return 1;
    final n = pack.read(file)['variants'];
    return n is int ? n.clamp(1, 64) : 6;
  }
}

extension _Compare on _Studio {
  Model modelSample(String file, int variant) {
    if (file.endsWith('.iob')) return objectUI.fixed(pack.files[file]!).model;
    final doc = pack.read(file), recipe = Recipe(doc);
    if (recipe.issues.isNotEmpty) {
      throw FormatException('$file · ${recipe.issues.first}');
    }
    final seed = doc['seed'];
    return Growth(pack, recipe, seed is int ? seed : 1337, variant).model();
  }

  Widget objectCompare(double w, double h) {
    final c = comparison;
    if (c.source != pack) {
      c.invalidate();
      c.source = pack;
    }
    final candidates = toolFiles;
    if (c.left != path) {
      c.left = path;
      c.index[0] = 0;
    }
    if (!candidates.contains(c.right)) {
      c.right = candidates.firstWhere(
        (f) => Schemas.forPath(f) != fileType,
        orElse: () =>
            candidates.firstWhere((f) => f != path, orElse: () => path),
      );
      c.index[1] = c.left == c.right ? 1 : 0;
    }
    final matched = <String, List<int>>{};
    final sides = <Widget>[];
    final compact = w < 690;
    final items = [c.left, c.right];
    for (final (i, file) in items.indexed) {
      try {
        final name = i == 0 ? 'Left' : 'Right';
        final isProc = file.startsWith('procedural/');
        final count = c.count(pack, file);
        final no = c.index[i] = c.index[i].clamp(0, count - 1);
        final model =
            c.exact[file]?.elementAtOrNull(no) ??
            c.samples.putIfAbsent('$file#$no', () => modelSample(file, no));
        final box = model.size;
        final id = '$file#$no:${c.rotation % 4}';
        if (c.images.length > 12) c.images.clear();
        final picture = c.images.putIfAbsent(
          id,
          () => model.render(widget.atlas, angle: c.rotation, pixels: 540),
        );
        for (final e in model.materials.entries) {
          matched.putIfAbsent(e.key, () => [0, 0])[i] = e.value;
        }
        sides.add(
          Container(
            color: paint.panel,
            child: inset(
              stack([
                Row(
                  spacing: 4,
                  children: [
                    Expanded(
                      child: rowItem(
                        '$name model',
                        () => selectAsset('$name model', candidates, file, (f) {
                          if (i == 0) {
                            selectToolFile(f);
                          } else {
                            setState(() {
                              c.right = f;
                              c.index[1] = 0;
                            });
                          }
                        }),
                        text: loadKey(file),
                        leading: fileIcon(file),
                        tip: file,
                        trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
                      ),
                    ),
                    tool(
                      'Open $name model',
                      () => openResource(file, section: 'Design'),
                      icon: ArcaneIcon.externalLink,
                    ),
                  ],
                ),
                Image.memory(
                  picture,
                  alt: '$name comparison',
                  height: math.min(h * .44, compact ? 265.0 : 420.0),
                  fillWidth: true,
                ),
                bar([
                  if (isProc) ...[
                    tool(
                      '$name previous',
                      no <= 0 ? null : () => setState(() => c.index[i]--),
                      icon: ArcaneIcon.chevronLeft,
                    ),
                    label('#$no / $count', size: 11),
                    tool(
                      '$name next',
                      no + 1 >= count
                          ? null
                          : () => setState(() => c.index[i]++),
                      icon: ArcaneIcon.chevronRight,
                    ),
                  ],
                  label(
                    '${box.width} × ${box.height} × ${box.depth}',
                    muted: true,
                    size: 12,
                  ),
                  label('${model.voxels.length} blocks', size: 12),
                  label(
                    isProc
                        ? (c.exact.containsKey(file) ? 'Iris' : 'Sketch')
                        : 'IOB',
                    muted: true,
                    size: 11,
                  ),
                ], gap: 9),
              ], gap: 6),
              x: 8,
              y: 8,
            ),
          ),
        );
      } on FormatException catch (error) {
        sides.add(inset(hint(error.message)));
      }
    }
    final blocks = matched.entries.toList()
      ..sort(
        (a, b) => (b.value.first + b.value.last).compareTo(
          a.value.first + a.value.last,
        ),
      );
    return scroll(
      inset(
        stack([
          bar([
            heading('Compare objects'),
            tool('Rotate both', () => setState(() => c.rotation++)),
            tool('Swap sides', () {
              final right = c.right;
              c.right = c.left;
              final first = c.index.first;
              c.index[0] = c.index[1];
              c.index[1] = first;
              c.left = right;
              selectToolFile(right);
            }),
            if (host.hasEngine)
              tool(
                'Render with Iris',
                generating
                    ? null
                    : () {
                        generateView<Map<String, List<Model>>>(
                          (report) async {
                            final source = pack;
                            final result = <String, List<Model>>{};
                            for (final file in items.toSet()) {
                              result[file] = await host.models(
                                source,
                                referenceKey('objects', file),
                                report: report,
                              );
                              if (history?.current != source ||
                                  view != 'Compare objects') {
                                throw const PreviewCancelled();
                              }
                            }
                            return result;
                          },
                          (data) {
                            c.exact.addAll(data);
                            c.images.clear();
                          },
                        );
                      },
              ),
          ]),
          if (viewError.isNotEmpty) hint(viewError),
          if (compact)
            ...sides
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [for (final side in sides) Expanded(child: side)],
            ),
          Row(
            children: [
              Expanded(child: heading('${blocks.length} block states')),
              for (final title in ['Left', 'Right', 'Change'])
                SizedBox(width: 65, child: hint(title)),
            ],
          ),
          rule(),
          for (final entry in blocks)
            Row(
              spacing: 0,
              children: [
                Expanded(
                  child: rowItem(
                    entry.key,
                    () => inspectBlock(entry.key),
                    leading: blockIcon(entry.key, 27),
                    tip: entry.key,
                    height: 32,
                  ),
                ),
                for (final count in entry.value)
                  SizedBox(
                    width: 65,
                    child: label('$count', mono: true, size: 12),
                  ),
                SizedBox(
                  width: 65,
                  child: label(
                    '${entry.value[1] > entry.value[0] ? "+" : ""}${entry.value[1] - entry.value[0]}',
                    mono: true,
                    size: 12,
                    muted: entry.value[1] == entry.value[0],
                  ),
                ),
              ],
            ),
        ], gap: 5),
      ),
      h,
      id: 'compare-$path',
    );
  }
}
