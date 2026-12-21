import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'iob.dart';
import 'jigsaw_kits.dart';
import 'pack.dart';
import 'preview.dart';

typedef GridPoint = ({int x, int y, int z});
const origin = (x: 0, y: 0, z: 0);
const _steps = <GridPoint>[
  (x: 0, y: 0, z: -1),
  (x: 1, y: 0, z: 0),
  (x: 0, y: 0, z: 1),
  (x: -1, y: 0, z: 0),
  (x: 0, y: 1, z: 0),
  (x: 0, y: -1, z: 0),
];

int _int(dynamic value, [int fallback = 0]) =>
    value is num && value.isFinite ? value.round() : fallback;
String _string(dynamic value, [String fallback = '']) =>
    value is String ? value : fallback;
List<Json> jigItems(dynamic list) =>
    list is List ? list.whereType<Json>().toList() : [];
GridPoint readPoint(dynamic value) => value is Json
    ? (x: _int(value['x']), y: _int(value['y']), z: _int(value['z']))
    : origin;

extension GridMath on GridPoint {
  GridPoint rotate(int spin) => switch (spin % 4) {
    1 => (x: -z, y: y, z: x),
    2 => (x: -x, y: y, z: -z),
    3 => (x: z, y: y, z: -x),
    _ => this,
  };
  GridPoint plus(GridPoint b) => (x: x + b.x, y: y + b.y, z: z + b.z);
  GridPoint minus(GridPoint b) => (x: x - b.x, y: y - b.y, z: z - b.z);
  GridPoint get center => (x: x ~/ 2, y: y ~/ 2, z: z ~/ 2);
  GridPoint get last => (x: x - 1, y: y - 1, z: z - 1);
  Json get json => {'x': x, 'y': y, 'z': z};
  String get coords => '$x, $y, $z';
  bool contains(GridPoint v) =>
      v.x >= 0 && v.x < x && v.y >= 0 && v.y < y && v.z >= 0 && v.z < z;
}

int _face(dynamic id) => directions.indexOf(_string(id));
int _turn(int face, int spin) =>
    face < 0 || face > 3 ? face : (face + spin) % 4;
int _opposite(int face) => face < 4
    ? (face + 2) % 4
    : face == 4
    ? 5
    : 4;

/// A rotation here is a clockwise quarter turn. Iris reports positive Y
/// rotations counterclockwise, including the preview's physical fit labels.
class JigSocket {
  final Json raw;
  final int index, face, top;
  final GridPoint position;
  JigSocket(this.raw, this.index)
    : face = _face(raw['direction']),
      top = _face(raw['top']),
      position = readPoint(raw['position']);
  String get name => _string(raw['name']);
  String get target => _string(raw['targetName']);
  String get channel => _string(raw['channel']);
  String get pool => _string(raw['pool']);
  bool get aligned => raw['joint'] == 'ALIGNED';
  int get priority => _int(raw['selectionPriority']);
  String get label =>
      '${index + 1}   ${face < 0 ? "?" : directions[face].split("_").first}   (${position.coords})';
  String? issue(GridPoint size) {
    if (size == origin) return 'Missing object';
    if (raw['position'] is! Json || !size.contains(position)) {
      return 'Position outside the object';
    }
    if (face < 0 || top < 0) return 'Missing direction or top';
    if (pool.isEmpty) return 'Missing pool';
    return null;
  }

  bool fits(JigSocket other, int otherSpin, [int spin = 0]) {
    return channel == other.channel &&
        target == other.name &&
        face >= 0 &&
        other.face >= 0 &&
        _opposite(_turn(face, spin)) == _turn(other.face, otherSpin) &&
        (!aligned || _turn(top, spin) == _turn(other.top, otherSpin));
  }
}

class JigPiece {
  final String key;
  final Json raw;
  final GridPoint size;
  JigPiece(this.key, this.raw, this.size);
  String get object => _string(raw['object']);
  bool get rotatable => raw['rotatable'] != false;
  bool get collidable => raw['collidable'] != false;
  Json get rules => raw['rules'] is Json ? raw['rules'] : {};
  bool get terminal => rules['terminal'] == true;
  late final sockets = <JigSocket>[
    if (raw['connectors'] is List)
      for (final (i, v) in (raw['connectors'] as List).indexed)
        if (v is Json) JigSocket(v, i),
  ];
  late final ordered = [...sockets]
    ..sort((a, b) {
      final n = b.priority.compareTo(a.priority);
      return n == 0 ? a.index.compareTo(b.index) : n;
    });
  GridPoint offset(JigSocket socket, int spin, bool planar) {
    if (planar && socket.face < 4 && socket.face >= 0) {
      final dims = spin.isEven ? size : (x: size.z, y: size.y, z: size.x);
      return readPoint(
        facePosition(dims.x, dims.y, dims.z, _turn(socket.face, spin)),
      ).minus(dims.center);
    }
    return socket.position.minus(size.center).rotate(spin);
  }
}

class JigFit {
  final String pool;
  final Json entry;
  final JigPiece? piece;
  final int? socket, degrees;
  final String? issue;
  JigFit(
    this.pool,
    this.entry,
    this.piece, {
    this.socket,
    this.degrees,
    this.issue,
  });
  String get description => issue ?? 'Fits #${socket! + 1} at $degrees°';
}

class JigGraph {
  final Pack pack;
  final _docs = <String, Json?>{}, _pieces = <String, JigPiece?>{};
  JigGraph(this.pack);
  Json? doc(String path) => _docs.putIfAbsent(path, () {
    if (!pack.files.containsKey(path)) return null;
    try {
      return pack.read(path);
    } on FormatException {
      return null;
    }
  });
  GridPoint dimensions(String object) {
    final bytes = pack.files['objects/$object.iob'];
    if (bytes == null || bytes.length < 12) return origin;
    final data = ByteData.sublistView(bytes);
    final dims = (
      x: data.getInt32(0),
      y: data.getInt32(4),
      z: data.getInt32(8),
    );
    return dims.contains(origin) ? dims : origin;
  }

  JigPiece? piece(String key) => _pieces.putIfAbsent(key, () {
    final d = doc('jigsaw-pieces/$key.json');
    return d == null
        ? null
        : JigPiece(key, d, dimensions(_string(d['object'])));
  });
  Json? pool(String key) => doc('jigsaw-pools/$key.json');
  Iterable<JigFit> candidates(JigPiece owner, JigSocket selected) sync* {
    final invalid = selected.issue(owner.size);
    if (invalid != null) {
      yield JigFit(selected.pool, {}, null, issue: invalid);
      return;
    }
    final seen = <String>{};
    String next = selected.pool;
    while (next.isNotEmpty) {
      if (!seen.add(next)) {
        yield JigFit(next, {}, null, issue: 'Fallback loop at $next');
        break;
      }
      final row = pool(next);
      if (row == null) {
        yield JigFit(next, {}, null, issue: 'Missing pool $next');
        break;
      }
      final entries = jigItems(row['pieces']);
      for (final e in entries) {
        if (e['empty'] == true) {
          yield JigFit(next, e, null, issue: 'Ends branch');
          continue;
        }
        final p = piece(_string(e['piece']));
        if (p == null || p.size == origin) {
          yield JigFit(
            next,
            e,
            p,
            issue: p == null ? 'Missing piece' : 'Missing object',
          );
          continue;
        }
        JigFit? best;
        var named = false, channel = false, facing = false;
        for (
          int turn = 0;
          turn < (p.rotatable ? 4 : 1) && best == null;
          turn++
        ) {
          for (final c in p.sockets) {
            if (c.issue(p.size) != null || selected.channel != c.channel) {
              continue;
            }
            channel = true;
            if (selected.target != c.name) continue;
            named = true;
            if (_opposite(selected.face) != _turn(c.face, -turn)) continue;
            facing = true;
            if (selected.fits(c, -turn)) {
              best = JigFit(next, e, p, socket: c.index, degrees: turn * 90);
              break;
            }
          }
        }
        yield best ??
            JigFit(
              next,
              e,
              p,
              issue: p.sockets.isEmpty
                  ? 'No sockets'
                  : !channel
                  ? 'Different channel'
                  : !named
                  ? 'Target name mismatch'
                  : !facing
                  ? 'No opposing face'
                  : 'Top direction mismatch',
            );
      }
      if (entries.isEmpty) {
        yield JigFit(next, {}, null, issue: 'No pool entries');
      }
      next = _string(row['fallback']);
    }
  }

  /// Collect just this structure's pool graph. A connector pointing back to
  /// an existing pool is normal, a fallback pointing back to itself is not.
  List<String> closure(String start) {
    final result = <String>{}, pending = ['jigsaw-pools/$start.json'];
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      if (!result.add(path)) continue;
      final raw = doc(path);
      if (raw == null) continue;
      if (path.startsWith('jigsaw-pools/')) {
        if (_string(raw['fallback']).isNotEmpty) {
          pending.add('jigsaw-pools/${raw["fallback"]}.json');
        }
        for (final e in jigItems(raw['pieces']).reversed) {
          if (e['empty'] != true && e['piece'] is String) {
            pending.add('jigsaw-pieces/${e["piece"]}.json');
          }
        }
      } else {
        for (final c in jigItems(raw['connectors'])) {
          if (c['pool'] is String) {
            pending.add('jigsaw-pools/${c["pool"]}.json');
          }
        }
      }
    }
    return result.toList();
  }
}

class JigBox {
  final GridPoint min, max;
  const JigBox(this.min, this.max);
  factory JigBox.parse(Json d) => JigBox(
    (x: d['minX'] as int, y: d['minY'] as int, z: d['minZ'] as int),
    (x: d['maxX'] as int, y: d['maxY'] as int, z: d['maxZ'] as int),
  );
  factory JigBox.around(GridPoint size, GridPoint center, int spin) {
    final a = origin.minus(size.center).rotate(spin).plus(center),
        b = size.last.minus(size.center).rotate(spin).plus(center);
    return JigBox(
      (x: math.min(a.x, b.x), y: math.min(a.y, b.y), z: math.min(a.z, b.z)),
      (x: math.max(a.x, b.x), y: math.max(a.y, b.y), z: math.max(a.z, b.z)),
    );
  }
  bool intersects(JigBox b) =>
      min.x <= b.max.x &&
      max.x >= b.min.x &&
      min.z <= b.max.z &&
      max.z >= b.min.z &&
      min.y <= b.max.y &&
      max.y >= b.min.y;
  bool contains(int x, int z) =>
      x >= min.x && x <= max.x && z >= min.z && z <= max.z;
  String get caption =>
      'X ${min.x}…${max.x}   Y ${min.y}…${max.y}   Z ${min.z}…${max.z}';
}

class JigPlacement {
  final String object;
  final GridPoint point;
  final int turn;
  final bool collide;
  const JigPlacement(this.object, this.point, this.turn, [this.collide = true]);
  factory JigPlacement.read(Json d) =>
      JigPlacement(d['object'], readPoint(d), _face(d['north']));
}

class JigStep {
  final String action, key, reason;
  final JigBox? bounds;
  final Json? socket;
  final JigPlacement? placement;
  const JigStep(
    this.action,
    this.key,
    this.reason, {
    this.bounds,
    this.socket,
    this.placement,
  });
  bool get placed => action == 'PLACE';
  String? get path => key.isEmpty
      ? null
      : switch (action) {
          'PLACE' || 'REJECT' => 'jigsaw-pieces/$key.json',
          'CONNECT' || 'FALLBACK' => 'jigsaw-pools/$key.json',
          _ => null,
        };
}

class JigReplay {
  final List<JigStep> steps;
  final String outcome;
  final List<String> diagnostics;
  final bool exact;
  final int omitted;
  JigReplay(
    this.steps,
    this.outcome, {
    this.exact = false,
    this.omitted = 0,
    this.diagnostics = const [],
  });
  late final placed = [
    for (final (i, v) in steps.indexed)
      if (v.placed) i,
  ];
  factory JigReplay.read(Json data) {
    final replay = data['replay'] as Json;
    final transforms = jigItems(data['transforms']);
    var p = 0;
    final steps = <JigStep>[];
    for (final v in jigItems(replay['steps'])) {
      final action = _string(v['action']);
      steps.add(
        JigStep(
          action,
          _string(v['key']),
          _string(v['reason']),
          bounds: v['bounds'] is Json ? JigBox.parse(v['bounds']) : null,
          socket: v['socket'] as Json?,
          placement: action == 'PLACE' && p < transforms.length
              ? JigPlacement.read(transforms[p++])
              : null,
        ),
      );
    }
    return JigReplay(
      steps,
      replay['outcome'],
      exact: true,
      omitted: _int(replay['omitted']),
      diagnostics: [
        for (final d in jigItems(data['diagnostics'])) '${d["message"]}',
      ],
    );
  }
  int? seek(int index, String action) {
    for (int k = 1; k <= steps.length; k++) {
      final check = (index + k) % steps.length;
      if (steps[check].action == action) return check;
    }
    return null;
  }

  late final JigBox extent = () {
    int x0 = 0, z0 = 0, x1 = 0, z1 = 0, y0 = 0, y1 = 0;
    for (final s in steps) {
      final b = s.bounds;
      if (b == null) continue;
      x0 = math.min(x0, b.min.x);
      z0 = math.min(z0, b.min.z);
      y0 = math.min(y0, b.min.y);
      x1 = math.max(x1, b.max.x);
      z1 = math.max(z1, b.max.z);
      y1 = math.max(y1, b.max.y);
    }
    return JigBox((x: x0, y: y0, z: z0), (x: x1, y: y1, z: z1));
  }();

  /// Same scale from the first attempt to the last so the layout never jumps.
  late final map = JigProjection(extent);
  int? pick(double u, double v, int index) {
    final (x, z) = map.point(u, v);
    for (final i in placed.reversed) {
      if (i <= index && steps[i].bounds?.contains(x, z) == true) return i;
    }
    return null;
  }

  Uint8List draw(int index) {
    final image = map.grid();
    final active = steps[index];
    for (final (n, i) in placed.indexed) {
      if (i > index) break;
      final b = steps[i].bounds;
      if (b == null) continue;
      map.rectangle(image, b, i == index ? 0x3574f0 : 0x28877e, number: n + 1);
    }
    if (active.bounds != null && !active.placed) {
      map.rectangle(
        image,
        active.bounds!,
        active.action == 'REJECT' ? 0xd44252 : 0x3574f0,
      );
    }
    if (active.socket != null) map.dot(image, readPoint(active.socket), true);
    return im.encodePng(image, level: 1);
  }

  Model model(Pack pack, int index, {int? roof}) {
    final result = Model();
    final cache = <String, FixedObject>{};
    for (final i in placed) {
      if (i > index) break;
      final p = steps[i].placement;
      if (p == null) continue;
      final data = pack.files['objects/${p.object}.iob'];
      if (data == null) continue;
      final obj = cache.putIfAbsent(p.object, () => FixedObject.read(data));
      for (final block in obj.model.voxels) {
        final pos = (
          x: block.x,
          y: block.y,
          z: block.z,
        ).rotate(p.turn).plus(p.point);
        if (roof != null && pos.y > roof) continue;
        result.voxels.add((
          x: pos.x,
          y: pos.y,
          z: pos.z,
          block: _orient(block.block, p.turn),
        ));
      }
    }
    return result;
  }

  static String _orient(String id, int turn) {
    if (turn == 0 || !id.contains('[')) return id;
    const names = ['north', 'east', 'south', 'west'];
    final state = id.replaceAllMapped(
      RegExp(r'\b(north|east|south|west)\b'),
      (m) => names[(names.indexOf(m[0]!) + turn) % 4],
    );
    return turn.isEven
        ? state
        : state.replaceAllMapped(
            RegExp(r'axis=([xz])'),
            (m) => m[1] == 'x' ? 'axis=z' : 'axis=x',
          );
  }
}

class JigProjection {
  static const side = 632;
  final JigBox box;
  late final scale =
      (side - 62) /
      math.max(box.max.x - box.min.x + 1, box.max.z - box.min.z + 1);
  late final left = (side - (box.max.x + box.min.x + 1) * scale) / 2;
  late final top = (side - (box.max.z + box.min.z + 1) * scale) / 2;
  JigProjection(this.box);
  factory JigProjection.piece(GridPoint size) =>
      JigProjection(JigBox(origin, size.last));
  (int, int) point(double u, double v) =>
      (((u * side - left) / scale).floor(), ((v * side - top) / scale).floor());
  (double, double) location(GridPoint p) =>
      ((left + (p.x + .5) * scale) / side, (top + (p.z + .5) * scale) / side);
  im.ColorRgb8 color(int n) => im.ColorRgb8(n >> 16, n >> 8 & 255, n & 255);
  im.Image grid() {
    final canvas = im.Image(width: side, height: side, numChannels: 4);
    final step = scale < 3
        ? 16
        : scale < 10
        ? 4
        : 1;
    final stride = math.max(8.0, scale * step);
    final line = im.ColorRgba8(129, 143, 165, 33);
    for (double x = left % stride; x < side; x += stride) {
      im.drawLine(
        canvas,
        x1: x.round(),
        x2: x.round(),
        y1: 0,
        y2: side - 1,
        color: line,
      );
    }
    for (double z = top % stride; z < side; z += stride) {
      im.drawLine(
        canvas,
        y1: z.round(),
        y2: z.round(),
        x1: 0,
        x2: side - 1,
        color: line,
      );
    }
    return canvas;
  }

  void rectangle(im.Image canvas, JigBox b, int rgb, {int? number}) {
    final x = (left + b.min.x * scale).round(),
        z = (top + b.min.z * scale).round();
    final x2 = math.max(x, (left + (b.max.x + 1) * scale).round() - 1),
        z2 = math.max(z, (top + (b.max.z + 1) * scale).round() - 1);
    im.fillRect(
      canvas,
      x1: x,
      y1: z,
      x2: x2,
      y2: z2,
      color: im.ColorRgba8(rgb >> 16, rgb >> 8 & 255, rgb & 255, 150),
    );
    im.drawRect(
      canvas,
      x1: x,
      y1: z,
      x2: x2,
      y2: z2,
      color: color(rgb),
      thickness: 2,
    );
    if (number != null && x2 - x > 36 && z2 - z > 23) {
      im.drawString(
        canvas,
        '$number',
        font: im.arial14,
        x: (x + x2) ~/ 2 - 4 * '$number'.length,
        y: (z + z2) ~/ 2 - 8,
        color: color(0xf6f6f6),
      );
    }
  }

  void dot(im.Image canvas, GridPoint p, bool active, {int? face}) {
    final (u, v) = location(p);
    final x = (u * side).round(), z = (v * side).round();
    if (x < 0 || x >= side || z < 0 || z >= side) return;
    final tint = color(active ? 0xffb733 : 0x96eada);
    im.fillCircle(
      canvas,
      x: x,
      y: z,
      radius: active ? 13 : 10,
      color: color(0x19222b),
    );
    im.fillCircle(canvas, x: x, y: z, radius: active ? 10 : 7, color: tint);
    if (face != null && face >= 0 && face < 4) {
      final offset = _steps[face];
      im.drawLine(
        canvas,
        x1: x,
        y1: z,
        x2: (x + offset.x * 23).clamp(0, side - 1),
        y2: (z + offset.z * 23).clamp(0, side - 1),
        color: tint,
        thickness: 4,
      );
    }
  }
}

/// A deterministic local layout illustrates joins before the desktop engine
/// runs. Iris additionally evaluates themes, global minima, neighbors, required
/// caps and its own random order. Never write the sketch into the pack.
extension JigSketch on JigGraph {
  JigReplay sketch(Json structure, int seed) {
    final random = math.Random(seed);
    final planar = structure['mode'] == 'PLANAR_JIGSAW';
    final start = _string(structure['startPool']);
    final maxDepth = _int(structure['maxDepth'], 7).clamp(1, 30);
    final radius = _int(structure['maxSizeChunks'], 8).clamp(1, 32) * 16;
    final steps = <JigStep>[], occupied = <JigBox>[], counts = <String, int>{};
    final pending =
        <
          ({
            GridPoint point,
            JigSocket socket,
            int spin,
            int depth,
            int priority,
          })
        >[];
    int omitted = 0, placed = 0;
    JigReplay finish([String? issue]) => JigReplay(
      steps,
      'Sketch · $placed pieces',
      omitted: omitted,
      diagnostics: [?issue],
    );
    void record(JigStep step) {
      if (steps.length < 20000 || step.placed) {
        steps.add(step);
      } else {
        omitted++;
      }
    }

    Iterable<Json> weighted(Json? source) sync* {
      final entries = jigItems(source?['pieces']).where((e) {
        final chance = e['chance'];
        return _int(e['weight'], 1) > 0 &&
            (chance is! num || chance >= 1 || random.nextDouble() < chance);
      }).toList();
      while (entries.isNotEmpty) {
        final sum = entries.fold<double>(0, (n, e) => n + _int(e['weight'], 1));
        var pick = random.nextDouble() * sum;
        var i = 0;
        for (; i < entries.length - 1; i++) {
          pick -= _int(entries[i]['weight'], 1);
          if (pick < 0) break;
        }
        yield entries.removeAt(i);
      }
    }

    void place(
      JigPiece p,
      GridPoint at,
      int spin,
      int depth, {
      JigSocket? joined,
      Json? socket,
      int priority = 0,
    }) {
      final box = JigBox.around(p.size, at, spin);
      if (p.collidable) occupied.add(box);
      placed++;
      counts[p.key] = (counts[p.key] ?? 0) + 1;
      final direction = '${(-spin % 4) * 90}°';
      record(
        JigStep(
          'PLACE',
          p.key,
          joined == null
              ? 'Start pool $start · $direction'
              : '$direction · Joined ${joined.name}',
          bounds: box,
          socket: socket,
          placement: JigPlacement(p.object, at, spin, p.collidable),
        ),
      );
      if (p.terminal) return;
      for (final c in p.ordered) {
        if (c == joined || c.issue(p.size) != null) continue;
        final location = at.plus(p.offset(c, spin, planar));
        pending.add((
          point: location,
          socket: c,
          spin: spin,
          depth: depth + 1,
          priority: priority,
        ));
      }
    }

    final root = weighted(pool(start)).firstOrNull;
    if (root == null) return finish('No eligible pieces in start pool $start.');
    if (root['empty'] == true) {
      return finish('Start pool chose an empty entry.');
    }
    final first = piece(_string(root['piece']));
    if (first == null || first.size == origin) {
      return finish('The start piece needs a fixed object.');
    }
    place(first, origin, first.rotatable ? random.nextInt(4) : 0, 0);

    while (pending.isNotEmpty && placed < 512) {
      var best = 0;
      for (int i = 1; i < pending.length; i++) {
        if (pending[i].priority > pending[best].priority) best = i;
      }
      final job = pending.removeAt(best), source = job.socket;
      final face = _turn(source.face, job.spin);
      final socket = <String, dynamic>{
        ...job.point.json,
        'pool': source.pool,
        'direction': directions[face].split('_').first,
        'target': source.target,
      };
      record(
        JigStep(
          'CONNECT',
          source.pool,
          'Looking for ${source.target}',
          socket: socket,
        ),
      );
      final primary = pool(source.pool),
          fallback = _string(primary?['fallback']);
      bool accepted = false;
      if (job.depth <= maxDepth) {
        search:
        for (final id in [
          if (job.depth < maxDepth) source.pool,
          if (fallback.isNotEmpty) fallback,
        ]) {
          if (id != source.pool) {
            record(JigStep('FALLBACK', id, 'Trying fallback', socket: socket));
          }
          for (final e in weighted(pool(id))) {
            if (e['empty'] == true) {
              record(JigStep('END', id, 'Empty entry', socket: socket));
              accepted = true;
              break search;
            }
            final key = _string(e['piece']), target = piece(key);
            if (target == null || target.size == origin) {
              record(
                JigStep(
                  'REJECT',
                  key,
                  'Missing piece or object',
                  socket: socket,
                ),
              );
              continue;
            }
            final rules = target.rules;
            final cap = _int(rules['maximumPlacements']);
            if (job.depth < _int(rules['minimumDepth']) ||
                job.depth > _int(rules['maximumDepth'], 30) ||
                cap > 0 && (counts[key] ?? 0) >= cap) {
              record(
                JigStep(
                  'REJECT',
                  key,
                  'Piece depth or count limit',
                  socket: socket,
                ),
              );
              continue;
            }
            final rotations = [
              0,
              if (target.rotatable) ...[1, 2, 3],
            ]..shuffle(random);
            var tried = false;
            for (final spin in rotations) {
              for (final c in target.ordered) {
                if (!source.fits(c, spin, job.spin) ||
                    c.issue(target.size) != null) {
                  continue;
                }
                tried = true;
                final at = job.point
                    .plus(_steps[face])
                    .minus(target.offset(c, spin, planar));
                final b = JigBox.around(target.size, at, spin);
                final outside = [
                  b.min.x,
                  b.min.z,
                  b.max.x,
                  b.max.z,
                ].any((n) => n.abs() > radius);
                final overlap = target.collidable && occupied.any(b.intersects);
                if (outside || overlap) {
                  record(
                    JigStep(
                      'REJECT',
                      key,
                      outside ? 'Beyond structure range' : 'Collision',
                      bounds: b,
                      socket: socket,
                    ),
                  );
                  continue;
                }
                place(
                  target,
                  at,
                  spin,
                  job.depth,
                  joined: c,
                  socket: socket,
                  priority: _int(source.raw['placementPriority']),
                );
                accepted = true;
                break search;
              }
            }
            if (!tried) {
              record(
                JigStep('REJECT', key, 'No matching connector', socket: socket),
              );
            }
          }
        }
      }
      if (!accepted) {
        record(
          JigStep(
            'END',
            source.pool,
            job.depth >= maxDepth ? 'Depth limit' : 'No available candidate',
            socket: socket,
          ),
        );
      }
    }
    return finish(
      pending.isNotEmpty ? 'Reached the Iris limit of 512 pieces.' : null,
    );
  }
}

/// Unsigned, north-up object view. The topmost occupied Y controls the
/// brightness. Connectors use object-local coordinates, including air cells.
extension SocketDrawing on JigPiece {
  JigProjection get projection => JigProjection.piece(size);
  int? hit(double u, double v) {
    final image = projection;
    double best = math.max(
      15.0 / JigProjection.side,
      image.scale * .55 / JigProjection.side,
    );
    int? result;
    for (final c in sockets) {
      final (x, z) = image.location(c.position);
      final distance = math.sqrt(math.pow(x - u, 2) + math.pow(z - v, 2));
      if (distance < best) {
        result = c.index;
        best = distance;
      }
    }
    return result;
  }

  Uint8List outline(Model model, int selected) {
    final view = projection;
    final image = view.grid();
    final heights = <(int, int), int>{};
    for (final v in model.voxels) {
      final local = (x: v.x, y: v.y, z: v.z).plus(size.center);
      if (!size.contains(local)) continue;
      final cell = (local.x, local.z);
      heights[cell] = math.max(heights[cell] ?? 0, local.y);
    }
    for (final e in heights.entries) {
      final (x, z) = e.key;
      final t = (e.value + 1) / size.y;
      final x1 = (view.left + x * view.scale).round(),
          y1 = (view.top + z * view.scale).round();
      final x2 = ((view.left + (x + 1) * view.scale).round() - 1).clamp(
        x1,
        JigProjection.side - 1,
      );
      final y2 = ((view.top + (z + 1) * view.scale).round() - 1).clamp(
        y1,
        JigProjection.side - 1,
      );
      im.fillRect(
        image,
        x1: x1,
        x2: x2,
        y1: y1,
        y2: y2,
        color: im.ColorRgb8(
          (32 + 72 * t).round(),
          (63 + 104 * t).round(),
          (98 + 139 * t).round(),
        ),
      );
    }
    for (final active in [false, true]) {
      for (final c in sockets) {
        if (!size.contains(c.position) || active != (selected == c.index)) {
          continue;
        }
        view.dot(image, c.position, active, face: c.face);
        if (c.face >= 4) {
          final (u, v) = view.location(c.position);
          im.drawString(
            image,
            c.face == 4 ? 'Up' : 'Dn',
            font: im.arial14,
            x: (u * JigProjection.side).round() + 14,
            y: (v * JigProjection.side).round() - 9,
            color: view.color(0xffcf8c),
          );
        }
      }
    }
    return im.encodePng(image, level: 1);
  }
}
