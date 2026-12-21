import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart';

import 'atlas.dart';
import 'creation.dart';
import 'components.dart';
import 'host.dart';
import 'pack.dart';
import 'preview.dart';
import 'schema.dart';

part 'wizard.dart';
part 'lab.dart';
part 'assistants.dart';
part 'editor.dart';

const _theme = ArcaneTheme(
  'Iris',
  columns: ArcaneTheme.grid,
  radius: 7,
  darkColors: Palette(
    0xff101518,
    0xff192125,
    0xffedf4f3,
    0xffa6b9bb,
    0xffa3e6b6,
    0xff102019,
  ),
);

Widget title(String s) => Text(
  s,
  size: FontSize.xl3,
  weight: FontWeight.bold,
  letterSpacing: LetterSpacing.tight,
  heading: true,
);
Widget heading(String s) =>
    Text(s, size: FontSize.lg, weight: FontWeight.w600, heading: true);
Widget hint(String s) => Text(s, muted: true, size: FontSize.sm);
Widget stack(List<Widget> children, {double gap = 14}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: gap,
  children: children,
);
Widget bar(List<Widget> children) => Wrap(
  spacing: 8,
  runSpacing: 8,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);
Widget action(
  String label,
  void Function()? onTap, {
  bool primary = false,
  bool quiet = false,
}) => Button(
  label: label,
  disabled: onTap == null,
  onPressed: onTap,
  variant: primary
      ? ButtonVariant.primary
      : quiet
      ? ButtonVariant.ghost
      : ButtonVariant.outline,
);

class Studio extends StatefulWidget {
  final Atlas atlas;
  final Schemas schemas;
  final StudioHost host;
  const Studio(this.atlas, this.schemas, this.host, {super.key});
  @override
  State<Studio> createState() => _Studio();
}

class _Studio extends State<Studio> {
  StudioHost get host => widget.host;
  late final landscape = Landscape(widget.atlas);
  final thumbnails = <Foundation, Uint8List>{};
  final recent = <String, String>{};
  var message = '',
      draftId = '',
      query = '',
      blockQuery = '',
      selectedBlock = 'grass_block';
  bool editState = false;
  var busy = false, advanced = false;
  var placementQuery = '';
  var tab = 'Overview', path = '', resourceType = 'biomes', newKey = '';
  final crumbs = <dynamic>[];
  final state = <String, String>{};
  int page = 0, step = 0, seed = 1337, cx = 0, cz = 0;
  int? cut;
  Chunk? chunk;
  Uint8List? picture;
  Creation? draft;
  String region = '', biome = '';
  Foundation biomePreset = Foundation.overworld;
  History? history;
  List<Model> models = [];
  String galleryPath = '';
  Uint8List? objectImage;
  int modelIndex = 0, angle = 0;
  double progress = 1;
  Timer? replay;

  @override
  void dispose() {
    replay?.cancel();
    super.dispose();
  }

  Pack get pack => history!.current;
  void Function(String)? choose;
  Future<void> saving = Future.value();
  final invalid = <String>{};
  final numbers = <String, String>{};

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final value = await host.read('recent');
      if (value != null && mounted) {
        final stored = Map<String, String>.from(jsonDecode(value));
        setState(() => recent.addAll(stored));
      }
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Could not read the local draft list.');
      }
    }
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await work();
    } catch (e) {
      message = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void persist() {
    final snapshot = pack, id = draftId;
    saving = saving
        .then((_) async {
          await host.write(id, base64Encode(snapshot.zip()));
          recent.remove(id);
          final label =
              '${snapshot.key}  ·  ${DateTime.now().toLocal().toString().substring(0, 16)}';
          recent[id] = label;
          await host.write('recent', jsonEncode(recent));
          if (mounted) setState(() {});
        })
        .catchError((Object e) {
          if (mounted) {
            setState(
              () => message =
                  'Draft save failed. Export a ZIP to keep your work. $e',
            );
          }
        });
  }

  void load(Pack input, [String? id]) {
    invalid.clear();
    numbers.clear();
    placementQuery = '';
    newKey = '';
    draft = null;
    history = History(input);
    draftId = id ?? 'pack-${DateTime.now().microsecondsSinceEpoch}';
    tab = 'Overview';
    query = '';
    path = '';
    crumbs.clear();
    picture = null;
    models = [];
    galleryPath = '';
    replay?.cancel();
    chunk = null;
    if (id == null) persist();
  }

  void change(void Function() edit) {
    setState(() {
      edit();
      models = [];
      galleryPath = '';
      replay?.cancel();
      chunk = null;
      picture = null;
      message = '';
    });
    persist();
  }

  void browse(
    void Function(String) done, [
    String block = 'grass_block',
    Map<String, String>? data,
  ]) {
    setState(() {
      editState = data != null || draft == null && history == null;
      choose = done;
      selectedBlock = block.split(':').last;
      if (!widget.atlas.blocks.contains(selectedBlock)) {
        selectedBlock = 'grass_block';
      }
      blockQuery = '';
      page = 0;
      state
        ..clear()
        ..addAll(data ?? {});
    });
  }

  void start(Foundation template) => setState(() {
    draft = Creation(template);
    step = 0;
    invalid.clear();
    numbers.clear();
    message = '';
    region = '';
    biome = '';
  });

  Widget welcome(double width) {
    final count = width > 850
        ? 3
        : width > 530
        ? 2
        : 1;
    final size = (width - (count - 1) * 14) / count;
    return stack([
      title('Iris Studio'),
      bar([
        action(
          'Create dimension',
          () => start(Foundation.blank),
          primary: true,
        ),
        for (final folder in [true, false])
          action(
            folder ? 'Open folder' : 'Open ZIP',
            () => run(() async {
              final input = await host.open(folder: folder);
              if (input != null) load(input);
            }),
          ),
        action('Browse blocks', () => browse((_) {}), quiet: true),
      ]),
      const SizedBox(height: 6),
      heading('Start from a template'),
      Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [
          for (final type in Foundation.values)
            SizedBox(
              width: size,
              child: Card(
                fillWidth: true,
                ariaLabel: type.title,
                onTap: () => start(type),
                padding: const EdgeInsets.all(16),
                child: stack([
                  Image.memory(
                    thumbnails.putIfAbsent(
                      type,
                      () => landscape.diagram(Creation(type)),
                    ),
                    alt: '${type.title} cross-section',
                    height: 136,
                    fillWidth: true,
                  ),
                  Text(type.title, weight: FontWeight.w600),
                  hint(
                    type == Foundation.blank
                        ? 'Four starter resources'
                        : '${type.surface.replaceAll('_', ' ')}  ·  ${type.low} to ${type.high} relative to sea level',
                  ),
                ], gap: 6),
              ),
            ),
        ],
      ),
      heading('Recent projects'),
      if (recent.isEmpty)
        hint('Open or create a dimension to keep a draft on this device.'),
      for (final entry in recent.entries.toList().reversed)
        bar([
          action(
            entry.value,
            () => run(() async {
              await saving;
              final bytes = await host.read(entry.key);
              if (bytes == null) throw StateError('Draft is missing');
              load(Pack.unzip(base64Decode(bytes)), entry.key);
            }),
          ),
          action(
            'Duplicate',
            () => run(() async {
              await saving;
              load(Pack.unzip(base64Decode((await host.read(entry.key))!)));
            }),
            quiet: true,
          ),
        ]),
    ], gap: 18);
  }

  Widget blocks() {
    final atlas = widget.atlas;
    final matches = atlas.blocks
        .where((s) => s.contains(blockQuery.toLowerCase().replaceAll(' ', '_')))
        .toList();
    return stack([
      bar([
        action('Back', () => setState(() => choose = null)),
        heading('VolmitAtlas'),
        hint('${matches.length} blocks'),
      ]),
      TextInput(
        label: 'Find a block',
        value: blockQuery,
        onChanged: (v) => setState(() {
          blockQuery = v;
          page = 0;
        }),
      ),
      bar([
        Image.memory(
          atlas.icon(selectedBlock, state),
          alt: selectedBlock,
          width: 84,
          height: 84,
        ),
        heading(selectedBlock),
        if (draft != null || history != null)
          action('Use block', () {
            final callback = choose!;
            setState(() => choose = null);
            callback(selectedBlock);
          }, primary: true),
      ]),
      if (editState)
        for (final e in atlas.properties(selectedBlock).entries)
          bar([
            Text(e.key),
            for (final value in ['Default', ...e.value])
              action(
                value,
                () => setState(() {
                  if (value == 'Default') {
                    state.remove(e.key);
                  } else {
                    state[e.key] = value;
                  }
                }),
                primary: (state[e.key] ?? 'Default') == value,
              ),
          ]),
      bar([
        action('Previous', page == 0 ? null : () => setState(() => page--)),
        hint('Page ${page + 1}'),
        action(
          'Next',
          (page + 1) * 24 >= matches.length
              ? null
              : () => setState(() => page++),
        ),
      ]),
      bar([
        for (final key in matches.skip(page * 24).take(24))
          SizedBox(
            width: 144,
            child: Card(
              ariaLabel: key,
              onTap: () => setState(() {
                selectedBlock = key;
                state.clear();
              }),
              padding: const EdgeInsets.all(9),
              child: stack([
                Image.memory(atlas.icon(key), alt: key, height: 54),
                Text(
                  key.replaceAll('_', ' '),
                  size: FontSize.sm,
                  textAlign: TextAlign.center,
                ),
              ]),
            ),
          ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => ArcaneThemeProvider(
    theme: _theme,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final gutter = bounds.maxWidth < 600 ? 16.0 : 36.0;
          final width = math.min(1060.0, bounds.maxWidth - gutter * 2);
          return SingleChildScrollView(
            child: Center(
              child: Container(
                width: width,
                margin: EdgeInsets.symmetric(vertical: gutter),
                child: stack([
                  if (message.isNotEmpty)
                    Text(message, color: TextColor.warning),
                  if (busy) hint('Working…'),
                  if (choose != null)
                    blocks()
                  else if (draft != null)
                    wizard(width)
                  else if (history != null)
                    workspace(width)
                  else
                    welcome(width),
                ]),
              ),
            ),
          );
        },
      ),
    ),
  );
}
