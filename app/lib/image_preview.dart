import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'image_map.dart';
import 'noise.dart';
import 'pack.dart';

/// North-up preview, with a one-pixel overlay per grid crossing regardless of
/// the zoom or the underlying source dimensions.
class ImagePreview {
  final ImageField field;
  final MaskLayers masks;
  final Json? boundary;
  final double zoom, offsetX, offsetZ;
  final bool grid, regions;
  final int size;
  late final PlanePoint center;
  late final double step;
  late final Uint8List png;
  ImagePreview(
    Pack pack,
    this.field,
    MapBindings bindings,
    Json? selection, {
    this.size = 320,
    this.zoom = 1,
    this.offsetX = 0,
    this.offsetZ = 0,
    this.grid = false,
    this.regions = false,
    this.boundary,
  }) : masks = MaskLayers(pack, bindings, selection) {
    final source = field.source;
    final projection = field.placement;
    final middle = projection.world(source.width / 2, source.height / 2);
    center = (x: middle.x + offsetX, z: middle.z + offsetZ);
    step =
        projection.scale *
        math.max(source.width, source.height) *
        1.12 /
        (size * zoom);
    final world = im.Image(width: size, height: size);
    final border = boundary?['center'];
    final x0 = border is Map && border['x'] is num
        ? (border['x'] as num).toDouble()
        : 0.0;
    final z0 = border is Map && border['z'] is num
        ? (border['z'] as num).toDouble()
        : 0.0;
    final half = boundary?['size'] is num
        ? (boundary!['size'] as num) / 2
        : 8192.0;
    bool crosses(double v, int n) =>
        step <= n / 3 && (v / n).floor() != ((v - step) / n).floor();
    final colourByTarget = <String, int>{};
    for (final entry in field.legend.entries) {
      colourByTarget.putIfAbsent(entry.value, () => entry.key);
    }
    for (int j = 0; j < size; j++) {
      for (int i = 0; i < size; i++) {
        final p = worldAt((i + .5) / size, (j + .5) / size);
        final pos = projection.image(p.x, p.z);
        final outside =
            pos.x < 0 ||
            pos.z < 0 ||
            pos.x >= source.width ||
            pos.z >= source.height;
        int color;
        double level = 1;
        try {
          if (field.categorical) {
            final target = field.target(p.x, p.z);
            color = target == null
                ? (field.doc['unknownColor'] == 'IGNORE' ? 0x26292c : 0xff2daa)
                : colourByTarget[target] ?? 0x9169df;
          } else if (field.heights) {
            final range = field.max - field.min;
            final value = range <= 0
                ? 0.0
                : (field.height(p.x, p.z) - field.min) / range;
            color = NoiseColours.terrain.color(value);
          } else {
            color = NoiseColours.grayscale.color(field.sample(p.x, p.z));
          }
          level = .12 + .88 * masks.weight(p.x, p.z);
        } on FormatException {
          color = 0xff2daa;
        }
        if (outside) level *= .5;
        if (grid && (crosses(p.x, 16) || crosses(p.z, 16))) level *= .56;
        if (regions && (crosses(p.x, 512) || crosses(p.z, 512))) {
          color = 0x55aaff;
          level = 1;
        }
        if (boundary != null &&
            (math.max((p.x - x0).abs(), (p.z - z0).abs()) - half).abs() <=
                step) {
          color = 0xffbd59;
          level = 1;
        }
        world.setPixelRgb(
          i,
          j,
          ((color >> 16) * level).round(),
          (((color >> 8) & 255) * level).round(),
          ((color & 255) * level).round(),
        );
      }
    }
    png = im.encodePng(world, level: 1);
  }
  PlanePoint worldAt(double u, double v) => (
    x: center.x + (u - .5) * size * step,
    z: center.z + (v - .5) * size * step,
  );
}

Uint8List grayscaleMap(NoiseGrid field) {
  final pixels = im.Image(
    width: field.size,
    height: field.size,
    numChannels: 1,
    format: im.Format.uint16,
  );
  for (int i = 0; i < field.data.length; i++) {
    final v = field.data[i];
    if (!v.isFinite) {
      throw const FormatException('Choose a source without invalid samples.');
    }
    pixels.setPixelR(
      i % field.size,
      i ~/ field.size,
      (v.clamp(0, 1) * 65535).round(),
    );
  }
  return im.encodePng(pixels);
}
