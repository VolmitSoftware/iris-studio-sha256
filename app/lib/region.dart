import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'preview.dart';

/// One chunk-aligned area. Runs start at the inclusive floor of each material,
/// including air. A slice can therefore expose caves without re-running Iris.
class RegionVolume {
  final int x, z, floor, height, chunks;
  final List<String> palette;
  final Uint32List _runs, _offsets;
  late final int width = chunks * 16;
  int get regionX => x ~/ chunks;
  int get regionZ => z ~/ chunks;
  bool containsChunk(int chunkX, int chunkZ) =>
      chunkX >= x && chunkX < x + chunks && chunkZ >= z && chunkZ < z + chunks;
  late final _air = Uint8List.fromList([
    for (final id in palette) isAir(id) ? 1 : 0,
  ]);

  RegionVolume._(
    this.x,
    this.z,
    this.floor,
    this.height,
    this.chunks,
    this.palette,
    this._runs,
    this._offsets,
  );

  factory RegionVolume.read(Uint8List bytes) {
    const error = FormatException('Invalid Iris region');
    if (bytes.length < 24) throw error;
    final data = ByteData.sublistView(bytes);
    final x = data.getInt32(4), z = data.getInt32(8);
    final floor = data.getInt32(12);
    final height = data.getUint16(16), chunks = data.getUint16(18);
    final count = data.getUint32(20);
    if (data.getUint32(0) != 0x49525331 ||
        height < 1 ||
        height > 4064 ||
        ![4, 8, 32].contains(chunks) ||
        x % chunks != 0 ||
        z % chunks != 0 ||
        count < 1 ||
        count > 65535) {
      throw error;
    }
    int pos = 24;
    final palette = <String>[];
    for (int i = 0; i < count; i++) {
      if (pos + 2 > bytes.length) throw error;
      final size = data.getUint16(pos);
      pos += 2;
      if (size == 0 || pos + size > bytes.length) throw error;
      palette.add(utf8.decode(Uint8List.sublistView(bytes, pos, pos + size)));
      pos += size;
    }
    if ((bytes.length - pos) % 4 != 0) throw error;
    final raw = Uint8List.sublistView(bytes, pos);
    final runs = Uint32List.sublistView(
      raw.offsetInBytes % 4 == 0 ? raw : Uint8List.fromList(raw),
    );
    final width = chunks * 16;
    final offsets = Uint32List(width * width + 1);
    int column = 0, last = -1;
    for (var i = 0; i < runs.length; i++) {
      final entry = runs[i], y = entry & 65535;
      if (y == 0) {
        if (column == offsets.length - 1) throw error;
        offsets[column++] = i;
      } else if (column == 0 || y <= last) {
        throw error;
      }
      if (y >= height || entry >>> 16 >= count) throw error;
      last = y;
    }
    if (column != offsets.length - 1) throw error;
    offsets[column] = runs.length;
    return RegionVolume._(x, z, floor, height, chunks, palette, runs, offsets);
  }

  int _column(int u, int v) =>
      (((u >> 4) * chunks + (v >> 4)) << 8) + ((u & 15) << 4) + (v & 15);

  int _run(int column, int y) {
    int lo = _offsets[column], hi = _offsets[column + 1];
    while (hi - lo > 1) {
      final mid = (hi + lo) >> 1;
      if ((_runs[mid] & 65535) > y) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return lo;
  }

  String block(int u, int v, int y) {
    RangeError.checkValidIndex(u, this, 'x', width);
    RangeError.checkValidIndex(v, this, 'z', width);
    RangeError.checkValueInInterval(y, floor, floor + height - 1);
    return palette[_runs[_run(_column(u, v), y - floor)] >>> 16];
  }

  /// One stateful renderer per visible area. The cursor for a column only
  /// crosses the runs between the previous and requested heights.
  RegionRenderer renderer(Atlas atlas) => RegionRenderer._(this, atlas);
}

class Pixels {
  final int width, height;
  final Uint32List rgba;
  Pixels(this.width, this.height) : rgba = Uint32List(width * height);
  Uint8List png() => im.encodePng(
    im.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      numChannels: 4,
    ),
  );
}

/// Coordinates are measured on the unscaled 2:1 projection. A patch can
/// move with the camera even as the full-region backing image sharpens.
class RegionCrop {
  static bool enabled(double zoom, double ratio) =>
      zoom >= 3.5 && zoom * ratio >= 6;
  final int left, top, width, height, scale;
  const RegionCrop(this.left, this.top, this.width, this.height, this.scale);
  int get right => left + width;
  int get bottom => top + height;
  bool contains(RegionCrop r) =>
      scale >= r.scale &&
      left <= r.left &&
      top <= r.top &&
      right >= r.right &&
      bottom >= r.bottom;

  static RegionCrop? visible(
    int width,
    int height,
    double w,
    double h,
    double zoom,
    double dx,
    double dy,
    double ratio, {
    bool pad = true,
  }) {
    if (!enabled(zoom, ratio) || w <= 0 || h <= 0) return null;
    final fit = math.min(w / width, h / height);
    final unit = fit * zoom;
    final x = (dx + (w - fit * width) * zoom / 2);
    final y = (dy + (h - fit * height) * zoom / 2);
    final sx = w / unit, sy = h / unit;
    final left = (-x / unit).floor().clamp(0, width);
    final top = (-y / unit).floor().clamp(0, height);
    final right = ((w - x) / unit).ceil().clamp(0, width);
    final bottom = ((h - y) / unit).ceil().clamp(0, height);
    if (right <= left || bottom <= top) return null;
    // Extra border keeps short pans entirely on the current patch.
    final mx = (sx * .14).ceil(), my = (sy * .14).ceil();
    var scale = unit * ratio > 12 ? 32 : 16;
    while (scale > 8 &&
        (sx.ceil() + 2 * mx + 1) * (sy.ceil() + 2 * my + 1) * scale * scale >
            6500000) {
      scale ~/= 2;
    }
    final l = pad ? math.max(0, left - mx) : left,
        t = pad ? math.max(0, top - my) : top;
    final r = pad ? math.min(width, right + mx) : right,
        b = pad ? math.min(height, bottom + my) : bottom;
    return RegionCrop(l, t, r - l, b - t, scale);
  }
}

class RegionRenderer {
  final RegionVolume area;
  final Atlas _atlas;
  final _colors = <String, int>{};
  late final _base = Uint32List(area.palette.length);
  late final _cursor = Uint32List.fromList(area._offsets);
  late final _visible = Uint32List(area.width * area.width);
  late final _levels = Int32List(area.width * area.width);

  RegionRenderer._(this.area, this._atlas);

  late final _sprites = _Sprites(_atlas);
  late final int _origin = _extent();
  int _extent() {
    int peak = 0;
    for (int i = 1; i < area._offsets.length; i++) {
      final last = area._runs[area._offsets[i] - 1];
      if (area._air[last >>> 16] == 0) return area.height + 2;
      peak = math.max(peak, last & 65535);
    }
    return (peak + 3) & ~1;
  }

  int _color(int id) {
    if (_base[id] != 0) return _base[id];
    final name = area.palette[id].split('[').first.split(':').last;
    return _base[id] = _colors.putIfAbsent(name, () {
      int r = 0, g = 0, b = 0, count = 0;
      if (_atlas.blocks.contains(name)) {
        final tile = _atlas.render(name);
        for (final p in tile) {
          if (p.a == 0 || p.y >= 34) continue;
          r += p.r.toInt();
          g += p.g.toInt();
          b += p.b.toInt();
          count++;
        }
      }
      if (count == 0) {
        final rgb = Model.materialColor(name);
        return 0xff000000 | (rgb >> 16) | (rgb & 0xff00) | ((rgb & 255) << 16);
      }
      return 0xff000000 |
          (r ~/ count) |
          ((g ~/ count) << 8) |
          ((b ~/ count) << 16);
    });
  }

  static int _shade(int c, int light) =>
      0xff000000 |
      ((((c & 0xff00ff) * light) >>> 8) & 0xff00ff) |
      ((((c & 0xff00) * light) >>> 8) & 0xff00);

  Pixels render({int? cut, int turn = 0, int stride = 1}) {
    if (stride != 1 && stride != 2) throw ArgumentError.value(stride);
    final n = area.width ~/ stride;
    final limit = cut == null
        ? area.height - 1
        : (cut - area.floor).clamp(0, area.height - 1);
    final runs = area._runs, starts = area._offsets, air = area._air;
    final heights = _levels, visible = _visible, cursor = _cursor;
    final end = area.width - 1;
    for (int x = 0; x < n; x++) {
      for (int z = 0; z < n; z++) {
        final u = x * stride, v = z * stride;
        final column = switch (turn & 3) {
          1 => area._column(v, end - u),
          2 => area._column(end - u, end - v),
          3 => area._column(end - v, u),
          _ => area._column(u, v),
        };
        final bottom = starts[column], stop = starts[column + 1];
        int index = cursor[column];
        while (index > bottom && (runs[index] & 65535) > limit) {
          index--;
        }
        while (index + 1 < stop && (runs[index + 1] & 65535) <= limit) {
          index++;
        }
        cursor[column] = index;
        int y = limit;
        while (air[runs[index] >>> 16] == 1) {
          y = (runs[index] & 65535) - 1;
          if (index == bottom) break;
          index--;
        }
        final i = x * n + z;
        heights[i] = y;
        visible[i] = index;
      }
    }

    // A 2:1 projection. Keep the footprint fixed during slicing. Paint only
    // exposed walls, walking down to the next column or the region floor.
    final width = (2 * area.width + 4) ~/ stride;
    final result = Pixels(width, n + ((_origin + 4) ~/ stride));
    final pixels = result.rgba;
    final origin = _origin ~/ stride;
    for (int x = 0; x < n; x++) {
      for (int z = 0; z < n; z++) {
        final i = x * n + z;
        final y = heights[i];
        if (y < 0) continue;
        final row = origin + ((x + z) >> 1) - y ~/ stride;
        final offset = row * width + n + x - z + (stride == 1 ? 1 : 0);
        final a = z + 1 < n ? heights[i + 1] : -1;
        final b = x + 1 < n ? heights[i + n] : -1;
        final shadow =
            (x > 0 ? heights[i - n] - y : 0).clamp(0, 4) +
            (z > 0 ? heights[i - 1] - y : 0).clamp(0, 4);
        int index = visible[i];
        final color = _color(runs[index] >>> 16);
        final light = 254 - shadow * 12 - ((x * 13 ^ z * 37) & 7);
        pixels[offset] = pixels[offset + 1] = _shade(color, light);
        final depth = math.min(a, b);
        for (
          int level = y, pos = offset + width;
          level > depth;
          level -= stride, pos += width
        ) {
          while ((runs[index] & 65535) > level) {
            index--;
          }
          final id = runs[index] >>> 16;
          if (air[id] != 0) {
            final inner = _through(x, z, level, n, stride);
            if (inner < 0) continue;
            final color = _color(inner);
            if (level > a) pixels[pos] = _shade(color, 175);
            if (level > b) pixels[pos + 1] = _shade(color, 156);
            continue;
          }
          final side = _color(id);
          if (level > a) pixels[pos] = _shade(side, 196);
          if (level > b) pixels[pos + 1] = _shade(side, 152);
        }
      }
    }
    return result;
  }

  // A step along (-1, -1, -1) preserves both projection coordinates.
  // Trace only the gaps in exposed walls. A ray leaving the region without
  // hitting a block remains transparent, including under floating islands.
  int _through(int x, int z, int y, int n, int stride) {
    final runs = area._runs, air = area._air;
    int i = x * n + z;
    for (int d = math.min(x, z); d > 0; d--) {
      i -= n + 1;
      y -= stride;
      if (y < 0) break;
      if (_levels[i] < y) continue;
      int run = _visible[i];
      while ((runs[run] & 65535) > y) {
        run--;
      }
      final id = runs[run] >>> 16;
      if (air[id] == 0) return id;
    }
    return -1;
  }

  /// Refine the last full slice from its cached column cursors. Yield
  /// between strips so a change of level, template or camera can cancel it.
  Future<Pixels?> detail(
    Pixels base,
    int scale,
    int turn,
    bool Function() current, {
    RegionCrop? crop,
  }) async {
    final n = area.width;
    if (!const {2, 4, 8, 16, 32}.contains(scale)) {
      throw ArgumentError.value(scale);
    }
    final bounds = crop ?? RegionCrop(0, 0, base.width, base.height, scale);
    final width = bounds.width * scale;
    final height = bounds.height * scale;
    if (bounds.left < 0 ||
        bounds.top < 0 ||
        width <= 0 ||
        height <= 0 ||
        bounds.right > base.width ||
        bounds.bottom > base.height ||
        bounds.scale != scale ||
        base.width != 2 * n + 4 ||
        base.height != n + _origin + 4 ||
        width * height > 18000000 ||
        !current()) {
      return null;
    }
    final result = Pixels(width, height);
    final runs = area._runs, air = area._air;
    final tiles = List<Uint32List?>.filled(area.palette.length, null);
    final open = Uint8List.fromList(air);
    final water = Uint8List(area.palette.length);
    final terraces = <int, List<Uint32List>>{};
    final clock = Stopwatch()..start();
    // A close-up can use only a handful of a region's hundreds of states.
    // Resolve geometry lazily, including neighbours used for occlusion.
    void prepare(int id) {
      if (air[id] != 0 || tiles[id] != null) return;
      final name = area.palette[id];
      final tile = _sprites.tile(name, turn, scale * 2);
      tiles[id] = tile;
      // A cube occupies three quarters of its projected sprite. Cutout
      // foliage, slabs and fluids leave the block behind them visible.
      if (tile.where((p) => p >>> 24 == 255).length < 3 * scale * scale) {
        open[id] = 1;
      }
      final material = name.split('[').first.split(':').last;
      if (material == 'water') water[id] = 1;
      if (material == 'grass_block' && !name.contains('snowy=true')) {
        terraces[id] = _sprites.grassFaces(tile, scale);
      }
    }

    // Continue the grass texture down a single step onto grass. Check the
    // actual neighbour below flowers and leaves, even under a tree canopy.
    // A cliff, cut edge or bare dirt block retains its own texture.
    bool grassBelow(int i, int y) {
      if (y < 0 || _levels[i] < y) return false;
      int run = _visible[i];
      while ((runs[run] & 65535) > y) {
        run--;
      }
      final id = runs[run] >>> 16;
      prepare(id);
      return terraces.containsKey(id);
    }

    // Sweep the actual solid spans in this column and its two camera-facing
    // neighbours. Jump past buried intervals, but keep every exposed layer
    // under canopies, bridges, plants and overhangs. Paint back to front.
    final layers = Uint32List(area.height);
    for (int x = 0; x < n; x++) {
      if (clock.elapsedMilliseconds >= 7) {
        await Future<void>.delayed(Duration.zero);
        if (!current()) return null;
        clock.reset();
      }
      // Projected X is n + 1 + x - z. Only visit columns whose
      // two-unit sprite overlaps this window, including clipped edges.
      final firstZ = math.max(0, n + 2 + x - bounds.right);
      final endZ = math.min(n, n + 3 + x - bounds.left);
      for (int z = firstZ; z < endZ; z++) {
        final i = x * n + z;
        final row = (_origin - bounds.top) * scale + ((x + z - 1) * scale ~/ 2);
        final low = math.max(0, (row - height) ~/ scale);
        int level = math.min(_levels[i], row ~/ scale + 2);
        if (level < low) continue;
        final south = z + 1 < n ? _levels[i + 1] : -1;
        final east = x + 1 < n ? _levels[i + n] : -1;
        int index = _visible[i], count = 0;
        int a = south < 0 ? 0 : _visible[i + 1];
        int b = east < 0 ? 0 : _visible[i + n];
        bool top = true;
        while (level >= low) {
          while ((runs[index] & 65535) > level) {
            index--;
          }
          final entry = runs[index], id = entry >>> 16;
          if (air[id] != 0) {
            top = true;
            level = (entry & 65535) - 1;
            continue;
          }
          prepare(id);
          if (!top && level <= south && level <= east) {
            while ((runs[a] & 65535) > level) {
              a--;
            }
            while ((runs[b] & 65535) > level) {
              b--;
            }
            final l = runs[a], r = runs[b];
            final lId = l >>> 16, rId = r >>> 16;
            prepare(lId);
            prepare(rId);
            final fluid = water[id] != 0;
            if ((open[lId] == 0 || fluid && water[lId] != 0) &&
                (open[rId] == 0 || fluid && water[rId] != 0)) {
              level =
                  math.max(entry & 65535, math.max(l & 65535, r & 65535)) - 1;
              top = fluid && level < (entry & 65535);
              continue;
            }
          }
          layers[count++] = (id << 16) | level;
          top = open[id] != 0 && (water[id] == 0 || level == (entry & 65535));
          level--;
        }
        final left = (n + 1 + x - z - bounds.left) * scale;
        while (count > 0) {
          final layer = layers[--count];
          final id = layer >>> 16, y = layer & 65535;
          var sprite = tiles[id]!;
          if (terraces[id] case final faces?) {
            final leftGrass = z + 1 < n && grassBelow(i + 1, y - 1);
            final rightGrass = x + 1 < n && grassBelow(i + n, y - 1);
            sprite = faces[(leftGrass ? 1 : 0) | (rightGrass ? 2 : 0)];
          }
          result.blit(sprite, scale * 2, left, row - y * scale);
        }
      }
    }
    return result;
  }
}

/// Atlas faces are oriented and scaled once per material and zoom tier.
class _Sprites {
  final Atlas atlas;
  _Sprites(this.atlas);
  final _cache = <(String, int, int), Uint32List>{};

  // Project the pack's tinted top diamond onto either visible face. The
  // four variants keep the expensive texture sampling out of the draw loop.
  List<Uint32List> grassFaces(Uint32List tile, int scale) {
    final edge = scale * 2;
    final faces = [
      tile,
      for (int i = 1; i <= 3; i++) Uint32List.fromList(tile),
    ];
    for (int x = 0; x < edge; x++) {
      final right = x >= scale;
      final u = right ? x - scale : x;
      final start = scale - ((x + .5 - scale).abs() / 2).round();
      for (int v = 0; v < scale; v++) {
        final p = (start + v) * edge + x;
        final top = ((u + v) ~/ 2) * edge + scale + u - v - (u > v ? 1 : 0);
        final color = RegionRenderer._shade(tile[top], right ? 179 : 220);
        faces[right ? 2 : 1][p] = faces[3][p] = color;
      }
    }
    return faces;
  }

  Uint32List tile(String block, int turn, int edge) =>
      _cache.putIfAbsent((block, turn & 3, edge), () {
        final sprite = Model.blockSprite(atlas, block, turn, fallback: true);
        final pixels = Uint32List(edge * edge);
        final size = sprite.width == 68 ? 64 : sprite.width;
        final margin = (sprite.width - size) ~/ 2;
        final material = block.split('[').first.split(':').last;
        final fluid = edge <= 8 && material == 'water';
        final leaves =
            material.endsWith('_leaves') && size > edge && size % edge == 0;
        for (var i = 0; i < pixels.length; i++) {
          final x = ((i % edge + .5) * size / edge).floor();
          final y = ((i ~/ edge + .5) * size / edge).floor();
          final p = sprite.getPixel(margin + x, margin + y);
          if (leaves) {
            // Integrate alpha over the texel footprint. Point sampling repeats
            // the same oversized holes on every distant leaf block.
            final step = size ~/ edge;
            int red = 0, green = 0, blue = 0, alpha = 0;
            for (int v = y - step ~/ 2; v < y - step ~/ 2 + step; v++) {
              for (int u = x - step ~/ 2; u < x - step ~/ 2 + step; u++) {
                final sample = sprite.getPixel(margin + u, margin + v);
                final a = sample.a.toInt();
                alpha += a;
                red += sample.r.toInt() * a;
                green += sample.g.toInt() * a;
                blue += sample.b.toInt() * a;
              }
            }
            if (alpha != 0) {
              pixels[i] =
                  red ~/ alpha |
                  (green ~/ alpha) << 8 |
                  (blue ~/ alpha) << 16 |
                  (alpha ~/ (step * step)) << 24;
            }
            continue;
          }
          if (fluid && p.a > 0) {
            // A single bright texel repeated on every water block reads as
            // a dot grid. Average the covered texels, keeping the silhouette
            // and translucency of the original water model.
            final radius = size ~/ edge ~/ 2;
            int red = 0, green = 0, blue = 0, count = 0;
            for (int v = y - radius; v < y + radius; v++) {
              for (int u = x - radius; u < x + radius; u++) {
                final sample = sprite.getPixel(margin + u, margin + v);
                if (sample.a == 0) continue;
                red += sample.r.toInt();
                green += sample.g.toInt();
                blue += sample.b.toInt();
                count++;
              }
            }
            pixels[i] =
                red ~/ count |
                (green ~/ count) << 8 |
                (blue ~/ count) << 16 |
                p.a.toInt() << 24;
            continue;
          }
          pixels[i] =
              p.r.toInt() |
              p.g.toInt() << 8 |
              p.b.toInt() << 16 |
              p.a.toInt() << 24;
        }
        return pixels;
      });
}

extension on Pixels {
  void blit(Uint32List sprite, int edge, int left, int top) {
    final x0 = math.max(0, -left), x1 = math.min(edge, width - left);
    final y0 = math.max(0, -top), y1 = math.min(edge, height - top);
    for (int y = y0; y < y1; y++) {
      int pos = (top + y) * width + left + x0;
      int i = y * edge + x0;
      for (int x = x0; x < x1; x++, i++, pos++) {
        final pixel = sprite[i], alpha = pixel >>> 24;
        if (alpha == 0) continue;
        final back = rgba[pos];
        if (alpha == 255 || back == 0) {
          rgba[pos] = pixel;
        } else {
          final behind = (back >>> 24) * (255 - alpha) ~/ 255;
          final total = alpha + behind;
          int channel(int shift) =>
              (((pixel >>> shift) & 255) * alpha +
                  ((back >>> shift) & 255) * behind) ~/
              total;
          rgba[pos] =
              channel(0) | channel(8) << 8 | channel(16) << 16 | total << 24;
        }
      }
    }
  }
}

/// Small textured location previews use the same persistent sprite cache as
/// zoomed regions. The viewport follows the cut, with a fixed block scale.
class ChunkRenderer {
  final Chunk chunk;
  final _Sprites _sprites;
  ChunkRenderer(this.chunk, Atlas atlas) : _sprites = _Sprites(atlas);

  Pixels render({int? cut, int turn = 0, int scale = 16}) {
    final levels = List.generate(256, (i) => chunk.surface(i, cut));
    final peak = levels.reduce(math.max);
    final base = math.max(0, levels.reduce(math.min) - 3);
    final span = math.max(16, peak - base);
    // Keep full atlas resolution for tall trees even at maximum zoom.
    final size = math.max(1, math.min(scale, 8192 ~/ (span + 20)));
    final frame = Pixels(34 * size, (span + 20) * size);
    final top = (span + peak - base) ~/ 2 + 1;
    for (int x = 0; x < 16; x++) {
      for (int z = 0; z < 16; z++) {
        final i = switch (turn & 3) {
          1 => z * 16 + 15 - x,
          2 => 255 - x * 16 - z,
          3 => (15 - z) * 16 + x,
          _ => x * 16 + z,
        };
        for (int y = base; y <= levels[i]; y++) {
          final block = chunk.block(i, y);
          if (isAir(block)) continue;
          frame.blit(
            _sprites.tile(block, turn, 2 * size),
            2 * size,
            (16 + x - z) * size,
            (top - y + base) * size + ((x + z) * size ~/ 2),
          );
        }
      }
    }
    return frame;
  }
}
