import 'package:arcane_ui/arcane_ui.dart';

const studioRadius = 4.0;

// Iris StudioTheme with the dark surfaces reduced by ten percent.
// Give secondary text and the filled primary button extra contrast.
const studioTheme = ArcaneTheme(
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
    0xff1b1c1f,
    0xff27292b,
    0xffdfe1e5,
    0xffb0b6c0,
    0xff3164c6,
    0xffffffff,
  ),
  radii: RadiusConfig.uniform(studioRadius),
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

class StudioColors {
  final bool dark;
  const StudioColors(this.dark);
  Palette get palette => dark ? studioTheme.darkColors : studioTheme.colors;
  Color get editor => Color(palette.background);
  Color get panel => Color(palette.surface);
  Color get navigation => Color(dark ? 0xff1f2024 : 0xffeceef2);
  Color get ink => Color(palette.ink);
  Color get muted => Color(palette.muted);
  Color get accent => Color(palette.accent);
  Color get border => Color(dark ? 0xff46494e : 0xffc9ccd6);
  Color get inset => Color(dark ? 0xff202125 : 0xfffafbfc);
  Color get stripe => Color(dark ? 0xff212226 : 0xfff4f6f9);
  Color propertyBackground(int depth, bool odd) {
    if (depth == 0) return odd ? stripe : editor;
    final tones = dark
        ? const [
            0xff202329,
            0xff24292f,
            0xff232931,
            0xff292f38,
            0xff272e3a,
            0xff2c3542,
          ]
        : const [
            0xfff1f5fa,
            0xffeaf0f6,
            0xffe6edf6,
            0xffe0e8f3,
            0xffdce6f2,
            0xffd5e1ef,
          ];
    return Color(tones[(depth - 1).clamp(0, 2) * 2 + (odd ? 1 : 0)]);
  }

  Color get divider => Color(dark ? 0xff383b3f : 0xffdfe3e9);
  Color get selected => Color(dark ? 0xff293c63 : 0xffd4e2ff);
  Color get toggle => Color(dark ? 0xff3c3e43 : 0xffdfe1e5);
  Color get pressed => Color(dark ? 0xff243c7d : 0xff1e4fa8);
  Color get hover => Color(dark ? 0xff33353a : 0xffdfe1e5);
  Color get link => Color(dark ? 0xff8bbaff : 0xff2456a9);
}
