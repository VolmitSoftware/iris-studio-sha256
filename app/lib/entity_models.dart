part of 'atlas.dart';

/// Static poses for blocks whose client block model only names a particle
/// texture. Reuse the block model builder so the icon, ray, and collision
/// bounds all use the same geometry and state transforms.
typedef _Element = (Json, Json);

const _facingSouth = {'south': 0, 'west': 90, 'north': 180, 'east': 270};

/// Unfold a cuboid from a Minecraft entity texture sheet. Entity UVs are
/// specified in pixels on the original sheet, even for HD resource packs.
_Element _sheetBox(
  String sheet,
  List<num> from,
  List<num> to, {
  num u = 0,
  num v = 0,
  num size = 64,
  num scale = 1,
  num yaw = 0,
  num pitch = 0,
  int tint = 0xffffff,
  bool inverted = false,
  bool reverse = false,
  Set<String> omit = const {},
  Map<String, List<num>>? rectangles,
}) {
  final w = (to[0] - from[0]) / scale,
      h = (to[1] - from[1]) / scale,
      d = (to[2] - from[2]) / scale;
  final y0 = v + d + (inverted ? h : 0), y1 = v + d + (inverted ? 0 : h);
  final x0 = u + d, x1 = x0 + w, x2 = x1 + d;
  final rects =
      rectangles ??
      {
        'up': inverted ? [x1, v, x1 + w, v + d] : [x1, v + d, x0, v],
        'down': inverted ? [x0, v, x1, v + d] : [x1 + w, v, x1, v + d],
        'south': reverse ? [x2, y0, x2 + w, y1] : [x0, y0, x1, y1],
        'north': reverse ? [x0, y0, x1, y1] : [x2, y0, x2 + w, y1],
        'west': reverse ? [u, y0, x0, y1] : [x1, y0, x2, y1],
        'east': reverse ? [x1, y0, x2, y1] : [u, y0, x0, y1],
      };
  return (
    {'x': pitch, 'y': yaw},
    {
      'from': from,
      'to': to,
      'faces': <String, dynamic>{
        for (final entry in rects.entries)
          if (!omit.contains(entry.key))
            entry.key: <String, dynamic>{
              'texture': 'entity/$sheet',
              'color': tint,
              'uv': [for (final n in entry.value) n * 16 / size],
            },
      },
    },
  );
}

const _portalTexture = 'entity/end_portal/end_portal';

/// The client sheet is a single red-channel mask. Layer a few stationary
/// samples over a dark field so the portal remains visible from either side.
im.Image _portalSurface(im.Image mask) {
  final result = im.Image(width: 128, height: 128, numChannels: 4);
  for (final pixel in result) {
    final x = pixel.x, y = pixel.y;
    int sample(int u, int v) => mask
        .getPixel((u & 127) * mask.width ~/ 128, (v & 127) * mask.height ~/ 128)
        .r
        .toInt();
    final near = sample(x, y);
    final mid = sample(y + 27, 81 - x);
    final far = sample(x + 2 * y, 2 * x - y);
    pixel.setRgba(
      (4 + near ~/ 3 + mid ~/ 9).clamp(0, 255),
      (10 + near * 3 ~/ 4 + mid ~/ 3 + far ~/ 7).clamp(0, 255),
      (17 + near * 2 ~/ 3 + mid ~/ 2 + far ~/ 4).clamp(0, 255),
      255,
    );
  }
  return result;
}

Iterable<_Element> _entityElements(
  String block,
  Map<String, String> state,
) sync* {
  if (block == 'end_portal' || block == 'end_gateway') {
    final gateway = block == 'end_gateway';
    yield (
      <String, dynamic>{},
      {
        'from': [0, gateway ? 0 : 6, 0],
        'to': [16, gateway ? 16 : 12, 16],
        'shade': false,
        'faces': <String, dynamic>{
          for (final side in gateway ? _sides : const ['up', 'down'])
            side: <String, dynamic>{'texture': _portalTexture},
        },
      },
    );
    return;
  }
  final facing = state['facing'] ?? 'north';
  final yaw = _facingSouth[facing] ?? 0;
  final rotation = (int.tryParse(state['rotation'] ?? '') ?? 0) % 16 * 22.5;
  final chest = chestSheets[block.replaceFirst('waxed_', '')];
  if (chest != null) {
    final left = chest != 'ender' && state['type'] == 'left';
    final right = chest != 'ender' && state['type'] == 'right';
    final sheet =
        'chest/$chest${left
            ? "_left"
            : right
            ? "_right"
            : ""}';
    // Viewed along the chest's facing, the left half joins on its right.
    // Each half owns one pixel of the latch and no interior wall.
    final low = left ? 0 : 1, high = right ? 16 : 15;
    final latch = left
        ? 0
        : right
        ? 15
        : 7;
    final omit = {if (left) 'west', if (right) 'east'};
    _Element piece(List<num> a, List<num> b, int row) => _sheetBox(
      sheet,
      a,
      b,
      v: row,
      inverted: true,
      reverse: true,
      yaw: yaw,
      omit: omit,
    );
    yield piece([low, 0, 1], [high, 10, 15], 19);
    yield piece([low, 9, 1], [high, 14, 15], 0);
    yield piece([latch, 7, 15], [latch + (left || right ? 1 : 2), 11, 16], 0);
    return;
  }
  if (block == 'shulker_box' || block.endsWith('_shulker_box')) {
    final dye = block == 'shulker_box'
        ? ''
        : '_${block.substring(0, block.length - 12)}';
    final sheet = 'shulker/shulker$dye';
    final axis = state['facing'] ?? 'up';
    final pitch = axis == 'up'
        ? 0
        : axis == 'down'
        ? 180
        : -90;
    final turn = _facingSouth[axis] ?? 0;
    yield _sheetBox(
      sheet,
      [0, 0, 0],
      [16, 8, 16],
      v: 28,
      pitch: pitch,
      yaw: turn,
    );
    yield _sheetBox(sheet, [0, 4, 0], [16, 16, 16], pitch: pitch, yaw: turn);
    return;
  }
  if (block == 'conduit') {
    yield _sheetBox('conduit/base', [5, 5, 5], [11, 11, 11], size: 32);
    return;
  }
  if (block == 'decorated_pot') {
    const base = 'decorated_pot/decorated_pot_base';
    yield _sheetBox(
      'decorated_pot/decorated_pot_side',
      [1, 0, 1],
      [15, 13, 15],
      size: 16,
      yaw: yaw,
      rectangles: {
        for (final side in _sides.skip(2)) side: [1, 0, 15, 13],
      },
    );
    yield _sheetBox(
      base,
      [1, 0, 1],
      [15, 13, 15],
      size: 32,
      yaw: yaw,
      rectangles: {
        'up': [0, 13, 14, 27],
        'down': [14, 13, 28, 27],
      },
    );
    yield _sheetBox(base, [5, 13, 5], [11, 14, 11], size: 32, v: 5, yaw: yaw);
    yield _sheetBox(base, [4, 14, 4], [12, 17, 12], size: 32, yaw: yaw);
    return;
  }
  if (block.endsWith('_banner')) {
    final wall = block.endsWith('_wall_banner');
    final color = dyeColors[block.substring(0, block.length - (wall ? 12 : 7))];
    if (color == null) return;
    const sheet = 'banner/banner_base', scale = 2 / 3;
    final turn = wall ? yaw : rotation;
    final z = wall ? 2.0 : 8.0, y = wall ? 14.0 : 28.0;
    if (!wall) {
      yield _sheetBox(
        sheet,
        [8 - scale, 0, z - scale],
        [8 + scale, y, z + scale],
        u: 44,
        scale: scale,
        yaw: turn,
      );
    }
    yield _sheetBox(
      sheet,
      [8 - 10 * scale, y - 2 * scale, z - scale],
      [8 + 10 * scale, y, z + scale],
      v: 42,
      scale: scale,
      yaw: turn,
    );
    yield _sheetBox(
      sheet,
      [8 - 10 * scale, y - 40 * scale, z + scale],
      [8 + 10 * scale, y, z + 2 * scale],
      scale: scale,
      yaw: turn,
      tint: color,
    );
    return;
  }
  final statue = statueSheets[block.replaceFirst('waxed_', '')];
  if (statue != null) {
    yield* _statue(statue, yaw, state['copper_golem_pose']);
    return;
  }
  final head = headSheets[block.replaceFirst('_wall_', '_')];
  if (head == null) return;
  final wall = block.contains('_wall_');
  final z = wall ? 4 : 8, y = wall ? 4 : 0;
  final turn = wall ? yaw : rotation;
  if (block.startsWith('dragon_')) {
    yield* _dragon(head, turn, wall, state['powered'] == 'true');
    return;
  }
  if (block.startsWith('piglin_')) {
    yield _sheetBox(head, [3, y, z - 4], [13, y + 8, z + 4], yaw: turn);
    yield _sheetBox(
      head,
      [6, y, z + 4],
      [10, y + 4, z + 5],
      u: 31,
      v: 1,
      yaw: turn,
    );
    for (final east in [false, true]) {
      final x = east ? 10 : 5;
      yield _sheetBox(
        head,
        [x, y, z + 4],
        [x + 1, y + 2, z + 5],
        v: east ? 4 : 0,
        yaw: turn,
      );
      final pivot = east ? 12.5 : 3.5;
      final (spec, ear) = _sheetBox(
        head,
        [pivot - .5, y + 2, z - 2],
        [pivot + .5, y + 7, z + 2],
        u: east ? 51 : 39,
        v: 6,
        yaw: turn,
      );
      ear['rotation'] = <String, dynamic>{
        'origin': [pivot, y + 7, z],
        'axis': 'z',
        'angle': east ? 30 : -30,
      };
      yield (spec, ear);
    }
    return;
  }
  yield _sheetBox(head, [4, y, z - 4], [12, y + 8, z + 4], yaw: turn);
  if (block.startsWith('player_') || block.startsWith('zombie_')) {
    yield _sheetBox(
      head,
      [3.75, y - .25, z - 4.25],
      [12.25, y + 8.25, z + 4.25],
      yaw: turn,
      u: 32,
      scale: 8.5 / 8,
    );
  }
}

_Element _hinge(_Element box, List<num> origin, String axis, num angle) {
  if (angle != 0) {
    box.$2['rotation'] = <String, dynamic>{
      'origin': origin,
      'axis': axis,
      'angle': angle,
    };
  }
  return box;
}

Iterable<_Element> _dragon(
  String sheet,
  num yaw,
  bool wall,
  bool powered,
) sync* {
  const scale = .75;
  final y = wall ? 10 : 6, z = wall ? 4 : 8;
  _Element part(
    int u,
    int v,
    num x,
    num bottom,
    num back,
    int w,
    int h,
    int d,
  ) => _sheetBox(
    sheet,
    [8 + x * scale, y + bottom * scale, z + back * scale],
    [8 + (x + w) * scale, y + (bottom + h) * scale, z + (back + d) * scale],
    size: 256,
    scale: scale,
    u: u,
    v: v,
    yaw: yaw,
  );
  yield part(112, 30, -8, -8, -6, 16, 16, 16);
  yield part(176, 44, -6, -4, 8, 12, 5, 16);
  for (final x in [-5, 3]) {
    yield part(0, 0, x, 8, -2, 2, 4, 6);
    yield part(112, 0, x, 1, 18, 2, 2, 4);
  }
  // Static snapshots at rest and at the widest powered jaw opening.
  yield _hinge(
    part(176, 65, -6, -8, 8, 12, 4, 16),
    [8, y - 3, z + 6],
    'x',
    (powered ? .4 : .2) * 180 / math.pi,
  );
}

Iterable<_Element> _statue(String sheet, int yaw, String? pose) sync* {
  final sitting = pose == 'sitting',
      running = pose == 'running',
      star = pose == 'star';
  // Lower the hips for a seated pose and bring the forward foot down to
  // the floor on the running pose. All pivots turn with the block facing.
  final hip = sitting
      ? 0.0
      : running
      ? 7 / math.sqrt2
      : star
      ? 5 * math.cos(math.pi / 12) + 2 * math.sin(math.pi / 12)
      : 5.0;
  final headZ = running ? 9.8 : 8.0;
  _Element part(int u, int v, num x, num bottom, num z, int w, int h, int d) =>
      _sheetBox(
        sheet,
        [x, hip + bottom, z],
        [x + w, hip + bottom + h, z + d],
        u: u,
        v: v,
        yaw: yaw,
      );
  yield part(0, 15, 4, 0, 5, 8, 6, 6);
  yield part(0, 0, 4, 6, headZ - 5, 8, 5, 10);
  yield part(56, 0, 7, 5, headZ + 4, 2, 3, 2);
  yield part(37, 8, 7, 11, headZ - 1, 2, 4, 2);
  yield part(37, 0, 6, 15, headZ - 2, 4, 4, 4);
  for (final east in [false, true]) {
    final sign = east ? 1 : -1;
    final arm = part(east ? 50 : 36, 16, east ? 12 : 1, -3, 6, 3, 10, 4);
    final leg = part(east ? 16 : 0, 27, east ? 8 : 4, -5, 6, 4, 5, 4);
    if (star) {
      yield _hinge(arm, [8 + sign * 5.5, hip + 5, 8], 'z', sign * 110);
      yield _hinge(leg, [8 + sign * 2, hip, 8], 'z', sign * 15);
    } else if (sitting) {
      yield _hinge(arm, [8 + sign * 5.5, hip + 5, 8], 'x', -67);
      yield _hinge(leg, [8 + sign * 2, hip + 2, 8], 'x', -90);
    } else if (running) {
      yield _hinge(arm, [8 + sign * 5.5, hip + 5, 8], 'x', east ? -50 : 57.5);
      yield _hinge(leg, [8 + sign * 2, hip, 8], 'x', east ? 45 : -50);
    } else {
      yield arm;
      yield leg;
    }
  }
}
