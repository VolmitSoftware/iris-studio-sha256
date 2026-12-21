import 'dart:convert';
import 'dart:typed_data';

import 'preview.dart';

/// Geometry from IrisObjectIO. Tile payloads remain byte-for-byte in the pack.
/// Coordinates are signed, relative to the model's origin.
class FixedObject {
  final int width, height, depth, tiles;
  final Model model;
  FixedObject._(this.width, this.height, this.depth, this.tiles, this.model);

  factory FixedObject.read(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var pos = 0;
    void require(int length) {
      if (length < 0 || length > bytes.length - pos) {
        throw const FormatException('Truncated Iris object');
      }
    }

    int int32() {
      require(4);
      pos += 4;
      return data.getInt32(pos - 4);
    }

    int int16() {
      require(2);
      pos += 2;
      return data.getInt16(pos - 2);
    }

    String string() {
      require(2);
      final size = data.getUint16(pos);
      pos += 2;
      require(size);
      pos += size;
      // State names are resource identifiers. The file uses DataOutput.writeUTF.
      return utf8.decode(Uint8List.sublistView(bytes, pos - size, pos));
    }

    final width = int32(), height = int32(), depth = int32();
    if (width < 1 || height < 1 || depth < 1) {
      throw const FormatException('Invalid Iris object dimensions');
    }
    const header = 'Iris V2 IOB;';
    final v2 =
        bytes.length >= 26 &&
        data.getUint16(pos) == header.length &&
        ascii.decode(
              Uint8List.sublistView(bytes, 14, 26),
              allowInvalid: true,
            ) ==
            header;
    final palette = <String>[];
    if (v2) {
      string();
      final count = int16();
      if (count < 0) throw const FormatException('Invalid palette size');
      for (var i = 0; i < count; i++) {
        palette.add(string());
      }
    }
    final count = int32();
    if (count < 0 || count > (bytes.length - pos) ~/ 8) {
      throw const FormatException('Invalid Iris block count');
    }
    final model = Model();
    const skip = {
      'jigsaw',
      'structure_block',
      'structure_void',
      'moving_piston',
      'air',
      'void_air',
      'cave_air',
    };
    for (var i = 0; i < count; i++) {
      final x = int16(), y = int16(), z = int16();
      final index = v2 ? int16() : 0;
      if (v2 && (index < 0 || index >= palette.length)) {
        throw const FormatException('Unknown object palette entry');
      }
      final block = v2 ? palette[index] : string();
      if (skip.contains(
        block.split('[').first.replaceFirst('minecraft:', ''),
      )) {
        continue;
      }
      model.voxels.add((x: x, y: y, z: z, block: block));
    }
    final tiles = (v2 || pos < bytes.length) ? int32() : 0;
    if (tiles < 0 || tiles > (bytes.length - pos) ~/ 6) {
      throw const FormatException('Invalid tile data count');
    }
    model.voxels.sort((a, b) {
      final vertical = a.y.compareTo(b.y);
      return vertical != 0 ? vertical : (a.x + a.z).compareTo(b.x + b.z);
    });
    return FixedObject._(width, height, depth, tiles, model);
  }
}
