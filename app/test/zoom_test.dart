import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'region_test.dart' show volume;

// High-contrast cutouts and gradients make a one-texel registration error
// visible without needing a locally installed texture pack.
class _TestAtlas implements Atlas {
  @override
  List<String> get blocks => ['stone', 'oak_leaves', 'grass_block'];

  @override
  im.Image render(String block, [Map<String, String> state = const {},int density=1]) {
    final image = im.Image(width: 68, height: 68, numChannels: 4);
    for (var y = 2; y < 66; y++) {
      for (var x = 2; x < 66; x++) {
        if (block == 'oak_leaves' && (x + y).isOdd) continue;
        image.setPixelRgba(x, y, x, y, blocks.indexOf(block) * 90, 255);
      }
    }
    return image;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('inverted terrain omits sky, tree gaps and exposed water', () {
    final area=RegionVolume.read(volume('stone')).cavities;
    expect(area.block(47,47,-16),'air');
    expect(area.block(47,47,-15),'opening');
    expect(area.block(47,47,-4),'opening');
    expect(area.block(47,47,-3),'air');
    expect(area.block(47,47,-2),'air');
    expect(area.block(50,50,-1),'air');
    expect(RegionVolume.read(volume('water')).cavities.hasOpenings,isFalse);
    expect(area.busiestLayer,-15);
    final renderer=area.renderer(_TestAtlas());
    final horizontal=renderer.section('Y',-8);
    expect(horizontal.rgba[47*64+47],0xffcfeb83);
    expect(horizontal.rgba.where((p)=>p!=0),hasLength(1));
    for(final axis in ['X','Z']){
      final frame=renderer.section(axis,axis=='X' ? -17 : 47);
      expect(frame.rgba.where((p)=>p!=0),hasLength(12));
      expect(frame.rgba[30*64+47],0xffcfeb83);
      expect(frame.rgba[31*64+47],0);
    }
  });

  test('cave volumes keep separated fluids and differences, with signed cuts', () {
    final cube=CaveVolume(-32,-48,0,'1',['']);
    final other=CaveVolume(-32,-48,0,'1',['']);
    for(final cell in [CaveCell.water,CaveCell.lava,CaveCell.pillar]){
      cube.cells[CaveVolume.index(31,cell.index,50)]=cell.index;
    }
    other.cells[CaveVolume.index(29,9,16)]=CaveCell.open.index;
    final area=cube.openings('Geometry');
    expect(area.block(31,50,-46),'air');
    expect(area.block(31,50,-45),'#489bff');
    expect(area.block(31,50,-44),'#ff6935');
    final delta=cube.openings('Difference',other:other);
    expect(delta.block(29,16,-39),'#ff81ac');
    expect(delta.block(31,50,-45),'#efb669');
    final camera=RegionOrbit(area.renderer(_TestAtlas()));
    for(final (axis,at) in [('X',31),('Y',-45),('Z',50)]){
      camera.axis=axis;
      expect(camera.render(cut:at-1).rgba.every((p)=>p==0),isTrue);
      expect(camera.render(cut:at).rgba.any((p)=>p!=0),isTrue);
    }
  });

  test('orbit occludes upper layers from below and lower layers from above', () {
    final area = RegionVolume.field(16, 0, (x, y, z) => y < 8 ? 0xff0000 : 0x0000ff);
    final camera = RegionOrbit(area.renderer(_TestAtlas()));
    for (final pitch in [-1.56, -1.1, 1.1, 1.56]) {
      camera.pitch = pitch;
      final frame = camera.render();
      final center = frame.rgba[(frame.height ~/ 2) * frame.width + frame.width ~/ 2];
      expect(center & 255, pitch < 0 ? greaterThan(0) : equals(0));
      expect((center >> 16) & 255, pitch > 0 ? greaterThan(0) : equals(0));
    }
  });

  test('the nearest corner follows a horizontal orbit drag', () {
    final area = RegionVolume.read(volume('grass_block', terrace: true));
    final camera = RegionOrbit(area.renderer(_TestAtlas()));
    double corner() {
      final frame = camera.render();
      final last = frame.rgba.lastIndexWhere((pixel) => pixel != 0);
      expect(last, greaterThan(0));
      return (last % frame.width) / frame.width;
    }

    final start = corner();
    final pitch = camera.pitch;
    camera.turn(40, 0);
    expect(corner(), greaterThan(start + .1));
    camera.turn(-80, 0);
    expect(corner(), lessThan(start - .1));
    expect(camera.pitch, pitch);
  });

  test('camera accounts for fit, density, overscan and bounds', () {
    RegionCrop? view(
      double z,
      double dx,
      double dy, {
      bool pad = true,
      double ratio = 1,
    }) => RegionCrop.visible(1000, 800, 800, 400, z, dx, dy, ratio, pad: pad);
    expect(view(5, -2000, -1000), isNull);
    expect(view(5, -2000, -1000, ratio: 2), isNotNull);
    expect(view(8, 900, 0), isNull);
    expect(view(8, -1200, -3200), isNull);
    final corner = view(8, -1200, 0, pad: false)!;
    expect(
      (corner.left, corner.top, corner.width, corner.height),
      (0, 0, 200, 100),
    );
    final padded = view(8, -1200, 0)!;
    expect(padded.contains(view(8, -1220, -14, pad: false)!), isTrue);
    expect(padded.contains(view(8, -1600, -300, pad: false)!), isFalse);
    final center = view(20, -7600, -3800, pad: false)!;
    expect(
      (center.left, center.top, center.right, center.bottom),
      (460, 380, 540, 420),
    );
    expect(center.scale, 16);
    expect(view(20, -7600, -3800, ratio: 2)!.scale, 32);
    expect(view(64, -25200, -12600)!.scale, 32);
  });

  for (final terrace in [false, true]) {
    test(
      'clipped close-ups match whole slice pixels, terrace $terrace',
      () async {
        final renderer = RegionVolume.read(
          volume('grass_block', terrace: terrace),
        ).renderer(_TestAtlas());
        for (final turn in [0, 1, 2, 3]) {
          final base = renderer.render(turn: turn, cut: turn.isOdd ? -7 : null);
          const scale = 8;
          final full = (await renderer.detail(base, scale, turn, () => true))!;
          for (final (x, y) in [
            (0, 0),
            (45, 31),
            (64, 39),
            (89, 30),
            (106, base.height - 17),
          ]) {
            final crop = RegionCrop(
              x,
              y,
              math.min(26, base.width - x),
              17,
              scale,
            );
            final part = (await renderer.detail(
              base,
              scale,
              turn,
              () => true,
              crop: crop,
            ))!;
            final expected = Uint32List(part.width * part.height);
            for (int row = 0; row < part.height; row++) {
              final start = (y * scale + row) * full.width + x * scale;
              expected.setRange(
                row * part.width,
                (row + 1) * part.width,
                full.rgba,
                start,
              );
            }
            expect(part.rgba, expected, reason: 'turn $turn at $x,$y');
          }
        }
      },
    );
  }
  test('rejects stale work and invalid areas before drawing', () async {
    final renderer = RegionVolume.read(volume('grass_block'))
        .renderer(_TestAtlas());
    final base = renderer.render();
    expect(await renderer.detail(base, 16, 0, () => false), isNull);
    expect(
      await renderer.detail(
        base,
        16,
        0,
        () => true,
        crop: const RegionCrop(-1, 0, 1, 1, 16),
      ),
      isNull,
    );
    expect(
      await renderer.detail(
        base,
        32,
        0,
        () => true,
        crop: const RegionCrop(0, 0, 1, 1, 16),
      ),
      isNull,
    );
  });
}
