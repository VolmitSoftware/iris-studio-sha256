part of 'studio.dart';

class _Comparison {
  String left = '', right = '';
  final index = [0, 0];
  final samples = <String, Model>{};
  final exact = <String, List<Model>>{};
  Pack? source;
  (String, String)? requested;
  late final stats =
      Expando<({String dimensions, Map<String, int> materials})>();

  void invalidate() {
    requested = null;
    samples.clear();
    exact.clear();
    source = null;
  }

  int count(Pack pack, String file) {
    if (file.endsWith('.iob')) return 1;
    if (exact[file] case final models?) return models.length;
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

  void loadComparison(_Comparison c) {
    final pair = (c.left, c.right);
    if (!canSampleTools || c.requested == pair) return;
    c.requested = pair;
    final missing = {c.left, c.right}
        .where(
          (file) =>
              file.startsWith('procedural/') && !c.exact.containsKey(file),
        )
        .toList();
    if (missing.isEmpty) return;
    final source = pack;
    bool current() =>
        mounted &&
        tab == 'Tool' &&
        view == 'Compare objects' &&
        comparison == c &&
        c.requested == pair &&
        history?.current == source;
    // Paint the sketch first. Only procedural models need the engine.
    Timer.run(() {
      if (!current() || !canSampleTools) return;
      generateView<Map<String, List<Model>>>(
        (report) async {
          final id = _requestId;
          final result = <String, List<Model>>{};
          for (final file in missing) {
            final models = await sampleModels(file, report);
            if (id != _requestId || !current()) throw const PreviewCancelled();
            if (models.isEmpty) throw FormatException('No variants in $file');
            result[file] = models;
          }
          return result;
        },
        (data) {
          if (current()) c.exact.addAll(data);
        },
      );
    });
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
    loadComparison(c);
    final matched = <String, List<int>>{};
    final available = math.max(2.0, w - 6);
    final minWidth = math.min(262.0, available / 2);
    final left = paneWidth(
      'Comparison sides',
      available / 2,
      minWidth,
      available - minWidth,
    );
    final rows = math.max(2.0, h - 6);
    final minHeight = math.min(210.0, rows * .65);
    final maxHeight = math.max(minHeight, rows - 100);
    final top = paneWidth(
      'Comparison previews',
      rows / 2,
      minHeight,
      maxHeight,
    );
    final height = math.max(1.0, top - 72);

    void swap() {
      final first = c.index.first;
      c.index[0] = c.index[1];
      c.index[1] = first;
      final right = c.right;
      c.right = c.left;
      c.left = right;
      selectToolFile(right);
    }

    Widget side(int i, String file, double width) {
      final name = i == 0 ? 'Left' : 'Right';
      final isProc = file.startsWith('procedural/');
      final header = Container(
        height: 38,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Row(
          children: [
            Expanded(
              child: rowItem(
                '$name model',
                () => selectAsset('$name model', candidates, file, (f) {
                  if (file == f) return;
                  if (i == 0) {
                    selectToolFile(f);
                  } else {
                    if (generating) cancelGeneration();
                    setState(() {
                      viewError = '';
                      c.right = f;
                      c.index[1] = 0;
                    });
                  }
                }),
                text: loadKey(file),
                leading: width > 218 ? fileIcon(file) : null,
                tip: file,
                trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
              ),
            ),
            tool(
              'Open $name model',
              () => openResource(file, section: 'Design'),
              icon: ArcaneIcon.externalLink,
            ),
            if (i == 0)
              tool('Swap sides', swap, icon: ArcaneIcon.arrowLeftRight),
          ],
        ),
      );
      Widget body, footer;
      try {
        final count = c.count(pack, file);
        final no = c.index[i] = c.index[i].clamp(0, count - 1);
        final model =
            c.exact[file]?.elementAtOrNull(no) ??
            c.samples.putIfAbsent('$file#$no', () => modelSample(file, no));
        final info = c.stats[model] ??= (() {
          final box = model.size;
          return (
            dimensions: '${box.width} × ${box.height} × ${box.depth}',
            materials: model.materials,
          );
        })();
        for (final e in info.materials.entries) {
          matched.putIfAbsent(e.key, () => [0, 0])[i] = e.value;
        }
        body = objectViewport(
          model,
          height,
          '$name comparison',
          file,
          variant: no,
        );
        final kind = !isProc
            ? 'IOB'
            : c.exact.containsKey(file)
            ? 'Iris'
            : 'Sketch';
        final summary =
            '${info.dimensions}   ·   ${model.voxels.length} blocks';
        footer = Row(
          spacing: 4,
          children: [
            if (isProc) ...[
              tool(
                '$name previous',
                no == 0 ? null : () => setState(() => c.index[i]--),
                icon: ArcaneIcon.chevronLeft,
                padding: 3,
              ),
              label('#$no', size: 12, mono: true),
              tool(
                '$name next',
                no + 1 >= count ? null : () => setState(() => c.index[i]++),
                icon: ArcaneIcon.chevronRight,
                padding: 3,
              ),
            ],
            Expanded(
              child: Tooltip(
                message: summary,
                child: label(
                  width < (isProc ? 310 : 220)
                      ? '${model.voxels.length} blocks'
                      : summary,
                  size: 12,
                  muted: true,
                ),
              ),
            ),
            label(kind, size: 11, muted: true),
          ],
        );
      } on FormatException catch (error) {
        body = Center(child: inset(hint(error.message)));
        footer = hint('Unavailable');
      }
      return SizedBox(
        width: width,
        height: top,
        child: stack([
          header,
          rule(),
          SizedBox(height: height, child: body),
          rule(),
          Container(
            height: 32,
            color: paint.panel,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: footer,
          ),
        ], gap: 0),
      );
    }

    final previews = Row(
      children: [
        side(0, c.left, left),
        paneDivider(
          'Comparison sides',
          left,
          top,
          minWidth,
          available - minWidth,
          left: true,
        ),
        side(1, c.right, available - left),
      ],
    );
    final blocks = matched.entries.toList()
      ..sort(
        (a, b) => (b.value.first + b.value.last).compareTo(
          a.value.first + a.value.last,
        ),
      );
    final column = (w * .115).clamp(56.0, 108.0);
    Widget cell(String text, {bool title = false, bool muted = false}) =>
        Container(
          width: column,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 12),
          child: label(text, size: 12, bold: title, mono: !title, muted: muted),
        );
    return stack([
      previews,
      rowDivider('Comparison previews', top, minHeight, maxHeight),
      Container(
        height: 32,
        color: paint.panel,
        child: Row(
          children: [
            const SizedBox(width: 10),
            Expanded(
              child: label(
                '${blocks.length} block states',
                bold: true,
                size: 12,
              ),
            ),
            if (viewError.isNotEmpty)
              Expanded(
                child: Tooltip(
                  message: viewError,
                  child: label(
                    viewError,
                    size: 12,
                    color: const Color(0xffef636f),
                  ),
                ),
              ),
            for (final title in ['Left', 'Right', 'Change'])
              cell(title, title: true),
          ],
        ),
      ),
      rule(),
      ListView.builder(
        key: ValueKey((c.left, c.right, c.index.first, c.index.last)),
        height: math.max(1, rows - top - 33),
        itemExtent: 32,
        itemCount: blocks.length,
        itemBuilder: (_, i) {
          final entry = blocks[i];
          final delta = entry.value[1] - entry.value[0];
          return Container(
            color: i.isOdd ? paint.stripe : paint.editor,
            child: Row(
              children: [
                Expanded(
                  child: rowItem(
                    entry.key,
                    () => inspectBlock(entry.key),
                    leading: blockIcon(entry.key, 24),
                    tip: entry.key,
                    height: 32,
                  ),
                ),
                for (final n in entry.value) cell('$n'),
                cell('${delta > 0 ? "+" : ""}$delta', muted: delta == 0),
              ],
            ),
          );
        },
      ),
    ], gap: 0);
  }
}
