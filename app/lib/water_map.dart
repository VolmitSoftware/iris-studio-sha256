import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'host.dart';
import 'materials.dart';

final _cache = Expando<(Atlas, Uint8List)>();

/// Keep ordinary water maps readable by feature. Show lava, crust and
/// custom surfaces as soon as the planner has sampled them. A user's choice
/// applies across pans and selections, even if the visible palette changes.
bool showSurfaceMaterials(WorldMap map, bool? choice) {
  if (map.request.layer != 'RIVER' || map.waterMaterials == null) return false;
  return choice ?? map.visible.materials.keys.any((key) {
    final name = key.split('[').first;
    return name != 'minecraft:water' && name != 'water';
  });
}

/// Recolor the already measured frame. Preserve terrain shading, legend
/// highlights and any features without a sampled surface block.
Uint8List waterMaterialImage(WorldMap map, Atlas atlas) {
  final materials = map.waterMaterials;
  if (materials == null) return map.image;
  final cached = _cache[map];
  if (cached != null && identical(cached.$1, atlas)) return cached.$2;
  final pixels = im
      .decodePng(map.image)
      ?.convert(format: im.Format.uint8, numChannels: 3);
  if (pixels == null) return map.image;
  final colors = <int>[
    0,
    for (final block in materials.palette) _surface(atlas, block),
  ];
  final data = pixels.getBytes();
  for (int i = 0; i < map.request.size * map.request.size; i++) {
    final color = colors[materials.indices.getUint16(2 * i)];
    if (color == 0) continue;
    final subject = map.subjects[map.labels.getInt16(2 * i)];
    if (subject == null) continue;
    final k = i * 3;
    final base = subject.color;
    final brightness = (base >> 16 & 255) + (base >> 8 & 255) + (base & 255);
    final light = brightness == 0
        ? 1.0
        : ((data[k] + data[k + 1] + data[k + 2]) / brightness).clamp(.1, 1.4);
    data[k] = (((color >> 16) & 255) * light).round().clamp(0, 255);
    data[k + 1] = (((color >> 8) & 255) * light).round().clamp(0, 255);
    data[k + 2] = ((color & 255) * light).round().clamp(0, 255);
  }
  final image = im.encodePng(pixels, level: 1);
  _cache[map] = (atlas, image);
  return image;
}

int _surface(Atlas atlas, String key) {
  final block = key.split('[').first.split(':').last;
  final texels = atlas.face(block, inlineStates(key), 'up');
  int r = 0, g = 0, b = 0, n = 0;
  for (final t in texels) {
    if (t >>> 24 == 0) continue;
    n++;
    r += t & 255;
    g += (t >> 8) & 255;
    b += (t >> 16) & 255;
  }
  if (n == 0) {
    return switch (block) {
      'lava' => 0xe56417,
      'water' => 0x346899,
      'obsidian' => 0x33274b,
      _ => 0,
    };
  }
  return (r ~/ n) << 16 | (g ~/ n) << 8 | (b ~/ n);
}
