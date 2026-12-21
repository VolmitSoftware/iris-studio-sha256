import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';

/// Small rectangular fixtures exercise PNG precision and all supported encodings.
void main(List<String> args) {
  final out = Directory(args.single)..createSync(recursive: true);
  var pack =
      (Creation(Foundation.blank)
            ..key = 'image-study'
            ..name = 'Image study')
          .build();
  for (final name in ['gray', 'wide', 'color', 'alpha']) {
    final layout = switch (name) {
      'color' => 3,
      'alpha' => 4,
      _ => 1,
    };
    final image = im.Image(
      width: 96,
      height: 65,
      numChannels: layout,
      format: name == 'wide' ? im.Format.uint16 : im.Format.uint8,
    );
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final v = (.5 + .5 * math.sin(x / 14) * math.cos(y / 12));
        if (layout == 1) {
          image.setPixelR(x, y, (v * (name == 'wide' ? 65535 : 255)).round());
        } else if (layout == 4) {
          image.setPixelRgba(x, y, x * 2, y * 3, 128, (v * 255).round());
        } else {
          final c = v > .5 ? 0x3fa24b : 0x1859c2;
          image.setPixelRgb(x, y, c >> 16, (c >> 8) & 255, c & 255);
        }
      }
    }
    final bytes = im.encodePng(image);
    pack = pack.write('images/$name.png', bytes);
    File('${out.path}/$name.png').writeAsBytesSync(bytes);
  }
  for (final (i, type, source) in [
    (1, 'GRAYSCALE_HEIGHT', 'gray'),
    (2, 'RGB_HEIGHT', 'color'),
    (3, 'GRAYSCALE_MASK', 'wide'),
    (4, 'BINARY_MASK', 'wide'),
    (5, 'ALPHA_MASK', 'alpha'),
  ]) {
    for (final edge in ['FALLBACK', 'CLAMP', 'REPEAT', 'MIRROR']) {
      final n = ['FALLBACK', 'CLAMP', 'REPEAT', 'MIRROR'].indexOf(edge);
      pack = pack.write('image-maps/m$i-$n.json', {
        'type': type,
        'source': source,
        'sampling': i == 4
            ? 'NEAREST'
            : ['BILINEAR', 'BICUBIC', 'NEAREST'][n % 3],
        'outOfBounds': edge,
        'rotation': 'DEG_${n * 90}',
        'mirrorX': i.isEven,
        'mirrorZ': n.isOdd,
        'origin': {'x': 7, 'z': -5},
        'sourceOrigin': {'x': 43, 'z': 30},
        'blocksPerPixel': 1.3,
        'curveExponent': 1.34,
        'inverted': i.isOdd,
        'threshold': .4,
        'falloff': .22,
        'smoothingRadius': n,
      });
    }
  }
  File('${out.path}/images.zip').writeAsBytesSync(pack.zip());
}
