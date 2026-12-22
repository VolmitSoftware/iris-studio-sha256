import 'dart:typed_data';
import 'dart:math' as math;

import 'atlas.dart';

import 'pack.dart';
import 'distribution.dart';
import 'preview.dart';
import 'caves.dart';

typedef Report = void Function(String activity, [double? fraction]);

// Large region responses stream separately from the small JSON preview API.
const maxLinkedRegionBytes = 128 << 20;
typedef RegionDownload = Future<Uint8List> Function(
  Uri address,
  String token,
  Map<String, int> query,
  Report report,
);
String regionIdentity(Map<String, int> query) =>
    '${query["region"]}/${query["seed"]}/${query["x"]}/${query["z"]}';

class PreviewCancelled implements Exception {
  const PreviewCancelled();
  @override
  String toString() => 'Preview cancelled';
}

/// Coordinates are in blocks for a map and chunks for an individual volume.
class MapRequest {
  final String layer, display;
  final String? region, highlight;
  final double visibleWidth, visibleHeight;
  final int x, z, size;
  final double scale;
  final bool shading, borders, water;
  const MapRequest(
    this.layer, {
    this.region,
    this.highlight,
    this.visibleWidth = 1,
    this.visibleHeight = 1,
    this.x = 0,
    this.z = 0,
    this.size = 384,
    this.scale = 4,
    this.shading = true,
    this.borders = true,
    this.water = true,
    this.display = 'PICKS',
  });

  bool matches(MapRequest other) =>
      layer == other.layer &&
      display == other.display &&
      region == other.region &&
      highlight == other.highlight &&
      visibleWidth == other.visibleWidth &&
      visibleHeight == other.visibleHeight &&
      x == other.x &&
      z == other.z &&
      size == other.size &&
      scale == other.scale &&
      shading == other.shading &&
      borders == other.borders &&
      water == other.water;
}

class NoiseRequest {
  final String path;
  final double span;
  final int x, z, size;
  const NoiseRequest(
    this.path, {
    this.span = 512,
    this.x = 0,
    this.z = 0,
    this.size = 384,
  });
}

class MapSubject {
  final int id, color;
  final String path, name;
  const MapSubject(this.id, this.color, this.path, this.name);
}

class PickBand {
  final String key, name;
  final int color;
  final double weight, share;
  const PickBand(this.key, this.name, this.color, this.weight, this.share);
  factory PickBand.from(Json json) => PickBand(
    json['key'],
    json['name'] ?? json['key'],
    json['color'],
    json['weight'].toDouble(),
    json['share'].toDouble(),
  );
}

class PickChart {
  final String title;
  final List<int> counts;
  final List<PickBand> bands;
  final int samples;
  const PickChart(this.title, this.counts, this.bands, this.samples);
  factory PickChart.from(Json json) => PickChart(
    json['title'],
    List<int>.from(json['counts']),
    [for (final row in json['rows']) PickBand.from(row)],
    json['samples'],
  );
}

class PickSection {
  final String key, name;
  final int color, samples;
  final List<PickChart> charts;
  const PickSection(this.key, this.name, this.color, this.samples, this.charts);
  factory PickSection.from(Json json) => PickSection(
    json['key'],
    json['name'] ?? json['key'],
    json['color'],
    json['samples'],
    [for (final chart in json['charts']) PickChart.from(chart)],
  );
}

typedef Share = ({MapSubject subject, double fraction});

/// Half-open tile coordinates. Count every pixel, including unlabeled dry
/// cells, so percentages always use the selected area as the denominator.
class MapBounds {
  final int x0,z0,x1,z1;
  const MapBounds(this.x0,this.z0,this.x1,this.z1);
  int get samples => (x1-x0)*(z1-z0);
}

class WorldMap {
  final MapRequest request;
  final Uint8List image;
  final ByteData labels;
  final Map<int, MapSubject> subjects;
  final bool exact, complete;
  final List<PickSection> picks;
  late final shares = _measure();

  /// Count only the visible portion of the centered, cropped tile.
  /// Several Iris instances can share a load key (e.g. shore and land).
  List<Share> _measure() {
    final n = request.size;
    final left = ((1 - request.visibleWidth) * n / 2).floor().clamp(0, n ~/ 2);
    final top = ((1 - request.visibleHeight) * n / 2).floor().clamp(0, n ~/ 2);
    final count = <String, int>{};
    final byPath = <String, MapSubject>{};
    final stride = math.max(1, n ~/ 512);
    int total = 0;
    for (var y = top; y < n - top; y += stride) {
      for (var x = left; x < n - left; x += stride) {
        final entry = at(x, y);
        total++;
        if (entry == null) continue;
        byPath[entry.path] = entry;
        count[entry.path] = (count[entry.path] ?? 0) + 1;
      }
    }
    return <Share>[
      for (final row in count.entries)
        (subject: byPath[row.key]!, fraction: row.value / total),
    ]..sort((a, b) => b.fraction.compareTo(a.fraction));
  }

  WorldMap(
    this.request,
    this.image,
    this.labels,
    this.subjects, {
    this.exact = true,
    this.complete = true,
    this.picks = const [],
  });

  MapSubject? at(int x, int z) {
    final n = request.size;
    if (x < 0 || z < 0 || x >= n || z >= n) return null;
    return subjects[labels.getInt16((z * n + x) * 2)];
  }
}

class StudioWindow {
  final int x, z;
  final String view;
  final bool dark;
  final void Function(String path) edit;
  final void Function(Map<String, Uint8List> files) review;
  final void Function(String error) error;
  final void Function() closed;
  final void Function(Uint8List image)? capture;
  const StudioWindow({
    required this.x,
    required this.z,
    required this.view,
    required this.dark,
    required this.edit,
    required this.review,
    required this.error,
    required this.closed,
    this.capture,
  });
}

/// Desktop owns an isolated, read-only snapshot for a limited time.
abstract interface class PreviewShare {
  String get code;
  bool get connected;
  DateTime get expires;
  void stop();
}

abstract interface class NoiseWorker {
  Future<Float32List> noise(Pack pack, int seed, NoiseRequest grid, {Report? report});
  void cancel();
}

abstract class StudioHost {
  bool Function(String key, bool command, bool shift)? onKey;
  void focusProjectSearch() {}
  void Function()? onAppearance;

  /// A local browser preview may resume the last saved workspace after a rebuild.
  String? Function()? onCheckpoint;
  String? takeCheckpoint() => null;

  /// A launch can prefill the review panel. It never exchanges a code.
  void watchPairing(void Function(String code)? show) {}
  void Function()? get openDesktop => null;
  bool get systemDark => true;
  RegionDownload? get regionDownload => null;
  Future<(int, String)> direct(Uri uri, {String? body, String? bearer}) =>
      throw UnsupportedError('Direct connections unavailable');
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
  Future<ExportResult> prepareExport(
    Pack source,
    ExportRequest request, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  Future<Uint8List> sampleRegion(String name) =>
      throw UnsupportedError('No bundled regions');
  Future<Uint8List> generateRegion(
    Pack pack,
    int seed,
    int x,
    int z, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  bool get hasEngine => false;
  Future<PreviewShare> sharePreview(Pack source, void Function() refresh) =>
      throw UnsupportedError('Requires desktop');
  bool get hasStudioWindow => false;
  Future<void> openStudio(Pack pack, int seed, StudioWindow options) =>
      throw UnsupportedError('Requires desktop');
  void closeStudio() {}
  void cancelPreview() {}
  Future<Json> assemble(
    Pack pack,
    int seed,
    String path,
    int layoutSeed, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  Future<CaveVolume> cave(
    Pack pack,
    int seed,
    CavePosition position, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => throw UnsupportedError('Requires desktop');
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
