import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/samples.dart';
import 'package:test/test.dart';

Uint8List volume(String material, {bool terrace = false}) {
  final out = BytesBuilder();
  void int32(int value) =>
      out.add((ByteData(4)..setInt32(0, value)).buffer.asUint8List());
  void int16(int value) =>
      out.add((ByteData(2)..setUint16(0, value)).buffer.asUint8List());
  int32(0x49525331);
  int32(-4);
  int32(0);
  int32(-16);
  int16(32);
  int16(4);
  int32(4);
  for (final name in ['air', 'stone', 'oak_leaves', material]) {
    int16(name.length);
    out.add(utf8.encode(name));
  }
  void run(int y, int id) => out.add(
    (ByteData(
      4,
    )..setUint32(0, id << 16 | y, Endian.little)).buffer.asUint8List(),
  );
  for (int i = 0; i < 4096; i++) {
    final x = (i >> 10) * 16 + ((i >> 4) & 15),
        z = ((i >> 8) & 3) * 16 + (i & 15);
    run(0, 1);
    if (terrace) {
      final level = x <= 28 ? 9 : 8;
      run(level, 3);
      run(level + 1, 0);
      continue;
    }
    run(1, 0);
    if (x == 47 && z == 47) {
      run(13, 3);
      run(14, 0);
    }
    if (x == z && (x == 47 || x == 50)) {
      run(24, 2);
      run(25, 0);
    }
  }
  return out.takeBytes();
}

void main() {
  test('isolating cave fluids preserves buried pools and omits dry openings and the sea', () async {
    final terrain = await RegionVolume.estimate(
      -32,
      0,
      -64,
      16,
      [
        'stone',
        'air',
        'water',
        'lava',
        'minecraft:oak_fence[waterlogged=true]',
        'kelp_plant',
        'lily_pad',
      ],
      (x, z, emit) {
        emit(0, 0);
        if (x == 0 && z < 4) {
          emit(1, 2 + z);
          emit(2, 1);
          emit(6, 0);
        }
        emit(7, 2);
        emit(8, 6);
        emit(9, 1);
      },
      () => true,
    );
    final fluids = terrain.caveFluids;
    expect(fluids.limits, terrain.limits);
    expect(fluids.busiestLayer, -63);
    for (int z = 0; z < 4; z++) {
      expect(fluids.block(0, z, -63), z == 1 ? 'lava' : 'water');
      expect(fluids.block(0, z, -62), 'air');
      expect(fluids.block(0, z, -57), 'air');
      expect(terrain.cavities.block(0, z, -62), 'opening');
    }
    expect(terrain.caveFluids, same(fluids));
  });

  final samples = TerrainSamples(
    File('lib/assets/samples.zip').readAsBytesSync(),
  );
  for (final type in Foundation.values) {
    test('${type.title} covers one complete MCA footprint', () {
      final data = File('lib/assets/regions/${type.name}.gz').readAsBytesSync();
      final area = RegionVolume.read(Uint8List.fromList(gzip.decode(data)));
      expect(area.width, 512);
      expect(area.x % 32, 0);
      expect(area.z % 32, 0);
      expect(area.floor, -64);
      expect(area.height, 384);
      expect(area.block(511, 511, -64), isNotEmpty);
      expect(samples.regionIcon(type).take(4), [137, 80, 78, 71]);
      final matches = [
        for (int i = 0; i < samples.count(type); i++) samples.chunk(type, i),
      ].where((c) => c.x >> 5 == area.x >> 5 && c.z >> 5 == area.z >> 5);
      expect(matches, isNotEmpty);
      final chunk = matches.first;
      int total = 0, same = 0;
      for (int i = 0; i < 256; i++) {
        for (int y = 0; y < chunk.height; y += 7) {
          total++;
          if (area.block(
                (chunk.x - area.x) * 16 + i ~/ 16,
                (chunk.z - area.z) * 16 + i % 16,
                y + area.floor,
              ) ==
              chunk.block(i, y)) {
            same++;
          }
        }
      }
      expect(same / total, greaterThan(.95));
    });
  }
  test('aligned negative origins, overhangs and invalid runs', () {
    final bytes = volume('snow_block');
    final area = RegionVolume.read(bytes);
    expect(area.x, -4);
    expect(area.regionX, -1);
    expect(area.containsChunk(-4, 0), isTrue);
    expect(area.containsChunk(-1, 3), isTrue);
    expect(area.containsChunk(-5, 0), isFalse);
    expect(area.containsChunk(0, 0), isFalse);
    expect(area.containsChunk(-2, 4), isFalse);
    expect(area.block(47, 47, -3), 'snow_block');
    expect(area.block(47, 47, -2), 'air');
    expect(area.block(47, 47, 8), 'oak_leaves');
    expect(() => area.block(-1, 47, 0), throwsRangeError);
    expect(
      () => RegionVolume.read(bytes.sublist(0, bytes.length - 8)),
      throwsFormatException,
    );
    expect(() => RegionVolume.read(bytes..[7] = 255), throwsFormatException);
  });
}
