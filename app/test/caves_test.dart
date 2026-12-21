import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';
import 'package:test/test.dart';

void main() {
  const shape = 'caves/forest/halls.json', profile = 'caves/base.json';
  final pack =
      (Creation(Foundation.blank)
            ..key = 'hills'
            ..name = 'Hills')
          .build()
          .write(shape, caveTemplates['Pillar halls']!)
          .write(profile, caveTemplates['Noise network']!);
  test(
    'assignments are idempotent and only dimensions get the carving switch',
    () {
      for (final host in [
        pack.dimension,
        'regions/starter.json',
        'biomes/starter.json',
      ]) {
        final next = pack
            .placeCave(shape, host)
            .placeCave(shape, host, mode: 'REPLACE');
        expect(next.read(host)['caves'], ['forest/halls']);
        expect(next.read(host)['caveMode'], 'REPLACE');
        expect(
          next.read(host)['carvingEnabled'],
          host == pack.dimension ? true : null,
        );
        expect(pack.read(host)['caves'], isNull);
        expect(next.placeCave(profile, host).read(host)['caves'], [
          'forest/halls',
          'base',
        ]);
      }
      expect(() => pack.placeCave(shape, profile), throwsFormatException);
      expect(
        () => pack.placeCave(shape, pack.dimension, mode: 'OFF'),
        throwsFormatException,
      );
      expect(
        () => pack.placeCave('caves/gone.json', pack.dimension),
        throwsFormatException,
      );
    },
  );
  test(
    'named profiles require exclusive selection and cannot contain shapes',
    () {
      for (final inline in [
        {'enabled': true},
        {'enabled': false},
        'snippet/cave-profile/base',
      ]) {
        final next = pack.write(pack.dimension, {
          ...pack.read(pack.dimension),
          'caveProfile': inline,
        });
        expect(
          () => next.placeCave(profile, pack.dimension),
          throwsFormatException,
        );
      }
      final next = pack
          .placeCave(profile, pack.dimension)
          .write('caves/b.json', pack.read(profile));
      expect(
        () => next.placeCave('caves/b.json', pack.dimension),
        throwsFormatException,
      );
      for (final doc in [
        {
          'noise': {'enabled': false},
        },
        {...pack.read(profile), ...pack.read(shape)},
        {
          'depth': {'min': 2, 'max': 4},
        },
      ]) {
        expect(
          () => pack.write(shape, doc).placeCave(shape, pack.dimension),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'all cave templates have visible geometry and reproducible ranged values',
    () {
      final dim = pack.read(pack.dimension);
      for (final e in caveTemplates.entries) {
        final cave = caveSketch(e.value, dim, const CavePosition(null), 1337);
        expect(cave.counts[0], lessThan(CaveVolume.total), reason: e.key);
        if (e.key == 'Flooded chambers') expect(cave.counts[3], isPositive);
        if (e.key == 'Magma tubes') expect(cave.counts[4], isPositive);
        if (e.key == 'Noise network') expect(cave.density, isNotNull);
      }
      final doc = pack.read(shape);
      final a = caveSketch(doc, dim, const CavePosition(null), 22);
      doc['cavern']['pillars']['thickness'] = {'min': 6, 'max': 7};
      expect(caveSketch(doc, dim, const CavePosition(null), 22).cells, a.cells);
      doc['cavern']['pillars']['thickness'] = 1;
      expect(
        caveSketch(doc, dim, const CavePosition(null), 22).counts[2],
        lessThan(a.counts[2]),
      );
    },
  );
  test(
    'the binary preview preserves axes, labels, density and signed seeds',
    () {
      final bytes = Uint8List(CaveVolume.total * 7);
      final info = {
        'origin': [-56, -12, 89],
        'size': 64,
        'density': true,
        'seed': '-9223372036854775808',
        'biomes': ['forest'],
      };
      final data = ByteData.sublistView(bytes);
      final offset = 7 * CaveVolume.index(19, 22, 37);
      data.setUint8(offset, 3);
      data.setUint16(offset + 1, 1);
      data.setFloat32(offset + 3, -.25);
      final cave = CaveVolume.decode(bytes, info);
      expect(cave.exact, isTrue);
      expect(cave.seed, info['seed']);
      final text = cave.describe(CavePlane.x, 19, 41, 37);
      expect(text, contains('X -37   Y 10   Z 126'));
      expect(text, contains('Water   ·   forest   ·   Density -0.250'));
      expect(cave.describe(CavePlane.z, 37, 41, 19), text);
      expect(cave.describe(CavePlane.top, 19, 37, 22), text);
      expect(
        () => CaveVolume.decode(Uint8List(0), info),
        throwsFormatException,
      );
      data.setUint16(offset + 1, 2);
      expect(() => CaveVolume.decode(bytes, info), throwsFormatException);
      data.setUint16(offset + 1, 0);
      data.setUint8(offset, 255);
      expect(() => CaveVolume.decode(bytes, info), throwsFormatException);
    },
  );
  test('difference rendering distinguishes removed, added and shared air', () {
    final a = CaveVolume(0, 0, 0, '1', ['']),
        b = CaveVolume(0, 0, 0, '2', ['']);
    a.cells.setAll(0, [1, 0, 4, 2]);
    b.cells.setAll(0, [0, 1, 3, 0]);
    final canvas = im.decodePng(
      a.render(CavePlane.top, 0, channel: 'Difference', other: b),
    )!;
    for (final (i, color) in [
      CaveCell.pillar,
      CaveCell.rejected,
      CaveCell.open,
      CaveCell.rock,
    ].indexed) {
      final p = canvas.getPixel(i * 8, 0);
      expect(p.r * 65536 + p.g * 256 + p.b, color.rgb);
    }
    expect(im.decodePng(a.render(CavePlane.cutaway, 0, turn: 1))!.width, 520);
  });
}
