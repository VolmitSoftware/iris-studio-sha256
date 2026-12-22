import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water.dart';
import 'package:iris_studio/water_map.dart';
import 'package:test/test.dart';

import 'water_fixture.dart' show waterDraft;

void main() {
  test(
    'block colors are cached and keep highlights, dry pixels and measurements',
    () {
      final atlas = Atlas(
        File('lib/assets/shapes.zip').readAsBytesSync(),
        const {},
        sourceLabel: 'test',
      );
      final image = im.Image(width: 2, height: 2);
      image.setPixelRgb(0, 0, 100, 100, 100);
      image.setPixelRgb(1, 0, 25, 25, 25);
      image.setPixelRgb(0, 1, 60, 80, 90);
      final labels = ByteData(8)
        ..setInt16(4, -1)
        ..setInt16(6, -1);
      final materials = WaterMaterials(
        ByteData(8)
          ..setUint16(0, 1)
          ..setUint16(2, 1),
        ['minecraft:lava'],
      );
      final map = WorldMap(
        const MapRequest('RIVER', size: 2),
        im.encodePng(image),
        labels,
        const {0: MapSubject(0, 0x646464, 'water/river', 'River')},
        waterMaterials: materials,
      );
      expect(showSurfaceMaterials(map, null), isTrue);
      expect(showSurfaceMaterials(map, false), isFalse);
      final plain = WorldMap(map.request, map.image, labels, map.subjects,
          waterMaterials: WaterMaterials(materials.indices, ['minecraft:water', 'minecraft:lava']));
      expect(showSurfaceMaterials(plain, null), isFalse);
      expect(showSurfaceMaterials(plain, true), isTrue);
      final before = map.visible;
      final pixels = waterMaterialImage(map, atlas);
      expect(waterMaterialImage(map, atlas), same(pixels));
      final recolored = im.decodePng(pixels)!;
      expect(recolored.getPixel(0, 0).r, greaterThan(150));
      expect(recolored.getPixel(1, 0).r, lessThan(65));
      expect(recolored.getPixel(0, 1).b, 90);
      expect(im.decodePng(map.image)!.getPixel(0, 0).r, 100);
      expect(map.measure().materials, before.materials);
      expect(map.measure(const MapBounds(0, 1, 2, 2)).materials, isEmpty);
      expect(map.describe(-1, 1), isEmpty);
    },
  );

  test('Rivers hover identifies every channel, pond and seam block in the offline region', () async {
    final d = waterDraft()
      ..waterStyles.addAll(waterTemplates.keys)
      ..biomePolicies['starter'] = 'Wetlands'
      ..channelFluid = 'lava';
    final p = Pack.unzip(d.build().zip());
    final noise = NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
    Future<WorldMap> frame(String layer) => estimateTerrainMap(
      p,
      1337,
      MapRequest(layer, x: 256, z: 256, size: 512, scale: 1),
      () => true,
      noise: noise,
    );
    final rivers = await frame('RIVER');
    final heights = (await frame('HEIGHT')).heights!;
    final volume = await estimateRegion(
      (pack: p, seed: 1337, x: 0, z: 0),
      () => true,
      noise: noise,
    );
    final counts = <String, int>{};
    int drops = 0, covered = 0;
    for (int i = 0; i < heights.length; i++) {
      final x = i % 512, z = i ~/ 512;
      final cell = rivers.at(x, z);
      final profile = rivers.waterMaterials![i]?.split(':').last;
      final block = volume.block(x, z, heights[i] + 1);
      if (cell == null) {
        if (profile != null || block != 'minecraft:air') {
          fail('Unexpected $block on dry land at $x $z');
        }
        continue;
      }
      final basin = cell.path == 'water/pond' || cell.path == 'water/lake';
      if (basin
          ? block != 'minecraft:water'
          : block != 'minecraft:lava' && block != 'minecraft:obsidian') {
        fail('Wrong base $block for ${cell.path} at $x $z');
      }
      var y = heights[i] + 1;
      while (y + 1 < volume.floor + volume.height &&
          volume.block(x, z, y + 1) != 'minecraft:air') {
        y++;
      }
      final top = volume.block(x, z, y);
      if (top.contains('level=8')) {
        drops++;
        if (block == 'minecraft:obsidian') covered++;
      }
      if (top.split('[').first != 'minecraft:$profile' ||
          !rivers.describe(x, z).endsWith('· $profile')) {
        fail('Wrong surface $top for $profile at $x $z');
      }
      counts.update(profile!, (n) => n + 1, ifAbsent: () => 1);
    }
    expect(drops, greaterThan(0));
    expect(covered, greaterThan(0));
    expect(rivers.visible.materials, {
      for (final e in counts.entries) 'minecraft:${e.key}': e.value,
    });
    final sample = rivers.measure(const MapBounds(16, 16, 80, 80));
    final hits = sample.shares.fold<double>(0, (a, b) => a + b.fraction);
    expect(
      sample.materials.values.fold<int>(0, (a, b) => a + b),
      (hits * 4096).round(),
    );
    expect(counts.keys, unorderedEquals(['water', 'lava', 'obsidian']));
  });
}
