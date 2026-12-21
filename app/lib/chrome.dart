part of 'studio.dart';

// Match Iris StudioTheme's editor, tool windows, borders and list states.
// Give secondary text and the filled primary button extra contrast.
const _theme = ArcaneTheme(
  'Iris Studio',
  columns: ArcaneTheme.grid,
  surfaceStyle: SurfaceStyle.plain,
  colors: Palette(
    0xffffffff,
    0xfff7f8fa,
    0xff000000,
    0xff515c6b,
    0xff285fc4,
    0xffffffff,
  ),
  darkColors: Palette(
    0xff1e1f22,
    0xff2b2d30,
    0xffdfe1e5,
    0xffb0b6c0,
    0xff3164c6,
    0xffffffff,
  ),
  radii: RadiusConfig(xs: 4, sm: 5, md: 7),
  controls: ControlConfig(
    heightSm: 28,
    heightMd: 34,
    fontSize: 13,
    labelGap: 5,
  ),
  gap: 8,
  bodySize: 13,
  headingSize: 16,
  targetSize: 28,
);

class _Paint {
  final bool dark;
  const _Paint(this.dark);
  Palette get palette => dark ? _theme.darkColors : _theme.colors;
  Color get editor => Color(palette.background);
  Color get panel => Color(palette.surface);
  Color get ink => Color(palette.ink);
  Color get muted => Color(palette.muted);
  Color get accent => Color(palette.accent);
  Color get border => Color(dark ? 0xff4e5157 : 0xffc9ccd6);
  Color get inset => Color(dark ? 0xff232529 : 0xfffafbfc);
  Color get divider => Color(dark ? 0xff3e4146 : 0xffdfe3e9);
  Color get selected => Color(dark ? 0xff2e436e : 0xffd4e2ff);
  Color get toggle => Color(dark ? 0xff43454a : 0xffdfe1e5);
  Color get pressed => Color(dark ? 0xff28438b : 0xff1e4fa8);
  Color get hover => Color(dark ? 0xff393b40 : 0xffdfe1e5);
  Color get link => Color(dark ? 0xff8bbaff : 0xff2456a9);
}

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
    this.height = 28,
    this.padding = 9,
    this.tip,
  });
  @override
  Widget build(BuildContext context) {
    final colors = _Paint(context.isDark);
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
              : active && !tab
              ? (fill ? colors.selected : colors.toggle)
              : hover
              ? colors.hover
              : null,
          border: outlined ? Border.all(color: colors.border) : null,
          borderRadius: Radius.xs,
        ),
        child: Row(
          mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
          children: [
            SizedBox(width: 0, height: outlined ? height - 2 : height),
            if (fill) Expanded(child: contents) else contents,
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
            borderRadius: 4,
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
    final colors = _Paint(context.isDark);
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
  _Paint get paint => _Paint(dark);
  Widget art(String name, {double size = 16}) {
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
    color: paint.editor,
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
