part of 'studio.dart';

int? colorCode(dynamic value) {
  final hex = '$value'.trim().replaceFirst(RegExp('^(#|0x)'), '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return int.parse(hex, radix: 16);
}

String hexColor(int rgb) =>
    '#${(rgb & 0xffffff).toRadixString(16).toUpperCase().padLeft(6, "0")}';

extension _Colors on _Studio {
  void pickColor(String caption, String initial, void Function(String) done) {
    var input = initial.isEmpty ? '#548D42' : initial;
    var rgb = colorCode(input) ?? 0x548d42;
    void select(int color) => setState(() {
      input = hexColor(color);
      rgb = color;
    });
    panel(caption, (w, h) {
      final valid = colorCode(input) != null;
      return scroll(
        stack([
          Row(
            spacing: 12,
            children: [
              swatch(rgb, 64),
              Expanded(
                child: TextInput(
                  label: 'Hex color',
                  value: input,
                  error: valid
                      ? null
                      : 'Enter a six-digit color such as #5C8737',
                  onChanged: (s) => setState(() {
                    input = s;
                    rgb = colorCode(s) ?? rgb;
                  }),
                ),
              ),
            ],
          ),
          for (final (name, shift) in [('Red', 16), ('Green', 8), ('Blue', 0)])
            Row(
              spacing: 10,
              children: [
                SizedBox(width: 48, child: label(name)),
                Expanded(
                  child: Slider(
                    label: name,
                    min: 0,
                    max: 255,
                    value: ((rgb >> shift) & 255).toDouble(),
                    onChanged: (n) =>
                        select((rgb & ~(255 << shift)) | (n.round() << shift)),
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: label('${(rgb >> shift) & 255}', mono: true),
                ),
              ],
            ),
          group('Swatches'),
          bar([
            for (final value in const [
              0x192c25,
              0x285a36,
              0x478b4e,
              0x80af54,
              0xc9d795,
              0xe9dc96,
              0x623832,
              0x894937,
              0xb77448,
              0xc69d6b,
              0xf4cb9f,
              0xffecc0,
              0x233768,
              0x284f95,
              0x35808e,
              0x5aa8bf,
              0x88d0de,
              0xd7f6ff,
              0x512254,
              0x714897,
              0x936fa8,
              0xbc7aa0,
              0xde99b0,
              0xfebac2,
              0x101317,
              0x343636,
              0x656664,
              0x97958d,
              0xd2d0bc,
              0xfafafa,
            ])
              _Press(
                hexColor(value),
                () => select(value),
                height: 40,
                padding: 4,
                active: value == rgb,
                child: swatch(value, 32),
              ),
          ]),
          bar([
            action(
              'Use color',
              valid
                  ? () {
                      closePanel();
                      done(hexColor(rgb));
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel, quiet: true),
          ]),
        ]),
        h,
      );
    });
  }
}
