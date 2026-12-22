import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'materials.dart' show inlineStates;
import 'preview.dart';

part 'orbit.dart';
part 'region_difference.dart';
part 'slice.dart';
part 'walk.dart';
part 'voxel_ray.dart';
part 'overhangs.dart';

/// One chunk-aligned area. Runs start at the inclusive floor of each material,
/// including air. A slice can therefore expose caves without re-running Iris.
class RegionVolume {
  final int x, z, floor, height, chunks;
  final List<String> palette;
  final Uint32List _runs, _offsets;
  // Objects only allocate occupied columns. Index zero is the empty column.
  final Map<int, int>? _modelColumns;
  final int? modelSpan;
  final int? _modelX, _modelZ;
  final SliceBox? _modelLimits;
  int get startX => _modelX ?? x * 16;
  int get startZ => _modelZ ?? z * 16;
  late final SliceBox limits = _modelLimits ?? (
    x: (startX, startX + width - 1),
    y: (floor, floor + height - 1),
    z: (startZ, startZ + width - 1),
  );
  SliceBox local(SliceBox box) => (
    x: box.x.shift(-startX), y: box.y.shift(-floor), z: box.z.shift(-startZ),
  );
  final Uint32List? _chunkColumns;
  final List<int>? diagnosticColors;
  late final int width = modelSpan ?? chunks * 16;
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
    this._offsets, [
    this._modelColumns,
    this.modelSpan,
    this._chunkColumns,
    this.diagnosticColors,
    this._modelX, this._modelZ, this._modelLimits,
  ]);

  /// Reuse the generator's runs and chunk addressing. Only gaps between
  /// terrain layers count, so open sky and surface oceans stay invisible.
  late final RegionVolume cavities = _invert();
  late final RegionVolume caveFluids = _invert(fluidsOnly: true);
  RegionVolume _invert({bool fluidsOnly = false}) {
    final kinds = <int>[];
    for (final block in palette) {
      final name = block.split('[').first.split(':').last;
      kinds.add(isAir(block) ? 1 : switch (name) {
        _ when _waterKind(block) != 0 => 2,
        'lava' => 3,
        _ when name.endsWith('_leaves') || name.endsWith('_log') ||
            name.endsWith('_wood') || name.endsWith('_sapling') ||
            name.endsWith('_grass') || name.endsWith('_flower') ||
            const {'grass', 'vine', 'snow', 'fern', 'lily_pad', 'leaf_litter',
              'dandelion', 'poppy', 'moss_carpet', 'bamboo'}.contains(name) => -1,
        _ => 0,
      });
    }
    final offsets = Uint32List(_offsets.length);
    final runs = Uint32List(_runs.length);
    int length = 0;
    for (var i = 1; i < _offsets.length; i++) {
      final start = _offsets[i-1], end = _offsets[i];
      var roof = end-1;
      while (roof >= start && kinds[_runs[roof] >>> 16] != 0) { roof--; }
      var grounded = false;
      int previous = -1;
      for (var j = start; j < end; j++) {
        final entry = _runs[j], kind = kinds[entry >>> 16];
        if (kind == 0) grounded = true;
        final id = grounded && j < roof && kind > (fluidsOnly ? 1 : 0) ? kind : 0;
        if (id == previous) continue;
        runs[length++] = (entry & 65535) | (id << 16);
        previous = id;
      }
      offsets[i] = length;
    }
    return RegionVolume._(x,z,floor,height,chunks,
      const ['air','opening','water','lava'], Uint32List.sublistView(runs,0,length), offsets, _modelColumns,
      modelSpan, _chunkColumns, const [0,0x83ebcf,0x489bff,0xff6935], _modelX, _modelZ, _modelLimits);
  }

  late final bool hasOpenings = _runs.any((entry) => entry >>> 16 != 0);

  /// Starting a section at the build ceiling would usually show empty sky.
  /// Choose the layer with the most visible cells using interval endpoints.
  late final int busiestLayer = () {
    final changes = Int32List(height+1);
    for(int i=1;i<_offsets.length;i++){
      var end=height;
      for(int k=_offsets[i]-1;k>=_offsets[i-1];k--){
        final entry=_runs[k],start=entry&65535;
        if(_air[entry>>>16]==0){
          changes[start]++;
          changes[end]--;
        }
        end=start;
      }
    }
    int count=0,peak=0,layer=height~/2;
    for(int i=0;i<height;i++){
      count+=changes[i];
      if(count>peak){peak=count;layer=i;}
    }
    return floor+layer;
  }();

  /// An isolated, color-coded cubic field, in the same order as Iris chunks.
  factory RegionVolume.field(int size,int floor,int Function(int,int,int) color) {
    if (size < 16 || size % 16 != 0) throw ArgumentError.value(size,'size');
    final ids = <int,int>{0:0};
    final offsets = Uint32List(size*size+1);
    final runs = <int>[];
    var column = 0;
    for (int cx=0;cx<size;cx+=16) {
      for (int cz=0;cz<size;cz+=16) {
        for (int x=cx;x<cx+16;x++) {
          for (int z=cz;z<cz+16;z++) {
            offsets[column++] = runs.length;
            var last = -1;
            for (int y=0;y<size;y++) {
              final rgb = color(x,y,z);
              if (rgb == last) continue;
              final id = ids.putIfAbsent(rgb,()=>ids.length);
              if (id > 65535) throw const FormatException('Field palette overflow');
              runs.add(id<<16 | y);
              last = rgb;
            }
          }
        }
      }
    }
    offsets.last = runs.length;
    return RegionVolume._(0,0,floor,size,size~/16,
      ['air',for(final c in ids.keys.skip(1)) '#${c.toRadixString(16).padLeft(6,'0')}'],
      Uint32List.fromList(runs),offsets,null,size,null,ids.keys.toList());
  }

  /// Encode an object in the same vertical runs the region camera reads.
  /// Preserve signed Y coordinates and air gaps independently of file order.
  factory RegionVolume.model(Model model) {
    final size = model.size;
    final span = math.max(1, math.max(size.width, size.depth));
    final chunks = (span + 15) ~/ 16;
    final width = span;
    var minX = model.voxels.firstOrNull?.x ?? 0;
    var minZ = model.voxels.firstOrNull?.z ?? 0;
    var floor = model.voxels.firstOrNull?.y ?? 0;
    for (final v in model.voxels) {
      minX = math.min(minX, v.x);
      minZ = math.min(minZ, v.z);
      floor = math.min(floor, v.y);
    }
    final dx = (width - size.width) ~/ 2 - minX;
    final dz = (width - size.depth) ~/ 2 - minZ;
    final ids = <String, int>{'air': 0};
    final stacks = <int, Map<int, int>>{};
    for (final v in model.voxels) {
      final key = (v.x + dx) * width + v.z + dz;
      final id = ids.putIfAbsent(v.block, () => ids.length);
      (stacks[key] ??= {})[v.y - floor] = id;
    }
    if (size.height > 65536 || ids.length > 65536) {
      throw const FormatException('Object exceeds the layer or palette range.');
    }
    final columns = <int, int>{};
    final offsets = <int>[0];
    final runs = <int>[0];
    for (final entry in stacks.entries) {
      columns[entry.key] = offsets.length;
      offsets.add(runs.length);
      final levels = entry.value.keys.toList()..sort();
      var last = -1;
      if (levels.first != 0) runs.add(0);
      for (final y in levels) {
        final id = entry.value[y]!;
        if (last >= 0 && y != last + 1) runs.add(last + 1);
        if (last < 0 || y != last + 1 || runs.last >>> 16 != id) {
          runs.add(id << 16 | y);
        }
        last = y;
      }
      if (last + 1 < size.height) runs.add(last + 1);
    }
    offsets.add(runs.length);
    return RegionVolume._(0, 0, floor, math.max(1, size.height), chunks,
        ids.keys.toList(), Uint32List.fromList(runs), Uint32List.fromList(offsets),
        columns, span, null, null, -dx, -dz, (
          x: (minX, minX + math.max<int>(1,size.width) - 1),
          y: (floor, floor + math.max<int>(1,size.height) - 1),
          z: (minZ, minZ + math.max<int>(1,size.depth) - 1),
        ));
  }

  factory RegionVolume.chunk(Chunk chunk) {
    final offsets=Uint32List(257),runs=<int>[];
    final ids={for(final (i,block) in chunk.palette.indexed) block:i};
    for(int i=0;i<256;i++){
      offsets[i]=runs.length;
      int last=-1;
      for(int y=0;y<chunk.height;y++){
        final id=ids[chunk.block(i,y)]!;
        if(id!=last) runs.add(id<<16|y);
        last=id;
      }
    }
    offsets.last=runs.length;
    return RegionVolume._(chunk.x,chunk.z,chunk.minY,chunk.height,1,chunk.palette,
      Uint32List.fromList(runs),offsets,null,16);
  }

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

  int _column(int u, int v) {
    if (_modelColumns case final columns?) return columns[u * width + v] ?? 0;
    final chunk = (u >> 4) * chunks + (v >> 4);
    return (_chunkColumns?[chunk] ?? (chunk << 8)) + ((u & 15) << 4) + (v & 15);
  }

  /// Build the same chunk-major runs used by Iris, without allocating a
  /// dense 512 × 512 × world-height buffer for the offline estimate.
  static Future<RegionVolume> estimate(
    int x, int z, int floor, int height, List<String> palette,
    void Function(int u, int v, void Function(int y, int material) emit) column,
    bool Function() active,
  ) async {
    const width = 512;
    final offsets = Uint32List(width * width + 1);
    var runs = Uint32List(width * width * 5);
    int count = 0;
    void emit(int y, int material) {
      if (count == runs.length) {
        runs = Uint32List(count * 2)..setAll(0, runs);
      }
      runs[count++] = (material << 16) | y;
    }
    for (int i = 0; i < width * width; i++) {
      if (i % 16384 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (!active()) throw const FormatException('Estimate cancelled');
      }
      offsets[i] = count;
      column(((i >> 13) << 4) | ((i >> 4) & 15),
          ((i >> 4) & 496) | (i & 15), emit);
    }
    offsets.last = count;
    return RegionVolume._(x, z, floor, height, 32, palette,
        Uint32List.sublistView(runs, 0, count), offsets);
  }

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

/// Append aligned 8×8 groups as Iris completes them. Unfinished chunks point
/// at a shared air chunk. Published slices never mutate under a moving camera.
class RegionStream {
  final int x, z;
  final _ids = <String, int>{'minecraft:air': 0};
  final _chunks = Uint32List(1024);
  final _offsets = Uint32List(1025 * 256 + 1);
  var _runs = Uint32List(1024 * 256 * 4);
  int _length = 256, _columns = 256;
  int? _floor, _height;

  RegionStream(this.x, this.z) {
    for (var i = 0; i <= 256; i++) {
      _offsets[i] = i;
    }
  }

  RegionVolume append(RegionVolume tile) {
    final dx = tile.x - x, dz = tile.z - z;
    _floor ??= tile.floor;
    _height ??= tile.height;
    if (tile.chunks != 8 || dx < 0 || dx > 24 || dz < 0 || dz > 24 ||
        dx % 8 != 0 || dz % 8 != 0 || tile.floor != _floor ||
        tile.height != _height || _chunks[dx * 32 + dz] != 0) {
      throw const FormatException('Unexpected region tile returned by Iris');
    }
    final remap = [for (final key in tile.palette)
      _ids.putIfAbsent(key, () => _ids.length) << 16];
    if (_ids.length > 65536) throw const FormatException('Region palette overflow');
    final end = _length + tile._runs.length;
    if (end > _runs.length) {
      _runs = Uint32List(math.max(end, _runs.length * 2))..setAll(0, _runs);
    }
    for (int i = 0; i < 64; i++) {
      _chunks[(dx + i ~/ 8) * 32 + dz + i % 8] = _columns + i * 256;
    }
    for (int i = 1; i < tile._offsets.length; i++) {
      _offsets[++_columns] = _length + tile._offsets[i];
    }
    for (final run in tile._runs) {
      _runs[_length++] = remap[run >>> 16] | (run & 65535);
    }
    return RegionVolume._(x, z, tile.floor, tile.height, 32, _ids.keys.toList(),
        Uint32List.sublistView(_runs, 0, _length),
        Uint32List.sublistView(_offsets, 0, _columns + 1),
        null, null, Uint32List.fromList(_chunks));
  }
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
    int? modelScale,
  }) {
    if ((modelScale==null && !enabled(zoom, ratio)) || w<=0 || h<=0) return null;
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
    if(modelScale!=null) {
      if(unit*ratio<=modelScale) return null;
      scale=1;
      while(scale<128 && scale<unit*ratio) {
        scale*=2;
      }
    }
    while (scale > (modelScale==null ? 8 : 1) &&
        math.min(width,sx.ceil() + 2 * mx + 1) * math.min(height,sy.ceil() + 2 * my + 1) * scale * scale >
            6500000) {
      scale ~/= 2;
    }
    if(modelScale!=null && scale<=modelScale) return null;
    final l = pad ? math.max(0, left - mx) : left,
        t = pad ? math.max(0, top - my) : top;
    final r = pad ? math.min(width, right + mx) : right,
        b = pad ? math.min(height, bottom + my) : bottom;
    return RegionCrop(l, t, r - l, b - t, scale);
  }
}

/// Keep the projected geometry and lighting stable between the overview and
/// a high-density patch. Oversized models retain their normal PNG overview.
class ModelScene {
  final _Sprites _sprites;
  final int turn;
  final List<({int x,int y,int light,String block})> _faces=[];
  late final int width,height;
  ModelScene(Atlas atlas,Model model,this.turn):_sprites=_Sprites(atlas) {
    final frame=model.project(turn);
    width=frame.width;
    height=frame.height;
    final peaks=<(int,int),int>{};
    for(final v in model.voxels) {
      if(isAir(v.block)) continue;
      final key=(v.x,v.z);
      if((peaks[key]??v.y)<=v.y) peaks[key]=v.y;
    }
    for(final p in frame.points) {
      final v=p.voxel;
      if(isAir(v.block)) continue;
      // Sample the canopy in the light direction. Nearby elevated blocks
      // cast a stronger shadow than distant foliage.
      int shadow=0;
      for(int d=0;d<=5;d++) {
        final y=peaks[(v.x-d,v.z-(d>>1))];
        if(y!=null && y>v.y+d) shadow+=d==0 ? 27 : 10;
      }
      _faces.add((x:p.u-frame.left,y:p.v-frame.top,light:256-shadow,block:v.block));
    }
  }

  int overviewScale(int pixels) =>
      (pixels~/math.max(width,height)).clamp(0,16);

  Iterable<void> _paint(Pixels pixels,RegionCrop crop) sync* {
    final edge=4*crop.scale;
    final clock=Stopwatch()..start();
    for(final face in _faces) {
      if(clock.elapsedMilliseconds>=8) {
        yield null;
        clock.reset();
      }
      if(face.x+2<=crop.left || face.x-2>=crop.right ||
          face.y+2<=crop.top || face.y-2>=crop.bottom) {
        continue;
      }
      pixels.blit(_sprites.tile(face.block,turn,edge),edge,
        (face.x-2-crop.left)*crop.scale,(face.y-2-crop.top)*crop.scale,light:face.light);
    }
  }

  Pixels overview(int scale) {
    final pixels=Pixels(width*scale,height*scale);
    for(final _ in _paint(pixels,RegionCrop(0,0,width,height,scale))) {}
    return pixels;
  }

  Future<Pixels?> detail(RegionCrop crop,bool Function() current) async {
    if(!current()) return null;
    final result=Pixels(crop.width*crop.scale,crop.height*crop.scale);
    for(final _ in _paint(result,crop)) {
      await Future<void>.delayed(Duration.zero);
      if(!current()) return null;
    }
    return result;
  }
}

class RegionRenderer {
  final RegionVolume area;
  final Atlas _atlas;
  final _colors = <String, int>{};
  late final _base = Uint32List(area.palette.length);
  late final _coverage=Uint16List(area.palette.length);
  late final _cursor = Uint32List.fromList(area._offsets);
  late final _visible = Uint32List(area.width * area.width);
  late final _levels = Int32List(area.width * area.width);

  RegionRenderer._(this.area, this._atlas);

  late final _sprites = _Sprites(_atlas);
  late final int _origin = _extent();
  int get surfaceY => area.floor + math.min(area.height-1, _origin-2);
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
    if (area.diagnosticColors case final colors?) {
      final rgb = colors[id];
      _coverage[id] = 256;
      return _base[id] = 0xff000000 | (rgb >> 16) | (rgb & 0xff00) | ((rgb & 255) << 16);
    }
    final block = area.palette[id];
    final name = block.split('[').first.split(':').last;
    return _base[id] = _colors.putIfAbsent(block, () {
      int r = 0, g = 0, b = 0, count = 0;
      if (_atlas.blocks.contains(name)) {
        final tile = Model.blockSprite(_atlas, block, 0);
        for (final p in tile) {
          // Prefer the lit top. Very low models such as lily pads sit
          // entirely below the midpoint, so sample their visible pixels too.
          if (p.y == tile.height ~/ 2 && p.x == 0 && count != 0) break;
          if (p.a == 0) continue;
          r += p.r.toInt();
          g += p.g.toInt();
          b += p.b.toInt();
          count++;
        }
      }
      if (count == 0) {
        _coverage[id]=256;
        final rgb = Model.materialColor(name);
        return 0xff000000 | (rgb >> 16) | (rgb & 0xff00) | ((rgb & 255) << 16);
      }
      _coverage[id]=(count~/6).clamp(0,256);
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

  /// One pixel per block. Vertical sections keep positive Y at the top.
  Pixels section(String axis,int coordinate,{SliceBox? bounds}) {
    final box = area.local(bounds ?? area.limits);
    final width=area.width;
    final runs=area._runs, offsets=area._offsets, air=area._air;
    final result=Pixels(width,axis=='Y' ? width : area.height);
    if(axis=='Y'){
      final y=coordinate-area.floor;
      RangeError.checkValueInInterval(y,0,area.height-1);
      for(int z=box.z.$1;z<=box.z.$2;z++){
        for(int x=box.x.$1;x<=box.x.$2;x++){
          final id=runs[area._run(area._column(x,z),y)]>>>16;
          if(air[id]==0) result.rgba[z*width+x]=_color(id);
        }
      }
      return result;
    }
    final across=axis=='X';
    final at=coordinate-(across ? area.startX : area.startZ);
    RangeError.checkValueInInterval(at,0,width-1);
    final range=across ? box.z : box.x;
    for(int i=range.$1;i<=range.$2;i++){
      final column=across ? area._column(at,i) : area._column(i,at);
      var end=area.height;
      for(int k=offsets[column+1]-1;k>=offsets[column];k--){
        final entry=runs[k], start=entry&65535, id=entry>>>16;
        if(air[id]==0) {
          final color=_color(id);
          for(int y=math.max(start,box.y.$1);y<end && y<=box.y.$2;y++){
            result.rgba[(area.height-y-1)*width+i]=color;
          }
        }
        end=start;
      }
    }
    return result;
  }

  // In a distant view a flower occupies only a fraction of its cell.
  // Keep the underlying surface visible through the missing texels.
  int _surfaceColor(int index,int y) {
    final runs=area._runs;
    final id=runs[index]>>>16;
    final front=_color(id);
    final alpha=_coverage[id];
    if(alpha>=256 || y==0 || (runs[index]&65535)!=y || index==0) return front;
    final under=runs[index-1]>>>16;
    if(area._air[under]!=0) return front;
    return _shade(front,alpha)+(_shade(_color(under),256-alpha)&0xffffff);
  }

  int _lowest = 0;
  Pixels render({int? cut, int turn = 0, int stride = 1, SliceBox? bounds}) {
    final box = area.local((bounds ?? area.limits).withCut('Y',cut));
    _lowest = box.y.$1;
    if (stride != 1 && stride != 2) throw ArgumentError.value(stride);
    final n = area.width ~/ stride;
    final limit = box.y.$2;
    final runs = area._runs, starts = area._offsets, air = area._air;
    final heights = _levels, visible = _visible, cursor = _cursor;
    final end = area.width - 1;
    for (int x = 0; x < n; x++) {
      for (int z = 0; z < n; z++) {
        final u = x * stride, v = z * stride;
        final (bx,bz) = switch (turn & 3) {
          1 => (v, end - u),
          2 => (end - u, end - v),
          3 => (end - v, u),
          _ => (u, v),
        };
        if (!box.x.contains(bx) || !box.z.contains(bz)) {
          heights[x*n+z] = -1;
          continue;
        }
        final column = area._column(bx,bz);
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
        heights[i] = y < _lowest ? -1 : y;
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
        final color = y == _lowest ? _color(runs[index]>>>16) : _surfaceColor(index,y);
        final light = 254 - shadow * 12 - ((x * 13 ^ z * 37) & 7);
        pixels[offset] = pixels[offset + 1] = _shade(color, light);
        final depth = math.max(_lowest-1,math.min(a, b));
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
          final side = level==y ? color : _color(id);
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
      if (y < _lowest) break;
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
    // Waterlogged cells close a fluid boundary like water, but still have
    // geometry to paint. Only pure liquid can be skipped as an interior run.
    final water = Uint8List.fromList([
      for (final block in area.palette) _waterKind(block),
    ]);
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
      if (material == 'grass_block' && !name.contains('snowy=true')) {
        terraces[id] = _sprites.grassFaces(tile, scale);
      }
    }

    // Continue the grass texture down a single step onto grass. Check the
    // actual neighbour below flowers and leaves, even under a tree canopy.
    // A cliff, cut edge or bare dirt block retains its own texture.
    bool grassBelow(int i, int y) {
      if (y < _lowest || _levels[i] < y) return false;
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
        final low = math.max(_lowest, (row - height) ~/ scale);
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
          if (!top && water[id] != 2 && level <= south && level <= east) {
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
          top = open[id] != 0 && (water[id] == 0 ||
              level == (entry & 65535) && level > 0 &&
                  water[runs[index - 1] >>> 16] == 0);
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

int _waterKind(String block) {
  final id = block.split('[').first.split(':').last;
  if (id == 'water' || id == 'bubble_column') return 1;
  final state = block.contains('waterlogged=true') ? 'true' :
      block.contains('waterlogged=false') ? 'false' : null;
  return Atlas.containsWater(id, state) ? 2 : 0;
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

  int _bytes = 0;
  Uint32List tile(String block, int turn, int edge) =>
      _cache.putIfAbsent((block, turn & 3, edge), () {
        _bytes += edge*edge*4;
        if(_bytes>32000000) {
          _cache.clear();
          _bytes=edge*edge*4;
        }
        final density = (edge ~/ 64).clamp(1,8);
        final sprite = Model.blockSprite(atlas, block, turn, fallback: true,density:density);
        final pixels = Uint32List(edge * edge);
        final size = sprite.width == 68*density ? 64*density : sprite.width;
        final margin = (sprite.width - size) ~/ 2;
        final material = block.split('[').first.split(':').last;
        final fluid = edge <= 8 && _waterKind(block) != 0;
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
  void blit(Uint32List sprite, int edge, int left, int top,{int light=256}) {
    final x0 = math.max(0, -left), x1 = math.min(edge, width - left);
    final y0 = math.max(0, -top), y1 = math.min(edge, height - top);
    for (int y = y0; y < y1; y++) {
      int pos = (top + y) * width + left + x0;
      int i = y * edge + x0;
      for (int x = x0; x < x1; x++, i++, pos++) {
        final sample = sprite[i], alpha = sample >>> 24;
        if (alpha == 0) continue;
        final pixel=light==256 ? sample :
            (RegionRenderer._shade(sample,light)&0xffffff) | (alpha<<24);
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

  Pixels render({int? cut, int turn = 0, int scale = 16, SliceBox? bounds}) {
    final box = (bounds ?? chunk.limits).withCut('Y',cut);
    final levels = List.generate(256, (i) => chunk.surface(i, box.y.$2));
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
        if (!box.x.contains(chunk.x*16+i~/16) || !box.z.contains(chunk.z*16+i%16)) continue;
        for (int y = math.max(base,box.y.$1-chunk.minY); y <= levels[i]; y++) {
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
