import 'dart:typed_data';

import 'pack.dart';
import 'preview.dart';

abstract class StudioHost {
  Future<Pack?> open({bool folder = false});
  Future<Uint8List?> pick(String extension);
  Future<bool> save(String name, Uint8List data);
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  bool get canExportFolder => false;
  Future<bool> exportFolder(Pack pack) =>
      throw UnsupportedError('Requires desktop');
  bool get hasEngine => false;
  Future<List<Model>> models(Pack pack, String key) =>
      throw UnsupportedError("Requires desktop");
  Future<Chunk> generate(Pack pack, int seed, int x, int z) =>
      throw UnsupportedError('Requires desktop');
}
