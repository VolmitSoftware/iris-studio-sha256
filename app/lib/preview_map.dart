import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'host.dart';
import 'pack.dart';

/// The same map layers are selectable on desktop and through a local share.
const mapLayers = {
  'Biomes': 'BIOME',
  'Regions': 'REGION',
  'Height': 'HEIGHT',
  'Rivers': 'RIVER',
  'Land biomes': 'BIOME_LAND',
  'Sea biomes': 'BIOME_SEA',
  'Cave land': 'CAVE_LAND',
  'Object Load': 'OBJECT_LOAD',
  'Decorator Load': 'DECORATOR_LOAD',
  'Layer Load': 'LAYER_LOAD',
};

/// Only resource keys from the shared pack can be passed to the renderer.
class PreviewMap {
  static Json options(MapRequest r) => {
    'layer': r.layer,
    'display': r.display,
    'x': r.x,
    'z': r.z,
    'size': r.size,
    'scale': r.scale,
    'width': r.visibleWidth,
    'height': r.visibleHeight,
    'shading': r.shading,
    'borders': r.borders,
    'water': r.water,
    if (r.region != null) 'region': r.region,
    if (r.structure != null) 'structure': r.structure,
    if (r.highlight != null) 'highlight': r.highlight,
  };

  static MapRequest request(Pack pack, Json fields) {
    const invalid = FormatException('Invalid map options.');
    final layer = fields['layer'], display = fields['display'];
    final region = fields['region'], highlight = fields['highlight'];
    if (!mapLayers.containsValue(layer) ||
        !const {'PICKS', 'NOISE', 'BOTH'}.contains(display) ||
        (region != null &&
            (region is! String ||
                layer != 'REGION' ||
                !pack.files.containsKey('regions/$region.json'))) ||
        (highlight != null &&
            (highlight is! String ||
                (layer == 'RIVER'
                    ? !RegExp(r'^water/[a-z0-9_-]+$').hasMatch(highlight)
                    : !pack.files.containsKey(highlight) ||
                          !RegExp(r'^(biomes|regions)/.+\.json$')
                              .hasMatch(highlight))))) {
      throw invalid;
    }
    int coordinate(String key) {
      final v = fields[key];
      if (v is! int || v < -30000000 || v > 30000000) throw invalid;
      return v;
    }

    double fraction(String key, double min, double max) {
      final v = fields[key];
      if (v is! num || !v.isFinite || v < min || v > max) throw invalid;
      return v.toDouble();
    }

    final size = fields['size'];
    final structure = fields['structure'];
    if (size is! int ||
        (structure != null && (layer != 'BIOME' || structure is! String ||
            (structure != '*' && !pack.files.containsKey('structures/$structure.json')) ||
            size * fraction('scale', .25, 64) > 4096)) ||
        size < 1 ||
        size > 640 ||
        fields['shading'] is! bool ||
        fields['borders'] is! bool ||
        fields['water'] is! bool) {
      throw invalid;
    }
    return MapRequest(
      layer,
      display: display,
      x: coordinate('x'),
      z: coordinate('z'),
      size: size,
      scale: fraction('scale', .25, 64),
      region: region,
      structure: structure,
      highlight: highlight,
      visibleWidth: fraction('width', 0, 1),
      visibleHeight: fraction('height', 0, 1),
      shading: fields['shading'],
      borders: fields['borders'],
      water: fields['water'],
    );
  }

  static Json encode(WorldMap map, int seed) => {
    'seed': seed,
    'map': options(map.request),
    'complete': map.complete,
    'png': base64Encode(map.image),
    'labels': base64Encode(Uint8List.sublistView(map.labels)),
    if (map.waterMaterials case final water?)
      'waterMaterials': {
        'palette': water.palette,
        'indicesBE': base64Encode(Uint8List.sublistView(water.indices)),
      },
    if (map.request.structure != null)
      'starts': [for (final chunk in map.starts) [chunk.x, chunk.z]],
    if (map.heights case final heights?)
      'heightsLE': base64Encode(Uint8List.sublistView(heights)),
    'subjects': [
      for (final s in map.subjects.values)
        {'id': s.id, 'color': s.color, 'path': s.path, 'name': s.name},
    ],
    'picks': [
      for (final s in map.picks)
        {
          'key': s.key,
          'name': s.name,
          'color': s.color,
          'samples': s.samples,
          'charts': [
            for (final c in s.charts)
              {
                'title': c.title,
                'samples': c.samples,
                'counts': c.counts,
                'rows': [
                  for (final b in c.bands)
                    {
                      'key': b.key,
                      'name': b.name,
                      'color': b.color,
                      'weight': b.weight,
                      'share': b.share,
                    },
                ],
              },
          ],
        },
    ],
  };

  static WorldMap decode(Map response, MapRequest expected, int seed) {
    const invalid = FormatException(
      'Desktop returned an incomplete or mismatched map.',
    );
    try {
      final fields = response['map'] as Json;
      if (response['seed'] != seed ||
          options(expected).entries.any((e) => fields[e.key] != e.value) ||
          fields['region'] != expected.region ||
          fields['structure'] != expected.structure ||
          fields['highlight'] != expected.highlight) {
        throw invalid;
      }
      final n = expected.size;
      final png = base64Decode(response['png']);
      final header = ByteData.sublistView(png);
      final labels = base64Decode(response['labels']);
      final heights = response['heightsLE'] == null ? null : base64Decode(response['heightsLE']);
      if (heights!=null && (expected.layer!='HEIGHT' || heights.length!=n*n*2)) throw invalid;
      if (header.getUint32(0) != 0x89504e47 ||
          header.getUint32(4) != 0x0d0a1a0a ||
          header.getUint32(16) != n ||
          header.getUint32(20) != n ||
          labels.length != 2 * n * n) {
        throw invalid;
      }
      final picks = [
        for (final section in response['picks']) PickSection.from(section),
      ];
      for (final section in picks) {
        for (final chart in section.charts) {
          if (chart.counts.isEmpty ||
              chart.counts.any((v) => v < 0) ||
              chart.bands.any(
                (b) =>
                    !b.share.isFinite ||
                    !b.weight.isFinite ||
                    b.share < 0 ||
                    b.weight < 0 ||
                    b.weight > 1 ||
                    b.share > 1,
              )) {
            throw invalid;
          }
        }
      }
      final subjects = <int, MapSubject>{};
      for (final s in response['subjects']) {
        final id = s['id'] as int;
        if (id == -1 || id < -32768 || id > 32767 || subjects.containsKey(id)) {
          throw invalid;
        }
        subjects[id] = MapSubject(id, s['color'], s['path'], s['name']);
      }
      WaterMaterials? water;
      if (response['waterMaterials'] case final data?) {
        if (expected.layer != 'RIVER') throw invalid;
        final palette = List<String>.from(data['palette'] as List);
        final indices = base64Decode(data['indicesBE']);
        if (indices.length != labels.length ||
            palette.length > 65535 ||
            palette.any((key) => key.isEmpty || key.length > 1024)) {
          throw invalid;
        }
        water = WaterMaterials(ByteData.sublistView(indices), palette);
      }
      final ids = ByteData.sublistView(labels);
      for (int i = 0; i < labels.length; i += 2) {
        final id = ids.getInt16(i);
        if (water != null && water.indices.getUint16(i) > water.palette.length) {
          throw invalid;
        }
        if (id != -1 && !subjects.containsKey(id)) throw invalid;
      }
      return WorldMap(
        expected,
        png,
        ids,
        subjects,
        complete: response['complete'],
        waterMaterials: water,
        picks: picks,
        starts: expected.structure == null ? const [] : readStarts(expected, response['starts']),
        heights: heights==null ? null : Int16List.sublistView(heights),
      );
    } catch (_) {
      throw invalid;
    }
  }
}
