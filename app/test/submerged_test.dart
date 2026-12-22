import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

Future<void> main() async {
  final atlas = await repositoryAtlas('..');
  test('low lily pads retain their texture color and water at region scale', () async {
    final area = await RegionVolume.estimate(0, 0, 0, 16,
        ['stone', 'water', 'lily_pad', 'air'], (x,z,emit) {
      emit(0,0);
      emit(1,1);
      emit(6,2);
      emit(7,3);
    }, () => true);
    final renderer = area.renderer(atlas);
    final pad = renderer.section('Y',6).rgba.first;
    final water = renderer.section('Y',5).rgba.first;
    final frame = (RegionOrbit(renderer)..pitch = 1.565..yaw = 0).render();
    final pond = frame.rgba[frame.width * (frame.height ~/ 2) + frame.width ~/ 2];
    int red(int c) => c & 255;
    int green(int c) => c >> 8 & 255;
    int blue(int c) => c >> 16 & 255;
    expect(green(pad), greaterThan(red(pad)));
    expect(green(pad), greaterThan(blue(pad)));
    expect(blue(pond), greaterThan(blue(pad)));
    expect(blue(pond), lessThan(blue(water)));
  });

  test('submerged block sprites retain fluid in every cutout', () {
    final water = atlas.render('water');
    for (final id in ['kelp', 'kelp_plant', 'seagrass', 'tall_seagrass[half=lower]',
      'tall_seagrass[half=upper]', 'sea_pickle', 'tube_coral_fan',
      'oak_slab[type=bottom,waterlogged=true]']) {
      final sprite = Model.blockSprite(atlas, 'minecraft:$id', 1);
      int tinted = 0, solid = 0;
      for (final p in water) {
        if (p.a == 0) continue;
        final q = sprite.getPixel(p.x, p.y);
        if (q.a == 255) {
          solid++;
        } else if (q.a == p.a && q.b == p.b && q.g == p.g && q.r == p.r) {
          tinted++;
        }
      }
      expect(solid, greaterThan(0), reason: id);
      expect(tinted + solid, water.where((p) => p.a != 0).length, reason: id);
      expect(tinted, greaterThan(0), reason: id);
    }
    for (final id in ['sea_pickle[waterlogged=false]', 'lily_pad', 'poppy',
      'oak_slab[type=bottom,waterlogged=false]']) {
      final sprite = Model.blockSprite(atlas, id, 0);
      expect(sprite.where((p) => p.a > 0 && p.a < 255), isEmpty, reason: id);
    }
  });

  test('a kelp cell changes only the actual plant pixels at the surface', () async {
    Future<Pixels> view(bool kelp) async {
      final area = await RegionVolume.estimate(0, 0, 0, 16,
          ['stone', 'water', 'kelp_plant', 'air'], (x,z,emit) {
        emit(0,0);
        emit(1,1);
        if (kelp && x == 256 && z == 256) emit(6,2);
        emit(7,3);
      }, () => true);
      final renderer = area.renderer(atlas);
      final base = renderer.render();
      return (await renderer.detail(base,32,0,() => true,
          crop: const RegionCrop(506,250,16,16,32)))!;
    }
    final clear = await view(false), plant = await view(true);
    final sprite = atlas.render('kelp_plant');
    int changed = 0;
    for (int i=0; i<plant.rgba.length; i++) {
      if (plant.rgba[i] == clear.rgba[i]) continue;
      final u = i % plant.width - 7 * 32, v = i ~/ plant.width - 304;
      expect(u, inInclusiveRange(0,63));
      expect(v, inInclusiveRange(0,63));
      expect(sprite.getPixel(u+2,v+2).a, 255);
      changed++;
    }
    expect(changed, greaterThan(0));
  });

  test('render the packaged Overworld shoreline using the current texture pack', () async {
    final region = RegionVolume.read(Uint8List.fromList(gzip.decode(
        File('lib/assets/regions/overworld.gz').readAsBytesSync())));
    final renderer = region.renderer(atlas);
    final base = renderer.render();
    for (int x=20; x<492; x++) {
      for (int z=20; z<492; z++) {
        if (!region.block(x,z,63).endsWith('kelp_plant')) continue;
        if (!region.block(x,z,64).endsWith('air')) continue;
        final row = base.height - 516 + (x+z-1) ~/ 2 - (63-region.floor);
        final close = await renderer.detail(base,32,0,() => true,
            crop: RegionCrop(502+x-z,row-9,24,20,32));
        expect(close, isNotNull);
        if (Platform.environment['IRIS_SHORELINE'] case final path?) {
          File(path).writeAsBytesSync(close!.png());
        }
        return;
      }
    }
    fail('Expected a surface kelp block');
  });
}
