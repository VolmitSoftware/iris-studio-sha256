import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'creation.dart';
import 'pack.dart';
import 'preview.dart';

/// Offline Iris output, kept outside the template's authoring files.
class TerrainSamples {
  final Archive _archive;
  TerrainSamples(Uint8List bytes) : _archive = ZipDecoder().decodeBytes(bytes);

  static String fingerprint(Pack pack) {
    final files = pack.files.keys.toList()..sort();
    return sha256
        .convert(
          encodeDocument({
            for (final file in files)
              file: sha256.convert(pack.files[file]!).toString(),
          }),
        )
        .toString();
  }

  Uint8List icon(Foundation type, int index) =>
      _archive.findFile('${type.name}/$index.png')!.content;
  int count(Foundation type) => _archive
      .where(
        (file) =>
            file.name.startsWith('${type.name}/') && file.name.endsWith('.bin'),
      )
      .length;
  Chunk chunk(Foundation type, int index) =>
      Chunk.read(_archive.findFile('${type.name}/$index.bin')!.content);
  String version(Foundation type) =>
      String.fromCharCodes(_archive.findFile('${type.name}/source')!.content);
}

class GalleryView {
  int location = 0, turn = 0;
  int? level;
  Object? _last;
  Uint8List? _rendered;
  Chunk? _chunk;

  void select(int next) {
    location = next;
    level = null;
    turn = 0;
    _chunk = null;
  }

  Chunk load(TerrainSamples samples, Foundation preset) =>
      _chunk ??= samples.chunk(preset, location);

  Uint8List render(Landscape renderer, Chunk chunk, int? cut) {
    final version = (chunk, turn % 4, cut);
    if (_last != version) {
      _rendered = renderer.surface(chunk, angle: turn, cut: cut);
      _last = version;
    }
    return _rendered!;
  }
}
