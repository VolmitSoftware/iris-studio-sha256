import 'dart:async';

import 'host.dart';
import 'live_region.dart';
import 'live_water.dart';
import 'materials.dart';
import 'noise.dart';
import 'pack.dart';
import 'preview.dart';
import 'sketch.dart';
import 'terrain_grid.dart';

enum GeographyLayer {
  layers('', 'Layers', 'palettes'),
  biomes('BIOME', 'Biome map', 'biomes'),
  height('HEIGHT', 'Height map', 'height'),
  rivers('RIVER', 'Rivers map', 'rivers'),
  terrain('', '3D terrain', 'world-3d');

  final String key, title, icon;
  const GeographyLayer(this.key, this.title, this.icon);
}

typedef GeographyArea = ({int x, int z, double span});

/// A window owns one focused pack and one worker. The same worker samples
/// its maps and builds its region, even when other resources are open.
class LiveGeography {
  final RegionWorker worker;
  final NoiseAtlas? noise;
  final String path;
  final Duration delay;
  final listeners = <void Function()>{};
  late LiveRegion terrain = LiveRegion(worker, _onTerrain, noise: noise);
  GeographyLayer layer;
  Model? materialLayers;
  GeographyArea area;
  int variation = 0;
  int seed = 0;
  int? roofCut;
  Pack? _draft, _source;
  String? _region;
  int _version = 0;
  Timer? _timer;
  WorldMap? frame;
  String? error;
  String status = '';
  bool pending = false;

  LiveGeography(
    this.worker,
    this.path,
    int cx,
    int cz, {
    this.noise,
    this.delay = const Duration(milliseconds: 220),
  }) : layer = path.startsWith('biomes/')
           ? GeographyLayer.terrain
           : GeographyLayer.biomes,
       area = _center((cx - cx % 32) ~/ 32, (cz - cz % 32) ~/ 32);

  static GeographyArea _center(int x, int z) =>
      (x: x * 512 + 256, z: z * 512 + 256, span: 512.0);
  int get rx => (area.x / 512).floor();
  int get rz => (area.z / 512).floor();
  bool get biome => path.startsWith('biomes/');
  Iterable<GeographyLayer> get availableLayers => GeographyLayer.values.where(
    (layer) =>
        layer !=
        (biome && _region == null
            ? GeographyLayer.biomes
            : GeographyLayer.layers),
  );
  bool get in3D => layer == GeographyLayer.terrain;
  bool get retryable => error != null || (!pending && frame?.complete == false);
  (int, int) target(MapBounds? selection) =>
      selection == null ? (rx, rz) : frame?.regionAt(selection) ?? (rx, rz);

  void _refresh() {
    for (final listener in listeners.toList()) {
      listener();
    }
  }

  void _onTerrain() {
    if (!in3D || _source == null) return;
    status = terrain.status;
    error = terrain.error;
    pending = !terrain.ready && error == null;
    _refresh();
  }

  void follow(Pack draft, int worldSeed, {String? region}) {
    if (draft == _draft && worldSeed == seed && region == _region) return;
    if (region != _region) {
      _region = region;
      if (!availableLayers.contains(layer)) {
        layer = region == null ? GeographyLayer.terrain : GeographyLayer.biomes;
        frame = null;
        materialLayers = null;
      }
    }
    final first = _draft == null;
    seed = worldSeed;
    _draft = draft;
    try {
      final source = terrainSource(draft, region ?? path);
      _source = source;
      roofCut = worker.hasEngine ? terrainRoofCut(source) : null;
    } on FormatException catch (e) {
      _source = null;
      _version++;
      _timer?.cancel();
      terrain.dispose();
      terrain = LiveRegion(worker, _onTerrain, noise: noise);
      error = e.message;
      frame = null;
      materialLayers = null;
      pending = false;
      return;
    }
    _queue(first: first);
  }

  void select(GeographyLayer next, {MapBounds? selection}) {
    if (!availableLayers.contains(next) || next == layer && !retryable) return;
    if (in3D && !terrain.ready) {
      terrain.dispose();
      terrain = LiveRegion(worker, _onTerrain, noise: noise);
    }
    if (next == GeographyLayer.terrain) {
      final (x, z) = target(selection);
      area = _center(x, z);
    } else if (in3D) {
      area = _center(rx, rz);
    } else if (next == GeographyLayer.rivers && area.span > 8192) {
      area = (x: area.x, z: area.z, span: 8192.0);
    }
    layer = next;
    materialLayers = null;
    frame = null;
    _queue(first: true);
    _refresh();
  }

  void move(GeographyArea next) {
    if (next == area) return;
    area = next;
    _queue();
    _refresh();
  }

  void nextSeed() {
    variation++;
    _queue();
    _refresh();
  }

  void _queue({bool first = false}) {
    final source = _source;
    if (source == null) return;
    final version = ++_version;
    _timer?.cancel();
    final currentSeed = seed + variation;
    error = null;
    if (layer == GeographyLayer.layers) {
      pending = false;
      materialLayers = null;
      try {
        final layers = layersFor(source.read(path), 'layers');
        final sample = PaletteSample(source, layers, currentSeed);
        if (sample.model.voxels.isEmpty) {
          throw const FormatException(
            'Add a surface layer to preview materials.',
          );
        }
        materialLayers = sample.model;
        status = '${layers.length} layers · ${sample.counts.length} materials';
      } on FormatException catch (e) {
        error = e.message;
      }
      return;
    }
    if (in3D) {
      terrain.follow(
        source,
        currentSeed,
        rx * 32,
        rz * 32,
        force: terrain.error != null,
      );
      status = terrain.status;
      pending = !terrain.ready;
      return;
    }
    final request = MapRequest(
      layer.key,
      size: 512,
      x: area.x,
      z: area.z,
      scale: area.span / 512,
      water: layer == GeographyLayer.rivers,
      borders: false,
      shading: layer != GeographyLayer.rivers,
    );
    bool active() => version == _version;
    pending = true;
    status = 'Sampling ${layer.title.toLowerCase()}…';
    _timer = Timer(first ? Duration.zero : delay, () async {
      void display(WorldMap value, {bool sampling = false}) {
        if (!active()) return;
        frame = value;
        pending = sampling;
        status = !value.exact
            ? 'Estimate'
            : value.complete
            ? 'Iris'
            : sampling
            ? 'Partial coverage'
            : 'Incomplete · Click the layer to retry';
        _refresh();
      }

      try {
        final local = worker;
        if (local is MapWorker && worker.hasEngine) {
          final sampler = local as MapWorker;
          final result = await followWater(
            sample: () => sampler.map(source, currentSeed, request),
            active: active,
            progressive: true,
            partial: (frame) => display(frame, sampling: true),
          );
          if (!active()) return;
          display(result);
        } else if (usesTerrainGrid(source, request)) {
          display(
            await estimateTerrainMap(
              source,
              currentSeed,
              request,
              active,
              noise: noise,
              pools: terrain.poolsFor(source, currentSeed),
            ),
          );
        } else {
          display(sketch(source, request, currentSeed));
        }
      } catch (e) {
        if (!active()) return;
        error = e.toString();
        pending = false;
        _refresh();
      }
    });
  }

  void dispose() {
    _version++;
    _timer?.cancel();
    listeners.clear();
    terrain.dispose();
  }
}
