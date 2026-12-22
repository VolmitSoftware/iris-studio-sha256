import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'pack.dart';
import 'region.dart';

const caveTemplates = <String, Json>{
  'Pillar halls': {
    'depth': {'min': -48, 'max': 30},
    'surfaceClearance': 14,
    'cavern': {
      'size': 80,
      'height': 38,
      'coverage': .12,
      'pillars': {
        'spacing': 23,
        'thickness': {
          'min': 5,
          'max': 8,
          'style': {'style': 'SIMPLEX', 'zoom': 1.4},
        },
        'flare': 5,
      },
    },
  },
  'Flooded chambers': {
    'depth': {'min': -40, 'max': 52},
    'allowFluid': true,
    'fluid': 'WATER',
    'fluidLevel': 5,
    'fluidRequiresFloor': false,
    'allowLava': false,
    'cavern': {'size': 52, 'height': 30, 'coverage': .32, 'roughness': .26},
    'tunnel': {
      'width': 6,
      'spacing': {'horizontal': 54, 'vertical': 48},
    },
  },
  'Winding passages': {
    'tunnel': {
      'width': {'min': 4, 'max': 9},
      'height': 8,
      'spacing': {'horizontal': 42, 'vertical': 34},
      'warp': {'style': 'SIMPLEX', 'zoom': 1.2, 'multiplier': 23},
      'verticalWarp': .5,
    },
  },
  'Magma tubes': {
    'depth': {'min': -58, 'max': 12},
    'allowLava': true,
    'lavaLevel': -24,
    'tunnel': {
      'width': 16,
      'height': 11,
      'spacing': {'horizontal': 66, 'vertical': 40},
      'verticalWarp': .22,
    },
  },
  'Fungal caverns': {
    'depth': {'min': -52, 'max': 36},
    'cavern': {
      'size': 95,
      'height': 44,
      'coverage': .23,
      'roughness': .38,
      'pillars': {'spacing': 18, 'thickness': 3, 'flare': 6},
    },
    'tunnel': {'width': 8, 'height': 11},
  },
  'Crystal vaults': {
    'depth': {'min': -46, 'max': 35},
    'allowLava': false,
    'cavern': {
      'size': 67,
      'height': 54,
      'coverage': .27,
      'style': {'style': 'CELLULAR_HEIGHT', 'zoom': 1.4},
      'pillars': {'spacing': 28, 'thickness': 5, 'flare': 4, 'vertical': 38},
    },
  },
  'Noise network': {
    'noise': {
      'enabled': true,
      'verticalRange': {'min': 6, 'max': 120},
      'baseDensityStyle': {'style': 'SIMPLEX', 'zoom': .8},
    },
  },
};

class CavePosition {
  final String? path;
  final int x, y, z, offset;
  const CavePosition(
    this.path, {
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.offset = 0,
  });
}

enum CaveCell {
  rock('Rock', 0x192739),
  open('Opening', 0x83ebcf),
  pillar('Pillar', 0xefb669),
  water('Water', 0x489bff),
  lava('Lava', 0xff6935),
  palette('Palette fluid', 0xc690ff),
  rejected('Rejected pocket', 0xff81ac);

  final String title;
  final int rgb;
  const CaveCell(this.title, this.rgb);
}

enum CavePlane {
  x('Across X'),
  z('Across Z'),
  top('From above'),
  cutaway('3D cutaway');

  final String title;
  const CavePlane(this.title);
  (int, int, int) position(int u, int v, int slice) => switch (this) {
    x => (u, 63 - v, slice),
    z => (slice, 63 - v, u),
    _ => (u, slice, v),
  };
}

class CaveVolume {
  static const n = 64, total = n * n * n;
  final int x, y, z;
  final bool exact;
  final String seed;
  final Uint8List cells = Uint8List(total);
  final Uint16List labels = Uint16List(total);
  final List<String> biomes;
  final Float32List? density;
  CaveVolume(
    this.x,
    this.y,
    this.z,
    this.seed,
    this.biomes, {
    this.exact = false,
    this.density,
  });
  static int index(int x, int y, int z) => (y * n + z) * n + x;

  factory CaveVolume.decode(Uint8List bytes, Json meta) {
    final detailed = meta['density'] == true;
    final stride = detailed ? 7 : 3;
    if (meta['size'] != n || bytes.length != total * stride) {
      throw const FormatException('Incomplete cave sample.');
    }
    final start = meta['origin'];
    final result = CaveVolume(
      start[0],
      start[1],
      start[2],
      meta['seed'],
      ['', ...List<String>.from(meta['biomes'])],
      exact: true,
      density: detailed ? Float32List(total) : null,
    );
    final buffer = ByteData.sublistView(bytes);
    for (int i = 0; i < total; i++) {
      final k = i * stride;
      result.cells[i] = bytes[k];
      result.labels[i] = buffer.getUint16(k + 1);
      if (result.cells[i] >= CaveCell.values.length ||
          result.labels[i] >= result.biomes.length) {
        throw const FormatException('Unknown cave cell.');
      }
      if (detailed) result.density![i] = buffer.getFloat32(k + 3);
    }
    return result;
  }
  late final List<int> counts = () {
    final c = List.filled(CaveCell.values.length, 0);
    for (final value in cells) {
      c[value]++;
    }
    return c;
  }();
  late final biomeColors = [
    for (final key in biomes)
      0x535353 |
          (key.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xffffff) *
                  22817 &
              0xacaeac),
  ];
  String describe(CavePlane axis, int u, int v, int slice) {
    final (a, b, c) = axis.position(u, v, slice);
    final i = index(a, b, c);
    final biome = biomes[labels[i]];
    return [
      'X ${x + a}   Y ${y + b}   Z ${z + c}',
      CaveCell.values[cells[i]].title,
      if (biome.isNotEmpty) biome,
      if (density != null) 'Density ${density![i].toStringAsFixed(3)}',
    ].join('   ·   ');
  }

  int _color(int i, String kind, CaveVolume? other) {
    if (kind == 'Biome' && labels[i] != 0) return biomeColors[labels[i]];
    if (kind == 'Density' && density != null) {
      final r = ((.5 + density![i]).clamp(0, 1) * 255).round();
      return (r << 16) | 0x4d00 | (255 - r);
    }
    if (kind == 'Difference' && other != null) {
      final here = cells[i] > 0 && cells[i] != 2,
          there = other.cells[i] > 0 && other.cells[i] != 2;
      return (here == there
              ? (here ? CaveCell.open : CaveCell.rock)
              : (here ? CaveCell.pillar : CaveCell.rejected))
          .rgb;
    }
    return CaveCell.values[cells[i]].rgb;
  }

  RegionVolume openings(String channel, {CaveVolume? other}) {
    bool visible(int cell) => cell != CaveCell.rock.index && cell != CaveCell.pillar.index;
    return RegionVolume.field(n, y, (a,b,c) {
      final i = index(a,b,c);
      if (!visible(cells[i]) &&
          !(channel == 'Difference' && other != null && visible(other.cells[i]))) {
        return 0;
      }
      return _color(i,channel,other);
    });
  }

  Uint8List render(
    CavePlane axis,
    int slice, {
    String channel = 'Geometry',
    int turn = 0,
    CaveVolume? other,
  }) {
    if (axis == CavePlane.cutaway) return _cut(slice, channel, turn, other);
    final canvas = im.Image(width: 512, height: 512);
    for (int v = 0; v < n; v++) {
      for (int u = 0; u < n; u++) {
        final (a, b, c) = axis.position(u, v, slice);
        final rgb = _color(index(a, b, c), channel, other);
        for (int dy = 0; dy < 8; dy++) {
          for (int dx = 0; dx < 8; dx++) {
            canvas.setPixelRgb(
              u * 8 + dx,
              v * 8 + dy,
              rgb >> 16,
              (rgb >> 8) & 255,
              rgb & 255,
            );
          }
        }
      }
    }
    return im.encodePng(canvas, level: 1);
  }

  Uint8List _cut(int slice, String channel, int turn, CaveVolume? other) {
    final canvas = im.Image(width: 520, height: 520, numChannels: 4);
    for (int y = 0; y <= slice; y++) {
      for (int z = 0; z < n; z++) {
        for (int x = 0; x < n; x++) {
          final (a, c) = switch (turn % 4) {
            1 => (z, 63 - x),
            2 => (63 - x, 63 - z),
            3 => (63 - z, x),
            _ => (x, z),
          };
          final i = index(a, y, c);
          if (cells[i] == 0 &&
              (channel != 'Difference' ||
                  other == null ||
                  other.cells[i] == 0)) {
            continue;
          }
          if (x < 63 &&
              z < 63 &&
              y < slice &&
              cells[index(a, y + 1, c)] == cells[i] &&
              a > 0 &&
              a < 63 &&
              c > 0 &&
              c < 63 &&
              cells[i + 1] == cells[i] &&
              cells[i - 1] == cells[i] &&
              cells[i + n] == cells[i] &&
              cells[i - n] == cells[i]) {
            continue;
          }
          final rgb = _color(i, channel, other);
          final px = 260 + 4 * (x - z), py = 259 + 2 * (x + z) - 4 * y;
          for (int u = -4; u < 4; u++) {
            final edge = 2 - u.abs() ~/ 2;
            for (int v = -edge; v <= edge + 4; v++) {
              final factor = v <= edge ? 1.0 : (u < 0 ? .72 : .51);
              canvas.setPixelRgba(
                px + u,
                py + v,
                ((rgb >> 16) * factor).round(),
                (((rgb >> 8) & 255) * factor).round(),
                ((rgb & 255) * factor).round(),
                255,
              );
            }
          }
        }
      }
    }
    return im.encodePng(canvas, level: 1);
  }
}

/// A construction sketch shows clearances, relative dimensions, fluids and
/// pillar geometry. Actual spatial distribution comes from CavePreview.
double caveNumber(dynamic value, double fallback) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is Json) {
    if (value.containsKey('share')) return caveNumber(value['share'], fallback);
    return (caveNumber(value['min'], fallback) +
            caveNumber(value['max'], fallback)) /
        2;
  }
  return fallback;
}

CaveVolume caveSketch(
  Json doc,
  Json dimension,
  CavePosition p,
  int seed, {
  Pack? pack,
  int horizontalStep=1,
}) {
  final world = WorldHeight.read(dimension, pack);
  final floor = world.floor, top = world.ceiling;
  final surface = world.sea + 14.0;
  final depth = doc['depth'], room = doc['cavern'], tube = doc['tunnel'];
  final noise = doc['noise'];
  final range = noise is Map ? noise['verticalRange'] : null;
  final low = range is Map
      ? floor + caveNumber(range['min'], 0)
      : depth is Map
      ? caveNumber(depth['min'], 16)
      : floor.toDouble();
  final high = range is Map
      ? floor + caveNumber(range['max'], top - floor.toDouble())
      : depth is Map
      ? caveNumber(depth['max'], 32)
      : top.toDouble();
  final center = depth == null
      ? (low + math.min(high, surface)) / 2
      : (low + high) / 2;
  final biome = '${doc["biome"] ?? ""}';
  final salt = seed + p.offset + caveNumber(doc['seed'], 0).round();
  final out = CaveVolume(
    p.x - 32*horizontalStep,
    (p.y - 32).clamp(floor, math.max(floor, top - 64)),
    p.z - 32*horizontalStep,
    '$salt',
    ['', biome],
    density: noise is Map ? Float32List(CaveVolume.total) : null,
  );
  final fade = math.max(.01, caveNumber(doc['fade'], 12));
  final cover = doc['opensToSurface'] == true
      ? 0
      : caveNumber(doc['surfaceClearance'], 8);
  final verticalFade = math.max(.01, caveNumber(doc['ceilingFade'], 8));
  final pillars = room is Map ? room['pillars'] : null;
  final spacing = pillars is Map
      ? math.max(1.0, caveNumber(pillars['spacing'], 22))
      : 22.0;
  final thickness = pillars is Map ? caveNumber(pillars['thickness'], 4) : 4.0;
  final flare = pillars is Map ? caveNumber(pillars['flare'], 4) : 4.0;
  final width = room is Map
      ? math.max(2.0, caveNumber(room['size'], 56))
      : 56.0;
  final roomH = room is Map ? caveNumber(room['height'], 22) : 22.0;
  final rough = room is Map ? caveNumber(room['roughness'], .3) : 0.0;
  final coverage = room is Map ? caveNumber(room['coverage'], .1) : 0.0;
  final tubeW = tube is Map ? caveNumber(tube['width'], 5.5) : 0.0;
  final tubeH = tube is Map ? caveNumber(tube['height'], tubeW) : 0.0;
  final gap = tube is Map && tube['spacing'] is Map
      ? math.max(1.0, caveNumber(tube['spacing']['horizontal'], 96))
      : 96.0;
  final level = caveNumber(doc['fluidLevel'], surface - 14);
  final lava = caveNumber(doc['lavaLevel'], floor + 8.0);
  final fluid = switch (doc['fluid']) {
    'LAVA' => 4,
    'WATER' => 3,
    _ => 5,
  };
  final bias = noise is Map ? caveNumber(noise['thresholdBias'], .16) : 0.0;
  final shift = salt * .001;
  double sq(double d) => d * d;
  double dist(double v, double step) => (v + step / 2) % step - step / 2;
  for (int k = 0; k < 64; k++) {
    final z = out.z + k*horizontalStep;
    for (int i = 0; i < 64; i++) {
      final x = out.x + i*horizontalStep;
      final sway = math.sin((x + z) * .08 + shift) * 3;
      final dx = dist(x + sway, width * 1.36),
          dz = dist(z - sway, width * 1.36);
      final basin =
          (1 -
                  4 *
                      (sq(dx) + sq(dz)) /
                      (width * width * math.max(.01, .74 + coverage)))
              .clamp(0, 1);
      final extent = math.sqrt(basin) * roomH * .5;
      final distance = math.sqrt(
        sq(dist(x + sway * .3, spacing)) + sq(dist(z.toDouble(), spacing)),
      );
      final horizontal = dist(z + math.sin(x * .082 + shift) * 9, gap).abs();
      final cross = dist(x + math.sin(z * .065 + shift) * 6, gap).abs();
      final rise = math.sin(x * .095 + shift) * 4 + math.cos(z * .08) * 2;
      for (int j = 0; j < 64; j++) {
        final y = out.y + j;
        final n = CaveVolume.index(i, j, k);
        final envelope = math
            .min(
              math.min((y - low) / fade, (high - y) / fade),
              (surface - cover - y) / verticalFade,
            )
            .clamp(0.0, 1.0);
        if (envelope <= 0) continue;
        final dy = (y - center - rise * rough).abs();
        bool cut = false, pillar = false;
        if (noise is Map && noise['enabled'] == true) {
          final d =
              (math.sin(x * .167 + shift) +
                  math.cos(y * .27 + z * .12) +
                  math.sin(z * .144 + x * .058)) /
              3;
          out.density![n] = d;
          cut = d * envelope > bias;
        }
        if (room is Map && coverage > 0 && dy < extent * envelope) {
          pillar =
              pillars is Map &&
              distance <
                  thickness *
                      .5 *
                      (1 +
                          (flare - 1) * math.pow(dy / math.max(.1, extent), 3));
          cut = !pillar;
        }
        if (tube is Map &&
            tubeW > 0 &&
            tubeH > 0 &&
            (sq(math.min(horizontal, cross) / tubeW) +
                        sq((y - center - rise) / tubeH)) *
                    4 <
                envelope) {
          cut = true;
          pillar = false;
        }
        out.cells[n] = pillar
            ? 2
            : !cut
            ? 0
            : doc['allowLava'] != false && y <= lava
            ? 4
            : doc['allowFluid'] == true && y <= level
            ? fluid
            : 1;
        if (cut && biome.isNotEmpty) out.labels[n] = 1;
      }
    }
  }
  return out;
}

extension CaveLinks on Pack {
  Pack placeCave(String file, String owner, {String mode = 'ADD'}) {
    if (!{'dimensions', 'regions', 'biomes'}.contains(owner.split('/').first) ||
        !files.containsKey(owner) ||
        !owner.endsWith('.json') ||
        !file.startsWith('caves/') ||
        !file.endsWith('.json') ||
        !files.containsKey(file) ||
        !{'ADD', 'REPLACE', 'DISABLE'}.contains(mode)) {
      throw const FormatException(
        'Choose an existing cave, a valid host and a cave mode.',
      );
    }
    final target = read(owner);
    final key = file.substring('caves/'.length, file.length - 5);
    final list = target.putIfAbsent('caves', () => <dynamic>[]);
    if (list is! List) throw const FormatException('Expected a cave list.');
    final design = read(file);
    if (design.containsKey('noise')) {
      if (design['noise'] is! Json ||
          design['noise']['enabled'] != true ||
          design.keys.any((k) => k != 'noise' && k != r'$schema')) {
        throw const FormatException(
          'A named noise profile must be enabled and in its own file.',
        );
      }
      if (target.containsKey('caveProfile')) {
        throw const FormatException(
          'This host already has a caveProfile setting.',
        );
      }
      for (final other in list) {
        if (other != key &&
            files.containsKey('caves/$other.json') &&
            read('caves/$other.json')['noise'] != null) {
          throw const FormatException(
            'This host already uses a noise profile.',
          );
        }
      }
    } else if (design['tunnel'] is! Json && design['cavern'] is! Json) {
      throw const FormatException(
        'Add a tunnel or cavern before assigning this cave.',
      );
    }
    if (!list.contains(key)) list.add(key);
    target['caveMode'] = mode;
    if (owner.startsWith('dimensions/')) target['carvingEnabled'] = true;
    return write(owner, target);
  }
}
