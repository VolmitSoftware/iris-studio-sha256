import 'dart:typed_data';

import 'atlas.dart';
import 'agent_port.dart';
import 'surface.dart';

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
  final String? region, highlight, structure;
  final double visibleWidth, visibleHeight;
  final int x, z, size;
  final double scale;
  final bool shading, borders, water;
  const MapRequest(
    this.layer, {
    this.region,
    this.highlight,
    this.structure,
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
      structure == other.structure &&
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

/// One-based palette indices. Zero denotes a pixel with no surface sample.
class WaterMaterials {
  final ByteData indices;
  final List<String> palette;
  WaterMaterials(this.indices, this.palette);
  String? operator [](int i) {
    final id = indices.getUint16(i * 2);
    return id == 0 ? null : palette[id - 1];
  }
}

class MapStats {
  final MapBounds box;
  final List<Share> shares;
  final Map<int,int> levels;
  final double mean;
  final Map<String, int> materials;
  const MapStats(this.box,this.shares,this.levels,this.mean,this.materials);
}

typedef StartChunk = ({int x, int z});

List<StartChunk> readStarts(MapRequest request, Object? data) {
  const invalid = FormatException('Invalid structure candidates');
  final half = request.scale * request.size / 2;
  if (data is! List || half > 2048 || data.length > (half / 8).ceil() * (half / 8).ceil()) {
    throw invalid;
  }
  final starts = <StartChunk>{};
  for (final pair in data) {
    if (pair case [int x, int z]) {
      final dx = x * 16 + 8 - request.x, dz = z * 16 + 8 - request.z;
      if (dx >= -half && dx < half && dz >= -half && dz < half &&
          starts.add((x:x,z:z))) {
        continue;
      }
    }
    throw invalid;
  }
  return starts.toList();
}

class WorldMap {
  final MapRequest request;
  final Uint8List image;
  final ByteData labels;
  final Map<int, MapSubject> subjects;
  final bool exact, complete;
  final List<PickSection> picks;
  final List<StartChunk> starts;
  final Int16List? heights;
  final WaterMaterials? waterMaterials;
  String describe(int x, int z) {
    final cell = at(x, z);
    if (cell == null) return '';
    final block = waterMaterials?[z * request.size + x]
        ?.split('[').first.replaceFirst('minecraft:', '');
    return block == null ? cell.name : '${cell.name} · $block';
  }

  late final visible = measure();
  List<Share> get shares => visible.shares;

  /// Selection bounds are half-open. Use the middle sample, with floor
  /// division so that block -1 belongs to region -1.
  (int, int) regionAt(MapBounds? bounds) {
    int axis(int origin, int sum) =>
        ((origin + (sum ~/ 2 - request.size ~/ 2) * request.scale) / 512).floor();
    return (
      axis(request.x, bounds == null ? request.size : bounds.x0 + bounds.x1),
      axis(request.z, bounds == null ? request.size : bounds.z0 + bounds.z1),
    );
  }

  MapStats measure([MapBounds? bounds]) {
    final n=request.size;
    final left=((1-request.visibleWidth)*n/2).floor().clamp(0,(n-1)~/2);
    final top=((1-request.visibleHeight)*n/2).floor().clamp(0,(n-1)~/2);
    final box=bounds ?? MapBounds(left,top,n-left,n-top);
    if(box.x0<0 || box.z0<0 || box.x1>n || box.z1>n || box.samples<=0 ||
        box.x1<=box.x0 || box.z1<=box.z0) {
      throw RangeError('Invalid map selection');
    }
    final counts=<int,int>{}, levels=<int,int>{};
    final ys=heights;
    final materials = <String, int>{};
    final water = waterMaterials;
    int sum=0;
    for(int z=box.z0;z<box.z1;z++) {
      for(int i=z*n+box.x0;i<z*n+box.x1;i++) {
        final id=labels.getInt16(i*2);
        counts[id]=(counts[id]??0)+1;
        if (water != null && id >= 0) {
          final key = water[i];
          if (key != null) materials[key] = (materials[key] ?? 0) + 1;
        }
        if(ys!=null) {
          final y=ys[i];
          sum+=y;
          levels[y]=(levels[y]??0)+1;
        }
      }
    }
    final byPath=<String,MapSubject>{}, hits=<String,int>{};
    for(final entry in counts.entries) {
      final subject=subjects[entry.key];
      if(subject==null) continue;
      byPath[subject.path]=subject;
      hits[subject.path]=(hits[subject.path]??0)+entry.value;
    }
    final rows=<Share>[
      for(final e in hits.entries)
        (subject:byPath[e.key]!,fraction:e.value/box.samples)
    ]..sort((a,b)=>b.fraction.compareTo(a.fraction));
    return MapStats(box, rows, levels, sum/box.samples, materials);
  }
  WorldMap(
    this.request,
    this.image,
    this.labels,
    this.subjects, {
    this.exact = true,
    this.complete = true,
    this.picks = const [],
    this.starts = const [],
    this.heights,
    this.waterMaterials,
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

abstract interface class MapWorker {
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report});
  void cancel();
}

abstract interface class NoiseWorker {
  Future<Float32List> noise(Pack pack, int seed, NoiseRequest grid, {Report? report});
  void cancel();
}

abstract interface class RegionWorker {
  bool get hasEngine;
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32});
  void cancelLiveRegion();
}

abstract class StudioHost implements RegionWorker {
  AgentPort? get agent => null;
  // A linked browser only samples on an explicit request.
  NoiseWorker? createNoiseWorker() => null;
  MapWorker? createMapWorker() => null;
  // A focused biome must never cancel the world explorer or another window.
  RegionWorker createBiomeWorker() => this;
  double get titleInset=>0;
  /// Called once a completed map is accepted by the active view, including
  /// maps computed within Studio and cached maps restored during navigation.
  void mapReady(WorldMap map) {}
  Future<WorldMap>? localMap(Pack pack,int seed,MapRequest request)=>null;
  PaneWindow? createPaneWindow() => null;
  bool get canDetachRegion => false;
  RegionWindow? createRegionWindow() => null;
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
  @override
  bool get hasEngine => false;
  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) =>
      throw UnsupportedError('Requires desktop');
  @override
  void cancelLiveRegion() {}
  void releaseInputs() {}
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
