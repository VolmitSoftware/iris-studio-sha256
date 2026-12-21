import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'caves.dart';
import 'host.dart';
import 'pack.dart';
import 'preview.dart';
import 'resources.dart';
import 'schema.dart';

/// Only scalar controls can cross the link. Desktop resolves every resource
/// from its own immutable snapshot and rejects extra options.
sealed class PreviewTool<T> {
  const PreviewTool();
  Json get options;
  T decode(Json result);

  static const invalid = FormatException('Invalid preview options.');
  static const mismatch = FormatException('Unexpected desktop preview.');

  bool matches(Object? data) {
    final expected = options;
    return data is Map &&
        data.length == expected.length &&
        expected.entries.every(
          (e) => data.containsKey(e.key) && data[e.key] == e.value,
        );
  }

  static PreviewTool parse(Pack pack, Map data) {
    int integer(String key, [int limit = 9007199254740991]) {
      final v = data[key];
      if (v is! int || v < -limit || v > limit) throw invalid;
      return v;
    }

    String file(Set<String> types) {
      final path = data['path'];
      if (path is! String || !pack.files.containsKey(path)) throw invalid;
      final type = Schemas.forPath(path);
      if (!types.contains(type) ||
          !path.endsWith('.${extensionFor(type)}') ||
          !path.contains('/') ||
          loadKey(path).isEmpty ||
          path.contains('#')) {
        throw invalid;
      }
      return path;
    }

    final PreviewTool tool;
    switch (data['tool']) {
      case 'noise':
        final span = data['span'], size = integer('size', 480);
        if (size < 1 ||
            span is! num ||
            !span.isFinite ||
            span < 4 ||
            span > 65536) {
          throw invalid;
        }
        tool = NoiseTool(
          integer('seed'),
          NoiseRequest(
            file({'generators', 'expressions', 'image-maps'}),
            span: span.toDouble(),
            x: integer('x', 30000000),
            z: integer('z', 30000000),
            size: size,
          ),
        );
      case 'cave':
        final offset = integer('offset');
        if (data['path'] == null && offset != 0) throw invalid;
        tool = CaveTool(
          integer('seed'),
          CavePosition(
            data['path'] == null ? null : file({'caves'}),
            x: integer('x', 30000000),
            y: integer('y', 30000000),
            z: integer('z', 30000000),
            offset: offset,
          ),
        );
      case 'models':
        final path = file({'procedural', 'objects'});
        if (data['seed'] != null && !path.startsWith('procedural/')) {
          throw invalid;
        }
        tool = ModelTool(path, data['seed'] == null ? null : integer('seed'));
      case 'assembly':
        tool = AssemblyTool(
          integer('seed'),
          file({'structures'}),
          integer('layout'),
        );
      default:
        throw invalid;
    }
    if (!tool.matches(data)) throw invalid;
    return tool;
  }
}

class NoiseTool extends PreviewTool<Float32List> {
  final int seed;
  final NoiseRequest grid;
  const NoiseTool(this.seed, this.grid);
  @override
  Json get options => {
    'tool': 'noise',
    'seed': seed,
    'path': grid.path,
    'x': grid.x,
    'z': grid.z,
    'span': grid.span,
    'size': grid.size,
  };

  Json encode(Float32List samples) {
    final bytes = ByteData(samples.length * 4);
    for (int i = 0; i < samples.length; i++) {
      bytes.setFloat32(i * 4, samples[i]);
    }
    return {'samples': base64Encode(bytes.buffer.asUint8List())};
  }

  @override
  Float32List decode(Json result) {
    final data = ByteData.sublistView(base64Decode(result['samples']));
    final length = grid.size * grid.size;
    if (data.lengthInBytes != 4 * length) throw PreviewTool.mismatch;
    final values = Float32List(length);
    for (int i = 0; i < length; i++) {
      values[i] = data.getFloat32(i * 4);
    }
    return values;
  }
}

class CaveTool extends PreviewTool<CaveVolume> {
  final int seed;
  final CavePosition point;
  const CaveTool(this.seed, this.point);
  @override
  Json get options => {
    'tool': 'cave',
    'seed': seed,
    'path': point.path,
    'x': point.x,
    'y': point.y,
    'z': point.z,
    'offset': point.offset,
  };

  Json encode(CaveVolume cube) {
    // Preserve the Java engine's cell, biome and optional density format.
    final density = cube.density;
    final stride = density == null ? 3 : 7;
    final data = ByteData(CaveVolume.total * stride);
    for (int i = 0; i < CaveVolume.total; i++) {
      final k = i * stride;
      data.setUint8(k, cube.cells[i]);
      data.setUint16(k + 1, cube.labels[i]);
      if (density != null) data.setFloat32(k + 3, density[i]);
    }
    return {
      'origin': [cube.x, cube.y, cube.z],
      'size': CaveVolume.n,
      'seed': cube.seed,
      'density': density != null,
      'biomes': cube.biomes.skip(1).toList(),
      'volume': base64Encode(data.buffer.asUint8List()),
    };
  }

  @override
  CaveVolume decode(Json result) {
    final cube = CaveVolume.decode(base64Decode(result['volume']), result);
    if (cube.x != point.x - CaveVolume.n ~/ 2 ||
        cube.z != point.z - CaveVolume.n ~/ 2) {
      throw PreviewTool.mismatch;
    }
    return cube;
  }
}

class ModelTool extends PreviewTool<List<Model>> {
  final String path;
  final int? previewSeed;
  const ModelTool(this.path, this.previewSeed);
  @override
  Json get options => {'tool': 'models', 'path': path, 'seed': previewSeed};
  String get key => referenceKey('objects', path);
  Pack snapshot(Pack pack) => previewSeed == null
      ? pack
      : pack.write(path, pack.read(path)..['seed'] = previewSeed);

  // A single palette covers all variants. Each voxel is three signed
  // coordinates and a palette index, in construction order.
  static const stride = 16;
  Json encode(List<Model> variants) {
    final counts = [for (final model in variants) model.voxels.length];
    final length = counts.fold<int>(0, (a, b) => a + b) * stride;
    if (length > 6 << 20) {
      throw const FormatException('Model exceeds preview size.');
    }
    final data = ByteData(length);
    final palette = <String, int>{};
    var k = 0;
    for (final model in variants) {
      for (final v in model.voxels) {
        data.setInt32(k, v.x);
        data.setInt32(k + 4, v.y);
        data.setInt32(k + 8, v.z);
        data.setUint32(
          k + 12,
          palette.putIfAbsent(v.block, () => palette.length),
        );
        k += stride;
      }
    }
    return {
      'counts': counts,
      'palette': palette.keys.toList(),
      'voxels': base64Encode(data.buffer.asUint8List()),
    };
  }

  @override
  List<Model> decode(Json result) {
    final counts = List<int>.from(result['counts']);
    final palette = List<String>.from(result['palette']);
    final data = ByteData.sublistView(base64Decode(result['voxels']));
    if (counts.isEmpty ||
        counts.length > 64 ||
        counts.any((n) => n < 0) ||
        counts.fold<int>(0, (a, b) => a + b) * stride != data.lengthInBytes) {
      throw PreviewTool.mismatch;
    }
    final variants = <Model>[];
    int k = 0;
    for (final count in counts) {
      final model = Model();
      for (int i = 0; i < count; i++, k += stride) {
        final index = data.getUint32(k + 12);
        if (index >= palette.length) throw PreviewTool.mismatch;
        model.voxels.add((
          x: data.getInt32(k),
          y: data.getInt32(k + 4),
          z: data.getInt32(k + 8),
          block: palette[index],
        ));
      }
      variants.add(model);
    }
    return variants;
  }
}

class AssemblyTool extends PreviewTool<Json> {
  final int seed, layout;
  final String path;
  const AssemblyTool(this.seed, this.path, this.layout);
  @override
  Json get options => {
    'tool': 'assembly',
    'seed': seed,
    'path': path,
    'layout': layout,
  };
  @override
  Json decode(Json result) {
    if (result['replay'] is! Json ||
        result['replay']['steps'] is! List ||
        result['replay']['outcome'] is! String) {
      throw PreviewTool.mismatch;
    }
    return result;
  }
}
