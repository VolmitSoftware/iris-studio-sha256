part of 'studio.dart';

extension _ExportEditor on _Studio {
  Widget issueIndicator() {
    final errors = index.exportErrors.length;
    final count = index.warnings.length -
        ignoredWarnings.where(index.warnings.contains).length;
    if (errors == 0 && count == 0) return const SizedBox.shrink();
    return _Press('Project issues', reviewIssues,
      tip: '$errors errors · $count warnings',
      padding: 6,
      child: issueIcon(errors != 0),
    );
  }

  Widget issueIcon(bool error) => Icon.catalogue(
    error ? ArcaneIcon.octagonAlert : ArcaneIcon.triangleAlert,
    size: IconSize.sm,
    tint: error ? Color(dark ? 0xffff7777 : 0xffb52525)
        : Color(dark ? 0xffedbe56 : 0xff885600),
  );

  void reviewIssues() {
    var term = '';
    var showIgnored = false;
    panel('Project issues', (w, h) {
      final errors = index.exportErrors;
      final warnings = index.warnings;
      final ignored = warnings.where(ignoredWarnings.contains).length;
      final rows = [
        ...errors,
        ...warnings.where((s) => showIgnored || !ignoredWarnings.contains(s)),
      ].where((s) => s.toLowerCase().contains(term.toLowerCase())).toList();
      return stack([
        searchBox('Filter results', term, (s) => setState(() => term = s)),
        bar([
          label('${errors.length} errors · ${warnings.length - ignored} warnings'),
          if (ignored > 0)
            tool(showIgnored ? 'Hide ignored' : 'Show ignored ($ignored)',
              () => setState(() => showIgnored = !showIgnored)),
        ]),
        if (rows.isEmpty)
          hint(term.isEmpty ? 'No active issues.' : 'No matching issues.')
        else
          ListView.builder(
            key: ValueKey((term, showIgnored, ignored)),
            height: math.max(32, h - 112),
            itemCount: rows.length,
            itemExtent: 34,
            itemBuilder: (_, i) {
              final detail = rows[i];
              final error = errors.contains(detail);
              final ignored = ignoredWarnings.contains(detail);
              return Row(spacing: 5, children: [
                issueIcon(error),
                Expanded(child: healthRow(detail)),
                if (!error)
                  tool(ignored ? 'Restore warning' : 'Ignore warning', () => setState(() {
                    if (!ignoredWarnings.remove(detail)) ignoredWarnings.add(detail);
                  }), icon: ignored ? ArcaneIcon.undo2 : ArcaneIcon.eyeOff,
                    tip: ignored ? 'Restore warning' : 'Ignore warning for this session'),
              ]);
            },
          ),
      ]);
    });
  }

  Widget healthRow(String detail) {
    final link = index.broken[detail];
    final location = index.locations[detail];
    final end = detail.indexOf('.json');
    final path =
        link?.from ??
        location?.file ??
        (end < 0
            ? ''
            : detail.substring(0, end + 5).replaceFirst('Cannot read ', ''));
    final exists = pack.files.containsKey(path);
    final trail = link?.trail ?? location?.trail ?? [];
    final row = rowItem(
      detail,
      exists
          ? () {
              closePanel();
              if (pack.health.heightIssues[detail] case final dimension?) {
                editBuildLimits(dimension);
                return;
              }
              openResource(
                path,
                trail: trail.isEmpty
                    ? []
                    : trail.take(trail.length - 1).toList(),
              );
              if (trail.lastOrNull is String) {
                setState(() => selectedKey = filter = trail.last);
              }
            }
          : () => panel(
              'Issue',
              (w, h) => scroll(label(detail, wrap: true, selectable: true), h),
            ),
      leading: exists ? fileIcon(path) : ArcaneIcon.info(size: IconSize.sm),
      tip: detail,
      trailing: exists ? ArcaneIcon.externalLink(size: IconSize.xs) : null,
    );
    if (link == null) return row;
    return Row(
      children: [
        Expanded(child: row),
        tool('Repair', () => repairReference(link), tip: 'Repair ${link.to}'),
      ],
    );
  }

  void repairReference(Link issue) {
    final source = index;
    final matches = source.matchingIssues(issue);
    final targets = source.targets(issue.type).toList();
    final folder = Schemas.forPath(issue.to);
    final key = loadKey(issue.to).replaceFirst(RegExp('^snippet/[^/]+/'), '');
    var all = false;
    String? replacement;
    void review() => panel('Repair reference', (w, h) {
      final edits = all ? matches : [issue];
      return scroll(
        stack([
          heading('Missing resource'),
          label(issue.to, mono: true, wrap: true),
          if (matches.length > 1)
            Checkbox(
              label: 'Update all ${matches.length} matching references',
              value: all,
              onChanged: (v) => setState(() => all = v),
            ),
          group('Used by'),
          for (final e in edits.take(12))
            label(
              '${e.from}   /   ${e.trail.map((s) => s is int ? "#${s + 1}" : s).join(" › ")}',
              wrap: true,
            ),
          if (edits.length > 12)
            hint('And ${edits.length - 12} more references'),
          rule(),
          if (replacement != null) ...[
            group('Replacement'),
            label(replacement!, mono: true, wrap: true),
            hint('Undo restores the original references in one step.'),
          ],
          bar([
            if (replacement != null)
              action('Apply replacement', () {
                closePanel();
                if (pack != source.pack) {
                  setState(
                    () => message =
                        'The draft changed. Review the current issues.',
                  );
                  return;
                }
                final next = source.repair(issue, replacement!, all: all);
                change(() => history!.edit(next));
              }, primary: true),
            if (targets.isNotEmpty)
              action(
                'Choose replacement',
                () => selectAsset(
                  'Replacement resource',
                  targets,
                  replacement ?? '',
                  (file) {
                    replacement = file;
                    review();
                  },
                ),
                primary: replacement == null,
              ),
            action(
              'Create missing resource',
              () => newResource(type: folder, suggestedKey: key),
            ),
            action('Cancel', closePanel),
          ]),
          hint(
            'Creating the missing file at its original key restores every reference to that key.',
          ),
        ], gap: 9),
        h,
      );
    });
    review();
  }

  void reviewHealth(String title, Iterable<String> entries) {
    String term = '';
    panel(title, (w, h) {
      final matches = entries
          .where((s) => s.toLowerCase().contains(term.toLowerCase()))
          .toList();
      return stack([
        searchBox('Filter results', term, (s) => setState(() => term = s)),
        hint(
          matches.isEmpty
              ? 'No matches. Clear the filter to see every issue.'
              : '${matches.length} results. Select a file to inspect its settings.',
        ),
        if (matches.isNotEmpty)
          ListView.builder(
            key: ValueKey('health-$term'),
            height: math.max(32, h - 103),
            itemCount: matches.length,
            itemExtent: 30,
            itemBuilder: (_, i) => healthRow(matches[i]),
          ),
      ]);
    });
  }

  void gitExport() {
    final source = pack;
    panel(
      'Git handoff',
      (w, h) => scroll(
        stack([
          heading('${source.key}.bundle'),
          hint(
            'Create a local Git bundle with ${source.files.length} files at the repository root. It contains one snapshot on main, committed as Iris Studio <studio@localhost>. Draft history stays on this device.',
          ),
          label(
            'git clone ${source.key}.bundle ${source.key}',
            mono: true,
            selectable: true,
            wrap: true,
          ),
          hint(
            'Run this command in the download folder to create a new working copy. No remote service is contacted.',
          ),
          bar([
            action(
              'Save Git bundle',
              busy
                  ? null
                  : () => run(() async {
                      final bytes = gitHandoff(source);
                      if (await host.save('${source.key}.bundle', bytes) &&
                          mounted) {
                        closePanel();
                      }
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }

  Widget nativeExports(bool ready) => stack([
    rule(),
    heading('Build with Iris'),
    hint(
      'The local engine validates a temporary copy. Review diagnostics before saving the result.',
    ),
    bar([
      action(
        'Validate with Iris',
        generating
            ? null
            : () => buildExport(const ExportRequest(ExportKind.validate)),
      ),
      action(
        'Compile .iris',
        !ready || generating ? null : () => configureBuild(false),
      ),
      action(
        'Minecraft datapack',
        !ready || generating ? null : () => configureBuild(true),
      ),
    ]),
    if (viewError.isNotEmpty) Text(viewError, color: TextColor.error),
  ]);

  void regionScreenshot() {
    final session = explorer ??= LiveRegion(host, refresh, noise: noiseAtlas);
    panel('Region screenshot', (width, height) {
      session.follow(pack, seed, cx, cz, link: previewLink);
      final input = session.input!;
      final region = 'r.${input.x ~/ 32}.${input.z ~/ 32}';
      final area = session.area;
      final size = math.max(96.0, height - 96);
      return stack([
        bar([
          label(region, bold: true),
          hint('Seed ${input.seed}   ·   512 × 512 blocks'),
          hint(session.error ?? session.status),
          if (session.error != null)
            action('Retry', () => setState(() => session.follow(
              pack, seed, cx, cz, link: previewLink, force: true,
            ))),
        ]),
        if (area == null)
          _RegionLoader(session.status, size, failed: session.error != null)
        else
          _TerrainView(
            area: area,
            atlas: widget.atlas,
            height: size,
            caption: '',
            live: session,
            example: false,
            save: (bytes) => run(() async {
              if (!session.ready || session.input != input) {
                throw const FormatException('Wait for the current region to finish.');
              }
              await host.save('${input.pack.key}-${input.seed}-$region.png', bytes);
            }),
          ),
      ]);
    });
  }

  void configureBuild(bool datapack) {
    bool minify = true, objects = true;
    String version = '26.4.1', mode = 'overworld', namespace = 'iris_export';
    final source = datapack ? pack : distributionFiles(index);
    panel(datapack ? 'Minecraft datapack' : 'Compile .iris', (w, h) {
      final valid = identifier.hasMatch(namespace);
      return scroll(
        stack([
          if (datapack) ...[
            group('Target version'),
            bar([
              for (final v in ['26.4.1', '26.3'])
                tool(
                  v,
                  () => setState(() => version = v),
                  active: v == version,
                ),
            ]),
            group('World type'),
            bar([
              for (final v in ['overworld', 'dimension', 'preset'])
                tool(
                  words(v),
                  () => setState(() => mode = v),
                  active: v == mode,
                ),
            ]),
            hint(switch (mode) {
              'overworld' =>
                'Use the generated terrain in the Overworld of a new world.',
              'dimension' => 'Add a separate dimension to a world. Use its namespace and key to reach it.',
              _ => 'Add a selectable world preset for new worlds.',
            }),
            TextInput(
              label: 'Namespace',
              value: namespace,
              onChanged: (s) => setState(() => namespace = s),
            ),
            if (!valid)
              hint('Use lowercase letters, numbers, underscores or hyphens.'),
            _switch(
              label: 'Include objects',
              value: objects,
              onChanged: (v) => setState(() => objects = v),
            ),
            hint(
              'Vanilla generation differs from Iris. The exporter reports unsupported features, including active tunnel and cavern designs.',
            ),
          ] else ...[
            heading('${source.key}.iris'),
            hint(
              '${source.files.length} resource files selected from ${pack.files.length}. Includes linked resources, snippets and libraries with indirect lookups. Keeps original object keys.',
            ),
            _switch(
              label: 'Minify JSON',
              value: minify,
              onChanged: (v) => setState(() => minify = v),
            ),
            hint(
              'Iris validates the selected source and the unpacked archive. Use Save ZIP to keep all authoring files.',
            ),
          ],
          bar([
            action(
              'Build and review',
              valid
                  ? () {
                      closePanel();
                      buildExport(
                        ExportRequest(
                          datapack ? ExportKind.datapack : ExportKind.package,
                          minify: minify,
                          objects: objects,
                          version: version,
                          mode: mode,
                          namespace: namespace,
                        ),
                        source: source,
                      );
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  void buildExport(ExportRequest request, {Pack? source}) {
    final input = source ?? pack;
    generateView((report) => host.prepareExport(input, request, report: report), (
      result,
    ) {
      final product = result.product;
      final name = request.filename(input.key);
      final errors = result.errors;
      final diagnostics = [
        ...errors,
        ...result.warnings,
        for (final row in result.diagnostics)
          '${row["severity"]}   ${row["limit"]}   ${row["resource"]}\n${row["message"]}',
      ];
      var limit = 24;
      panel(
        'Iris report',
        (w, h) => scroll(
          stack([
            heading(
              errors.isNotEmpty
                  ? 'Build stopped'
                  : product == null
                  ? 'Iris validation passed'
                  : name,
            ),
            if (product != null)
              hint(
                '${result.report["entries"]} archive entries   ·   ${product.length} bytes',
              ),
            hint(
              '${errors.length} blocking errors   ·   ${result.warnings.length} validation warnings   ·   ${result.diagnostics.length} exporter messages',
            ),
            for (final (i, line) in diagnostics.take(limit).indexed)
              label(
                line,
                color: i < errors.length ? const Color(0xffed6767) : null,
                wrap: true,
                selectable: true,
                size: 12,
              ),
            if (diagnostics.length > limit)
              action('Show more messages', () => setState(() => limit += 24)),
            bar([
              if (product != null)
                action(
                  'Save $name',
                  busy
                      ? null
                      : () => run(() async {
                          if (await host.save(name, product) && mounted) {
                            closePanel();
                          }
                        }),
                  primary: true,
                ),
              action(
                'Save report',
                () => run(() async {
                  await host.save(
                    '${input.key}-report.json',
                    encodeDocument(result.report),
                  );
                }),
              ),
              action('Close', closePanel),
            ]),
          ]),
          h,
          id: 'export-review',
        ),
      );
    });
  }
}
