import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'creation.dart';

class Landscape {
  final Atlas atlas;
  final _tiles = <String, im.Image>{};
  Landscape(this.atlas);
  void _place(
    im.Image canvas,
    String block,
    int x,
    int y, [
    Map<String, String> state = const {},
  ]) {
    final key = block.split(':').last.split('[').first;
    final tile = _tiles.putIfAbsent(
      '$key$state',
      () => im.copyResize(
        atlas.render(atlas.blocks.contains(key) ? key : 'stone', state),
        width: 34,
        height: 34,
      ),
    );
    im.compositeImage(canvas, tile, dstX: x - 17, dstY: y - 17);
  }

  /// A schematic cross-section for choosing materials and height ranges.
  /// Engine output is displayed separately and never uses these heights.
  Uint8List diagram(Creation draft) {
    final rise = ((draft.high - draft.low) / 13).ceil().clamp(0, 7);
    final extra = rise * 16 + (draft.trees ? 64 : 0);
    final canvas = im.Image(width: 392, height: 286 + extra, numChannels: 4);
    for (var z = 0; z < 9; z++) {
      for (var x = 0; x < 15; x++) {
        final noise =
            (math.sin(x * .53 / draft.scale + draft.seed) +
                math.cos(z * .7 + x * .25) +
                2) /
            4;
        final offset = (draft.low + (draft.high - draft.low) * noise);
        final h = (4 + (offset - draft.low) / 13).round().clamp(3, 11);
        final px = 148 + (x - z) * 16;
        final py = 91 + extra + (x + z) * 8;
        for (var y = 0; y <= h; y++) {
          if (y < h - 2 && x != 14 && z != 8) continue;
          if (draft.caves && y > 0 && y < h - 1 && (x - 6).abs() < 3) continue;
          _place(
            canvas,
            y == h ? draft.surface : draft.rock,
            px,
            py - 16 * y,
            y == h ? draft.surfaceState : draft.rockState,
          );
        }
        if (offset < 0 || (draft.rivers && x == 7)) {
          _place(canvas, 'water', px, py - 16 * h - 7);
        }
        if (draft.trees && x % 5 == 2 && z % 6 == 3) {
          for (var i = 1; i <= 3; i++) {
            _place(canvas, draft.trunk, px, py - 16 * (h + i));
          }
          for (final dx in [-1, 0, 1]) {
            _place(canvas, draft.foliage, px + dx * 14, py - 16 * (h + 3));
          }
          _place(canvas, draft.foliage, px, py - 16 * (h + 4));
        }
      }
    }
    return im.encodePng(canvas);
  }

  Uint8List surface(Chunk chunk, {int? cut, int angle = 0}) {
    final levels = List.generate(256, (i) => chunk.surface(i, cut));
    // Keep a continuous cut base. Drawing only the top few blocks of each
    // column leaves holes beneath tree crowns, bridges and cliff edges.
    final base = math.max(0, levels.reduce(math.min) - 3);
    final top = levels.reduce(math.max);
    final model = Model();
    for (var column = 0; column < 256; column++) {
      final x = column ~/ 16, z = column % 16;
      for (var y = base; y <= levels[column]; y++) {
        final block = chunk.block(column, y);
        if (isAir(block)) continue;
        if (x > 0 &&
            x < 15 &&
            z > 0 &&
            z < 15 &&
            y < top &&
            [
              column - 1,
              column + 1,
              column - 16,
              column + 16,
            ].every((i) => y < levels[i] && !isAir(chunk.block(i, y))) &&
            !isAir(chunk.block(column, y + 1))) {
          continue;
        }
        model.voxels.add((x: x, y: y - base, z: z, block: block));
      }
    }
    return model.render(atlas, angle: angle);
  }
}

bool isAir(String id) => const {
  'air',
  'minecraft:air',
  'minecraft:cave_air',
  'minecraft:void_air',
}.contains(id);

class Chunk {
  final int minY, height, x, z;
  final List<String> palette;
  final ByteData data;
  final int start;
  Chunk._(
    this.minY,
    this.height,
    this.x,
    this.z,
    this.palette,
    this.data,
    this.start,
  );

  factory Chunk.read(Uint8List dump) {
    if (dump.length < 36) throw const FormatException('Incomplete Iris dump');
    final data = ByteData.sublistView(dump);
    var pos = 0;
    int integer() {
      pos += 4;
      return data.getInt32(pos - 4);
    }

    String string() {
      final len = data.getUint16(pos);
      pos += 2 + len;
      return utf8.decode(dump.sublist(pos - len, pos));
    }

    if (ascii.decode(dump.sublist(0, 8)) != 'IRISDUMP') {
      throw const FormatException('Invalid Iris dump');
    }
    pos = 8;
    if (integer() != 1) {
      throw const FormatException('Unsupported Iris dump version');
    }
    string();
    pos += 8;
    final minY = integer(), height = integer();
    if (dump[pos++] != 1) throw const FormatException('No chunk generated');
    final x = integer(), z = integer();
    final count = integer();
    if (count <= 0 || count > 65535 || height < 1 || height > 4064) {
      throw const FormatException('Invalid volume');
    }
    final palette = List.generate(count, (_) => string());
    if (pos + height * 256 * (count > 256 ? 2 : 1) > dump.length) {
      throw const FormatException('Incomplete chunk');
    }
    return Chunk._(minY, height, x, z, palette, data, pos);
  }
  String block(int column, int y) {
    final index = column * height + y;
    return palette[palette.length > 256
        ? data.getUint16(start + 2 * index)
        : data.getUint8(start + index)];
  }

  int surface(int column, int? cut) {
    var y = cut == null ? height - 1 : (cut - minY).clamp(0, height - 1);
    while (y > 0 && isAir(block(column, y))) {
      y--;
    }
    return y;
  }
}

typedef Voxel = ({int x, int y, int z, String block});

class Model {
  final List<Voxel> voxels = [];
  static List<Model> parse(Uint8List data) {
    final variants = <Model>[];
    for (final line in const LineSplitter().convert(utf8.decode(data))) {
      if (line == 'variant') {
        variants.add(Model());
        continue;
      }
      final p = line.split(' ');
      variants.last.voxels.add((
        x: int.parse(p[0]),
        y: int.parse(p[1]),
        z: int.parse(p[2]),
        block: p[3],
      ));
    }
    return variants;
  }

  Map<String, int> get materials {
    final entries = <String, int>{};
    for (final voxel in voxels) {
      entries[voxel.block] = (entries[voxel.block] ?? 0) + 1;
    }
    return entries;
  }

  ({int width, int height, int depth}) get size {
    if (voxels.isEmpty) return (width: 0, height: 0, depth: 0);
    final first = voxels.first;
    int left = first.x,
        right = first.x,
        low = first.y,
        high = first.y,
        near = first.z,
        far = first.z;
    for (final v in voxels) {
      left = math.min(left, v.x);
      right = math.max(right, v.x);
      low = math.min(low, v.y);
      high = math.max(high, v.y);
      near = math.min(near, v.z);
      far = math.max(far, v.z);
    }
    return (
      width: right - left + 1,
      height: high - low + 1,
      depth: far - near + 1,
    );
  }

  Uint8List render(
    Atlas atlas, {
    int angle = 0,
    double fraction = 1,
    int pixels = 720,
    String? highlight,
  }) {
    final points = <({int u, int v, int depth, String block})>[];
    int left = 0, right = 0, top = 0, bottom = 0;
    for (final voxel in voxels) {
      final (x, z) = switch (angle % 4) {
        1 => (-voxel.z, voxel.x),
        2 => (-voxel.x, -voxel.z),
        3 => (voxel.z, -voxel.x),
        _ => (voxel.x, voxel.z),
      };
      final u = 2 * (x - z), v = x + z - 2 * voxel.y;
      points.add((u: u, v: v, depth: x + z + voxel.y, block: voxel.block));
      left = math.min(left, u);
      right = math.max(right, u);
      top = math.min(top, v);
      bottom = math.max(bottom, v);
    }
    final scale = math.min(
      7.0,
      pixels / math.max(right - left + 6, bottom - top + 6),
    );
    final edge = math.max(1, (scale * 4.25).round());
    final canvas = im.Image(
      width: ((right - left + 6) * scale).ceil(),
      height: ((bottom - top + 6) * scale).ceil(),
      numChannels: 4,
    );
    final tiles = <String, im.Image>{};
    final visible = points.take((points.length * fraction).ceil()).toList()
      ..sort((a, b) => a.depth.compareTo(b.depth));
    for (final p in visible) {
      final id = p.block.split(':').last.split('[').first;
      final tile = tiles.putIfAbsent(p.block, () {
        final state = <String, String>{};
        if (p.block.contains('[')) {
          for (final pair
              in p.block.split('[').last.replaceAll(']', '').split(',')) {
            state[pair.split('=').first] = pair.split('=').last;
          }
        }
        const cardinals = ['north', 'east', 'south', 'west'];
        String rotate(String name) => cardinals.contains(name)
            ? cardinals[(cardinals.indexOf(name) + angle) % 4]
            : name;
        final oriented = <String, String>{
          for (final e in state.entries)
            rotate(
              e.key,
            ): e.key == 'axis' && angle.isOdd && ['x', 'z'].contains(e.value)
                ? (e.value == 'x' ? 'z' : 'x')
                : rotate(e.value),
        };
        final sprite = atlas.render(
          atlas.blocks.contains(id) ? id : 'stone',
          oriented,
        );
        if (highlight != null && highlight != p.block) {
          for (final pixel in sprite) {
            pixel.a = pixel.a * .12;
          }
        }
        return im.copyResize(sprite, width: edge, height: edge);
      });
      im.compositeImage(
        canvas,
        tile,
        dstX: ((p.u - left + 3) * scale).round() - edge ~/ 2,
        dstY: ((p.v - top + 3) * scale).round() - edge ~/ 2,
      );
    }
    return im.encodePng(canvas);
  }
}
