part of 'studio.dart';

/// Reuse the editor theme and static loader while the atlas is unavailable.
Widget studioTextureSetup({
  required bool dark,
  required String status,
  required String? error,
  required void Function() choose,
  required void Function() retry,
}) => ArcaneThemeProvider(
  theme: studioTheme,
  brightness: dark ? Brightness.dark : Brightness.light,
  child: Container(
    color: StudioColors(dark).editor,
    child: LayoutBuilder(builder: (_, bounds) {
      final h = bounds.maxHeight;
      if (error == null) return _RegionLoader(status, h);
      final content = Center(
        child: SizedBox(
          width: math.min(390.0, bounds.maxWidth),
          child: inset(stack([
            heading('Block textures unavailable'),
            hint(error),
            bar([
              action('Choose resource pack', choose, primary: true),
              action('Retry', retry),
            ]),
          ], gap: 10), x: 16, y: 16),
        ),
      );
      return h < 230 ? scroll(content, h) : content;
    }),
  ),
);

Widget label(
  String value, {
  double size = 13,
  bool bold = false,
  bool muted = false,
  bool mono = false,
  Color? color,
  bool wrap = false,
  bool selectable = false,
}) => Text(
  value,
  style: TextStyle(
    fontSize: size,
    fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
    color: color,
    height: 1.25,
    letterSpacing: 0,
  ),
  family: mono ? FontFamily.mono : FontFamily.sans,
  muted: muted,
  selectable: selectable,
  maxLines: wrap ? null : 1,
  softWrap: wrap,
  overflow: wrap ? null : TextOverflow.ellipsis,
);
Widget heading(String s) => label(s, size: 14, bold: true, wrap: true);
Widget title(String s) => label(s, size: 17, bold: true);
Widget hint(String s) => label(s, muted: true, size: 12, wrap: true);
Widget stack(List<Widget> children, {double gap = 12}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: gap,
  children: children,
);
Widget bar(List<Widget> children, {double gap = 6}) => Wrap(
  spacing: gap,
  runSpacing: gap,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);
Widget inset(Widget child, {double x = 12, double y = 8}) => Padding(
  padding: EdgeInsets.symmetric(horizontal: x, vertical: y),
  child: child,
);
Widget action(
  String name,
  void Function()? onTap, {
  bool primary = false,
  bool quiet = false,
}) => _Press(name, onTap, primary: primary, outlined: !quiet && !primary);

class _Press extends StatelessWidget {
  final String name;
  final void Function()? onTap;
  final Widget? child;
  final bool primary, outlined, fill, active, tab;
  final bool flat;
  final double height, padding;
  final String? tip;
  const _Press(
    this.name,
    this.onTap, {
    this.child,
    this.primary = false,
    this.outlined = false,
    this.active = false,
    this.fill = false,
    this.tab = false,
    this.flat = false,
    this.height = 28,
    this.padding = 9,
    this.tip,
  });
  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context.isDark);
    final enabled = onTap != null;
    Widget face(bool hover) {
      final contents =
          child ??
          label(
            name,
            muted: !enabled,
            bold: primary || (tab && active),
            color: primary && enabled ? Color(colors.palette.onAccent) : null,
          );
      final box = Container(
        height: height,
        padding: EdgeInsets.symmetric(horizontal: padding),
        decoration: BoxDecoration(
          color: primary && enabled
              ? (hover ? colors.pressed : colors.accent)
              : tab && active
              ? colors.panel
              : active && !tab
              ? (fill ? colors.selected : colors.toggle)
              : hover && !flat
              ? colors.hover
              : null,
          border: outlined ? Border.all(color: colors.border) : null,
          borderRadius: tab ? Radius.none : Radius.xs,
        ),
        child: Row(
          mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
          children: [
            SizedBox(width: 0, height: outlined ? height - 2 : height),
            if (fill)
              Expanded(child: contents)
            else if (child == null)
              Flexible(child: contents)
            else
              contents,
          ],
        ),
      );
      if (!tab || !active) return box;
      return Stack(
        children: [
          box,
          Positioned(
            left: 0,
            bottom: 0,
            right: 0,
            height: 2,
            child: Container(color: const Color(0xff3574f0)),
          ),
        ],
      );
    }

    Widget control = enabled
        ? Card(
            ariaLabel: name,
            onTap: onTap,
            variant: CardVariant.ghost,
            fillWidth: fill,
            padding: EdgeInsets.zero,
            border: false,
            borderRadius: tab || flat ? 0 : studioRadius,
            feedbackChild: () => face(true),
            child: face(false),
          )
        : face(false);
    if (tip != null) control = Tooltip(message: tip!, child: control);
    return control;
  }
}

Widget tool(
  String name,
  void Function()? fn, {
  bool active = false,
  String? tip,
  IconData? icon,
  double height = 28,
  bool tab = false,
  double? padding,
}) => _Press(
  name,
  fn,
  active: active,
  tab: tab,
  tip: tip ?? (icon == null ? null : name),
  height: height,
  padding: padding ?? (icon == null ? 9 : 6),
  child: icon == null ? null : icon(size: IconSize.sm),
);

Widget _switch({
  required String label,
  required bool value,
  required void Function(bool) onChanged,
  bool inline = false,
}) => PlatformSlot(
  switchSlot,
  StudioSwitch(label, value, onChanged, inline),
  fallback: ToggleSwitch(
    label: inline ? '' : label,
    ariaLabel: label,
    size: ComponentSize.sm,
    value: value,
    onChanged: onChanged,
  ),
);

Widget scroll(
  Widget child,
  double height, {
  String? id,
  double padding = 0,
  String? name,
}) => ArcaneScrollArea(
  key: id == null ? null : ValueKey(id),
  height: math.max(1, height),
  label: name,
  padding: padding > 0 ? EdgeInsets.all(padding) : null,
  child: child,
);

// Give single-line editors the same inset surface in the inspector and
// tool windows. Arcane retains text selection and keyboard navigation.
class _FieldFrame extends StatelessWidget {
  final Widget child;
  final bool focused;
  const _FieldFrame(this.child, {this.focused = false});
  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context.isDark);
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: colors.editor,
        borderRadius: Radius.xs,
        border: Border.all(color: focused ? colors.link : colors.border),
      ),
      child: SizedBox(width: double.infinity, child: child),
    );
  }
}

Widget searchBox(
  String name,
  String text,
  void Function(String) change, {
  bool autofocus = false,
  void Function(String)? onSubmitted,
}) => _FieldFrame(
  Row(
    spacing: 6,
    children: [
      ArcaneIcon.search(size: IconSize.sm),
      Expanded(
        child: TextInput(
          key: ValueKey(name),
          placeholder: name,
          name: name,
          autofocus: autofocus,
          value: text,
          type: TextInputType.search,
          size: ComponentSize.sm,
          fullWidth: true,
          borderless: true,
          onChanged: change,
          onSubmitted: onSubmitted,
        ),
      ),
      if (text.isNotEmpty)
        tool(
          'Clear $name',
          () => change(''),
          icon: ArcaneIcon.x,
          height: 20,
          padding: 2,
        ),
    ],
  ),
);

String words(String key) {
  final spaced = key
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (m) => '${m[1]} ${m[2]!.toLowerCase()}',
      )
      .replaceAll(RegExp('[_-]'), ' ');
  return spaced.isEmpty
      ? spaced
      : '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}

String summary(dynamic value) {
  if (value is List) {
    if (value.isEmpty) return 'Empty list';
    if (value.length <= 3 && value.every((e) => e is num || e is String)) {
      return value.join('  ·  ');
    }
    return '${value.length} ${value.length == 1 ? "entry" : "entries"}';
  }
  if (value is Map) {
    for (final key in [
      'block',
      'name',
      'biome',
      'generator',
      'region',
      'role',
      'piece',
      'type',
      'style',
      'place',
      'palette',
      'id',
      'shape',
    ]) {
      if (value[key] != null) return summary(value[key]);
    }
    if (value['min'] != null && value['max'] != null) {
      return '${value["min"]} to ${value["max"]}';
    }
    return value.isEmpty
        ? 'Defaults'
        : value.keys.take(3).map((k) => words('$k')).join(', ');
  }
  return '$value';
}

final _icons = <String, Uint8List>{};

extension _Chrome on _Studio {
  // Align both rows and the shared lower border across the split pane.
  Widget filterHeader(Widget heading, Widget filter) => stack([
    Container(
      height: _filterHeight - 1,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: stack([
        SizedBox(height: 28, child: heading),
        SizedBox(height: 28, child: filter),
      ], gap: 4),
    ),
    rule(),
  ], gap: 0);
  StudioColors get paint => StudioColors(dark);
  Widget art(String name, {double size = 16}) {
    if (name == 'biomes') {
      return Icon.catalogue(ArcaneIcon.trees, size: size <= 16 ? IconSize.sm : IconSize.md,
          tint: Color(dark ? 0xff82bd83 : 0xff306f40));
    }
    final id = '$name${dark ? "_dark" : ""}';
    final data = studioIcons[id];
    if (data == null) return ArcaneIcon.file(size: IconSize.sm);
    return Image.memory(
      _icons.putIfAbsent(id, () => base64Decode(data)),
      alt: '',
      width: size,
      height: size,
    );
  }

  Widget fileIcon(String name) => art(switch (name.split('/').first) {
    'dimensions' => 'world-3d',
    'regions' => 'regions',
    'biomes' => 'biomes',
    'generators' => 'noise',
    'expressions' => 'noise',
    'caves' => 'cave-biomes',
    'objects' => 'objects',
    'procedural' => 'procedural',
    'images' || 'image-maps' => 'image-maps',
    'blocks' => 'palettes',
    'jigsaw-pieces' || 'jigsaw-pools' || 'structures' => 'objects',
    _ => 'file',
  });
  Widget rule() => Container(height: 1, color: paint.divider);
  Widget divider() => Container(
    width: 1,
    height: 22,
    margin: const EdgeInsets.symmetric(horizontal: 5),
    color: paint.divider,
  );
  Widget island(Widget child, {bool border = false, double padding = 4}) =>
      Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: paint.panel,
          border: border ? Border.all(color: paint.border) : null,
          borderRadius: Radius.md,
        ),
        child: child,
      );
  Widget group(String text) => Container(
    height: 28,
    padding: const EdgeInsets.only(left: 8, top: 6),
    alignment: Alignment.centerLeft,
    child: label(text, size: 13, bold: true),
  );
  Widget rowItem(
    String name,
    void Function()? fn, {
    Widget? leading,
    Widget? trailing,
    String? text,
    bool active = false,
    double indent = 0,
    Color? color,
    String? tip,
    double height = 28,
  }) => _Press(
    name,
    fn,
    active: active,
    fill: true,
    height: height,
    tip: tip,
    padding: 7,
    child: Row(
      spacing: 8,
      children: [
        if (indent != 0) SizedBox(width: indent),
        ?leading,
        Expanded(child: label(text ?? name, color: color)),
        ?trailing,
      ],
    ),
  );
  Widget keycap(String code) => Container(
    height: 17,
    width: code.length > 1 ? 23 : 17,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: Radius.xs,
      border: Border.all(color: paint.border),
    ),
    child: label(code, size: 11, muted: true),
  );
}

const _editorHeader = 38.0;
const _editorRow = _editorHeader + 1;
const _filterHeight = 73.0;
