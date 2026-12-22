import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/preview_link.dart';
import 'package:iris_studio/preview_map.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.blank)
            ..name = 'Blank'
            ..key = 'blank')
          .build();
  final path = pack.files.keys.firstWhere((k) => k.startsWith('regions/'));
  final key = path.substring(8, path.length - 5);
  final grid = MapRequest(
    'REGION',
    x: -20,
    z: 40,
    scale: .25,
    size: 2,
    region: key,
    highlight: path,
    visibleWidth: .5,
    display: 'BOTH',
    shading: false,
    water: false,
    borders: false,
  );
  WorldMap sample(MapRequest r) => WorldMap(
    r,
    im.encodePng(im.Image(width: 2, height: 2)),
    ByteData(8)
      ..setInt16(0, -1)
      ..setInt16(2, 300)
      ..setInt16(4, 300)
      ..setInt16(6, 300),
    {300: MapSubject(300, 0xffab00, path, 'Hills')},
    complete: false,
    picks: [
      PickSection(key, 'Hills', 0xffab00, 3, [
        const PickChart(
          'Land',
          [1, 0, 2],
          [PickBand('meadow', 'Meadow', 0x123456, 1, 1)],
          3,
        ),
      ]),
    ],
  );
  test(
    'map options stay within supported layers, bounds and local resources',
    () {
      final data = PreviewMap.options(grid);
      expect(PreviewMap.request(pack, data).matches(grid), isTrue);
      for (final layer in mapLayers.values) {
        final other = MapRequest(layer, size: 640, scale: 64);
        expect(
          PreviewMap.request(pack, PreviewMap.options(other)).matches(other),
          isTrue,
        );
      }
      for (final (name, value) in <(String, Object)>[
        ('layer', 'BIOME'),
        ('layer', 'UNKNOWN'),
        ('display', 'custom'),
        ('region', 'missing'),
        ('highlight', 'regions/missing.json'),
        ('highlight', pack.dimension),
        ('size', 641),
        ('size', 0),
        ('x', 30000001),
        ('z', -30000001),
        ('scale', double.nan),
        ('scale', 0),
        ('height', -1),
        ('width', 1.1),
        ('water', 'true'),
      ]) {
        expect(
          () => PreviewMap.request(pack, {...data, name: value}),
          throwsFormatException,
          reason: name,
        );
      }
    },
  );
  test(
    'map round trip keeps signed labels, pick counts and pending hydrology',
    () {
      final encoded = jsonDecode(
        jsonEncode(PreviewMap.encode(sample(grid), -4)),
      );
      final map = PreviewMap.decode(encoded, grid, -4);
      expect(map.exact, isTrue);
      expect(map.complete, isFalse);
      expect(map.at(0, 0), isNull);
      expect(map.at(1, 0)?.path, path);
      expect(map.shares.single.fraction, .75);
      expect(map.picks.single.charts.single.counts, [1, 0, 2]);
      expect(map.picks.single.charts.single.bands.single.name, 'Meadow');
      for (final change in [
        {'seed': 5},
        {
          'map': {...PreviewMap.options(grid), 'region': 'wrong'},
        },
        {'labels': 'AAAA'},
        {'png': 'AAAA'},
        {'subjects': []},
        {
          'map': {...PreviewMap.options(grid), 'water': true},
        },
      ]) {
        expect(
          () => PreviewMap.decode({...encoded as Map, ...change}, grid, -4),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'paired river maps retain material samples and reject broken palettes',
    () {
      const request = MapRequest('RIVER', size: 2);
      final base = sample(request);
      final frame = WorldMap(
        request,
        base.image,
        base.labels,
        const {300: MapSubject(300, 0x336688, 'water/river', 'River')},
        waterMaterials: WaterMaterials(
          ByteData(8)
            ..setUint16(2, 1)
            ..setUint16(4, 2)
            ..setUint16(6, 1),
          ['minecraft:lava', 'minecraft:obsidian'],
        ),
      );
      final data =
          jsonDecode(jsonEncode(PreviewMap.encode(frame, 1337))) as Map;
      final restored = PreviewMap.decode(data, request, 1337);
      expect(restored.visible.materials, {
        'minecraft:lava': 2,
        'minecraft:obsidian': 1,
      });
      expect(restored.describe(0, 1), 'River · obsidian');
      final water = data.remove('waterMaterials') as Map;
      expect(PreviewMap.decode(data, request, 1337).waterMaterials, isNull);
      for (final change in [
        {
          'palette': ['minecraft:lava'],
        },
        {'indicesBE': 'AAAA'},
        {
          'palette': [null, 'minecraft:obsidian'],
        },
      ]) {
        expect(
          () => PreviewMap.decode(
            {
              ...data,
              'waterMaterials': {...water, ...change},
            },
            request,
            1337,
          ),
          throwsFormatException,
        );
      }
      expect(
        () => PreviewMap.decode(
          {...PreviewMap.encode(sample(grid), 1337), 'waterMaterials': water},
          grid,
          1337,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'quick pans skip intermediate renders and ignore late replies',
    () async {
      final started = Completer<void>(), finish = Completer<void>();
      final sent = <int>[];
      final link = await PreviewLink.connect('IRP1.45678.${"x" * 43}', pack, (
        uri, {
        body,
        bearer,
      }) async {
        final data = jsonDecode(body!);
        if (data['project'] != null) {
          return (
            200,
            jsonEncode({
              'token': 'b' * 43,
              'maps': true,
              'expires': DateTime.now()
                  .add(const Duration(hours: 1))
                  .toIso8601String(),
            }),
          );
        }
        if (data['stop'] == true) return (200, '{}');
        final r = PreviewMap.request(pack, data['map']);
        sent.add(r.x);
        if (sent.length == 1) {
          started.complete();
          await finish.future;
        }
        return (200, jsonEncode(PreviewMap.encode(sample(r), data['seed'])));
      });
      expect(link.supportsMaps, isTrue);
      Future<WorldMap> pan(int x) =>
          link.map(pack, 1, MapRequest('REGION', x: x, size: 2));
      final cancelled = throwsA(isA<PreviewCancelled>());
      final first = expectLater(pan(1), cancelled);
      await started.future;
      final second = expectLater(pan(2), cancelled);
      final last = pan(3);
      finish.complete();
      await Future.wait([first, second]);
      expect((await last).request.x, 3);
      final skipped = expectLater(pan(4), cancelled);
      link.cancel();
      await skipped;
      await expectLater(
        link.map(pack.write(path, {}), 1, grid),
        throwsFormatException,
      );
      await link.close();
      await expectLater(pan(5), throwsFormatException);
      expect(sent, [1, 3]);
    },
  );
}
