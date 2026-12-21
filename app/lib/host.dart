import 'dart:typed_data';

import 'pack.dart';
import 'preview.dart';

typedef Report = void Function(String activity, [double? fraction]);

class PreviewCancelled implements Exception {
  const PreviewCancelled();
  @override
  String toString() => 'Preview cancelled';
}

/// Coordinates are in blocks for a map and chunks for an individual volume.
class MapRequest {
  final String layer, display;
  final int x, z, size;
  final double scale;
  final bool shading, borders, water;
  const MapRequest(
    this.layer, {
    this.x = 0,
    this.z = 0,
    this.size = 384,
    this.scale = 4,
    this.shading = true,
    this.borders = true,
    this.water = true,
    this.display = 'PICKS',
  });
}

class MapSubject {
  final int id, color;
  final String path, name;
  const MapSubject(this.id, this.color, this.path, this.name);
}

class WorldMap {
  final MapRequest request;
  final Uint8List image;
  final ByteData labels;
  final Map<int, MapSubject> subjects;
  final bool exact;
  WorldMap(
    this.request,
    this.image,
    this.labels,
    this.subjects, {
    this.exact = true,
  });

  MapSubject? at(int x, int z) {
    final n = request.size;
    if (x < 0 || z < 0 || x >= n || z >= n) return null;
    return subjects[labels.getInt16((z * n + x) * 2)];
  }
}

abstract class StudioHost {
  Future<Pack?> open({bool folder = false});
  Future<Uint8List?> pick(String extension);
  Future<bool> save(String name, Uint8List data);
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> saveDraft(String key, Pack pack) async {
    await write(key, pack.asDraft());
  }

  Future<Pack> loadDraft(String key) async {
    final value = await read(key);
    if (value == null) throw StateError('Draft is missing');
    return Pack.fromDraft(value);
  }

  bool get canExportFolder => false;
  Future<bool> exportFolder(Pack pack) =>
      throw UnsupportedError('Requires desktop');
  bool get hasEngine => false;
  void cancelPreview() {}
  Future<List<Model>> models(Pack pack, String key, {Report? report}) =>
      throw UnsupportedError('Requires desktop');
  Future<Chunk> generate(Pack pack, int seed, int x, int z, {Report? report}) =>
      throw UnsupportedError('Requires desktop');
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
}
