import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/agent_port.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/image_map.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/water_map.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/preview_map.dart';
import 'package:iris_studio/preview_tools.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resource_render.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

import 'engine.dart';

part 'mcp_edit.dart';

typedef ViewCapture = ({String name, Future<Uint8List> Function() png});

/// One grant, one independent engine and one cached region. Never borrow or
/// cancel the interactive editor's engine when rendering for a client.
class McpWorkspace {
  final AgentDraft draft;
  final Engine engine;
  final List<ViewCapture> Function() views;
  final _session = math.Random.secure().nextInt(1 << 32).toRadixString(16);
  final _versions = Expando<String>();
  int _counter = 0;
  String revision(Pack p) => _versions[p] ??= '$_session-${++_counter}';
  McpWorkspace(this.draft, this.engine, this.views);
  late final inspector = PackInspector(draft.schemas);
  late final types = {
    ...draft.schemas.types,
    ...draft.schemas.snippets.keys,
    'objects',
    'images',
  };
  (Pack, Pack)? _undo;
  (Pack, Pack)? _redo;
  Object? _regionKey;
  RegionVolume? _region;
  Object? _modelsKey;
  List<Model>? _models;

  bool allowed(String file) {
    final type = Schemas.forPath(file);
    return types.contains(type) &&
        file.startsWith('$type/') &&
        file.endsWith('.${extensionFor(type)}') &&
        !file.split('/').any((s) => s.startsWith('.') || s.isEmpty);
  }

  Future<Json> call(String name, Json args) async {
    final pack = draft.current(), index = draft.index();
    final path = args['path'] as String?;
    final rev = revision(pack);
    if (args['revision'] != null && args['revision'] != rev) {
      throw const FormatException('Stale revision. Read the project again.');
    }
    if (path != null && (!allowed(path) || !pack.files.containsKey(path))) {
      throw const FormatException('Resource not found in this draft.');
    }
    Json result(Json data) => {'revision': rev, ...data};
    Json picture(Uint8List bytes, Json metadata) => result({
      ...metadata,
      'png': base64Encode(bytes),
      'superseded': draft.current() != pack,
    });
    int integer(String key, int fallback, int lo, int hi) {
      final v = args[key] ?? fallback;
      if (v is! int || v < lo || v > hi) {
        throw FormatException('Invalid $key ($lo to $hi).');
      }
      return v;
    }

    final selection = draft.selection();
    final seed = integer(
      'seed',
      selection['seed'] ?? 1337,
      -9007199254740991,
      9007199254740991,
    );
    final offset = integer('offset', 0, 0, 100000000);
    final limit = integer('limit', 100, 1, 500);
    Json page(Iterable<dynamic> values) {
      final rows = values.skip(offset).take(limit + 1).toList();
      return result({
        'items': rows.take(limit).toList(),
        if (rows.length > limit) 'next': offset + limit,
      });
    }

    final query = (args['query'] as String? ?? '').toLowerCase();
    switch (name) {
      case 'iris_project':
        return result({
          'project': pack.key,
          'dimension': pack.dimension,
          'editing': draft.edit != null,
          'engine': engine.installed,
          'selection': draft.selection(),
          'types': {
            for (final type in types) type: index.byType[type]?.length ?? 0,
          },
          'errors': index.exportErrors.length,
          'warnings': index.warnings.length,
          'viewports': views().map((v) => v.name).toList(),
          'canUndo': _undo?.$2 == pack,
          'canRedo': _redo?.$1 == pack,
        });
      case 'iris_catalog':
        final registry = draft.schemas.registry;
        if (args['block'] case final String block) {
          final states = draft.schemas.states(block, draft.atlas);
          return result({
            'block': block,
            'states': {for (final e in states.entries) e.key: e.value.toList()},
          });
        }
        final entries = switch (args['catalog'] ?? 'blocks') {
          'blocks' => draft.atlas.blocks,
          'registries' => registry.keys.where((k) => registry[k] is List),
          'types' => types,
          final key when registry[key] is List =>
            (registry[key] as List).cast<String>(),
          _ => throw const FormatException(
            'Unknown registry. List registries first.',
          ),
        };
        return page(entries.where((e) => e.toLowerCase().contains(query)));
      case 'iris_list':
        return page(
          index.visibleFiles.where(
            (f) =>
                allowed(f) &&
                (args['type'] == null || Schemas.forPath(f) == args['type']) &&
                f.toLowerCase().contains(query),
          ),
        );
      case 'iris_search':
        return page(
          index.visibleFiles.where(
            (f) =>
                allowed(f) &&
                f.endsWith('.json') &&
                utf8
                    .decode(pack.files[f]!, allowMalformed: true)
                    .toLowerCase()
                    .contains(query),
          ),
        );
      case 'iris_read':
        if (path == null) throw const FormatException('Choose a path.');
        final bytes = pack.files[path]!;
        if (args['binary'] == true) {
          return result({'base64': base64Encode(bytes)});
        }
        if (path.endsWith('.png')) return picture(bytes, {'path': path});
        if (path.endsWith('.iob')) {
          final object = FixedObject.read(bytes);
          return {
            ...page(object.model.voxels.map((v) => [v.x, v.y, v.z, v.block])),
            'size': [object.width, object.height, object.depth],
            'tiles': object.tiles,
            'blocks': object.model.voxels.length,
            'materials': object.model.materials,
          };
        }
        final doc = pack.read(path);
        return result({
          'path': path,
          'value': _walk(doc, _pointer(args['pointer'] ?? '')).value,
        });
      case 'iris_schema':
        final type = path == null
            ? args['type'] as String?
            : Schemas.forPath(path);
        if (type == null || !types.contains(type)) {
          throw const FormatException('Choose a resource type or file.');
        }
        final schema = draft.schemas;
        if (extensionFor(type) != 'json') {
          return result({
            'type': type,
            'extension': extensionFor(type),
            'write': type == 'objects'
                ? 'IOB base64 or {size:[width,height,depth],voxels:[[x,y,z,block],...]} with signed, centered block coordinates.'
                : 'PNG base64. Grayscale 8/16-bit or RGB/RGBA 8-bit.',
          });
        }
        dynamic value = path == null ? null : pack.read(path);
        Json node = schema.root(type);
        for (final field in _pointer(args['pointer'] ?? '')) {
          final parent = schema.resolve(type, node, value);
          if (parent['type'] == 'array' || value is List) {
            final i = int.tryParse(field);
            if (field != '-' && (i == null || i < 0)) {
              throw const FormatException('Choose an array index or -.');
            }
            node = schema.property(parent, i ?? 0);
            value = value is List && i != null && i < value.length
                ? value[i]
                : null;
          } else {
            node = schema.property(parent, field);
            value = value is Json ? value[field] : null;
          }
          if (node.isEmpty) throw FormatException('No schema for $field.');
        }
        final resolved = schema.resolve(type, node, value);
        return result({
          'type': type,
          'schema': {
            for (final e in resolved.entries)
              if (!['definitions', 'properties'].contains(e.key))
                e.key: e.value,
          },
          'properties': resolved['properties'] ?? {},
          'initial': schema.initial(
            type,
            node,
            reference: (target) {
              final file = index.byType[target]?.firstOrNull;
              return file == null ? null : referenceKey(target, file);
            },
          ),
          'alternatives': [
            for (final option in schema.choices(type, node))
              option['x-label'] ?? option['type'],
          ],
        });
      case 'iris_references':
        if (path == null) throw const FormatException('Choose a path.');
        return page([
          for (final link in [...?index.uses[path], ...?index.usedBy[path]])
            {
              'from': link.from,
              'to': link.to,
              'pointer': _encodePointer(link.trail),
              'exists': pack.files.containsKey(link.to),
            },
        ]);
      case 'iris_validate':
        return page(
          _diagnostics(index).where((d) => path == null || d['path'] == path),
        );
      case 'iris_open':
        if (draft.edit == null) {
          throw const FormatException('Navigation requires Edit draft access.');
        }
        draft.reveal(path ?? '', args['view'] ?? 'Settings');
        return result(draft.selection());
      case 'iris_views':
        return result({
          'views': draft.selection()['views'],
          'viewports': views().map((v) => v.name).toList(),
        });
      case 'iris_viewport':
        final current = views();
        if (current.isEmpty) {
          throw const FormatException('Open a preview first.');
        }
        final view = current[integer('index', 0, 0, current.length - 1)];
        return picture(await view.png(), {'view': view.name});
      case 'iris_map':
        final layer = args['layer'] ?? 'BIOME';
        if (!mapLayers.containsValue(layer)) {
          throw const FormatException('Unknown layer.');
        }
        final rivers = layer == 'RIVER';
        int center(String axis) =>
            rivers ? ((selection['region$axis'] as int? ?? 0) * 512 + 256) : 0;
        final request = MapRequest(
          layer,
          x: integer('x', center('X'), -30000000, 30000000),
          z: integer('z', center('Z'), -30000000, 30000000),
          scale: integer(
            'scale',
            rivers ? 1 : 4,
            1,
            rivers ? 16 : 1024,
          ).toDouble(),
          size: 512,
        );
        final map = await followWater(
          sample: () => engine.map(pack, seed, request),
          active: () => true,
          partial: (_) {},
          progressive: false,
        );
        final byBlock = showSurfaceMaterials(map, args['surfaceMaterials']);
        final image = byBlock ? waterMaterialImage(map, draft.atlas) : map.image;
        return picture(image, {
          if (rivers) ...{
            'surfaceMaterials': byBlock,
            'materialSamples': map.visible.materials,
          },
          'seed': seed,
          'layer': layer,
          'center': [request.x, request.z],
          'scale': request.scale,
          'complete': map.complete,
          'source': 'Iris',
          'shares': [
            for (final s in map.shares.take(40))
              {'path': s.subject.path, 'fraction': s.fraction},
          ],
        });
      case 'iris_render':
      case 'iris_region':
        RegionVolume? area;
        Model? model;
        final meta = <String, dynamic>{'path': path, 'seed': seed};
        final variant = integer('variant', 0, 0, 63);
        final exact = args['engine'] ?? engine.installed;
        final kind = path == null ? '' : Schemas.forPath(path);
        final field = (
          x: integer('x', 0, -30000000, 30000000),
          z: integer('z', 0, -30000000, 30000000),
          span: integer('span', 512, 4, 65536).toDouble(),
        );
        if (name == 'iris_region') {
          final x = integer('x', selection['regionX'] ?? 0, -58594, 58593),
              z = integer('z', selection['regionZ'] ?? 0, -58594, 58593);
          final key = (pack, seed, x, z, path);
          if (key != _regionKey) {
            final source = path == null ? pack : terrainSource(pack, path);
            final raw = await engine.generateRegion(
              source,
              seed,
              x * 32,
              z * 32,
            );
            _region = RegionVolume.read(raw);
            _regionKey = key;
          }
          area = args['caves'] == true ? _region!.cavities : _region!;
          meta.addAll({
            'source': 'Iris',
            'region': [x, z],
            'blocksAcross': area.width,
          });
        } else if (path == null) {
          throw const FormatException('Choose a resource path.');
        } else if (exact && kind == 'caves') {
          final cube = await engine.cave(
            pack,
            seed,
            CavePosition(
              path,
              x: field.x,
              y: integer('y', 0, -30000000, 30000000),
              z: field.z,
            ),
          );
          area = cube.openings(
            args['alternate'] == true ? 'Biome' : 'Geometry',
          );
          meta.addAll({
            'source': 'Iris',
            'origin': [cube.x, cube.y, cube.z],
          });
        } else if (exact && kind == 'structures') {
          final layout = integer(
            'layout',
            seed,
            -9007199254740991,
            9007199254740991,
          );
          final replay = JigReplay.read(
            await engine.assemble(pack, seed, path, layout),
          );
          meta.addAll({
            'source': 'Iris',
            'layout': layout,
            'placed': replay.placed.length,
            'diagnostics': replay.diagnostics,
            'outcome': replay.outcome,
          });
          if (replay.placed.isEmpty) {
            throw FormatException('No placements. ${replay.outcome}');
          }
          final last = replay.steps.length - 1;
          if (args['alternate'] == true) {
            return picture(replay.draw(last), meta);
          }
          model = replay.model(pack, last);
        } else if (exact &&
            const ['expressions', 'image-maps', 'generators'].contains(kind)) {
          final request = NoiseRequest(
            path,
            x: field.x,
            z: field.z,
            span: field.span,
            size: 480,
          );
          final inputs = NoiseInputs(index, path).standalone;
          final grid = NoiseGrid(
            inputs == null
                ? await engine.noise(pack, seed, request)
                : await engine.sampleField(inputs, seed, request),
            request.size,
          );
          if (grid.invalid == grid.data.length) {
            throw const FormatException('No finite samples.');
          }
          return picture(
            grid.image(
              relief: args['alternate'] != true,
              colours: grid.min < 0
                  ? NoiseColours.signed
                  : NoiseColours.terrain,
            ),
            {
              ...meta,
              'source': 'Iris',
              'min': grid.min,
              'max': grid.max,
              'invalid': grid.invalid,
              'histogram': grid.histogram,
              'span': field.span,
              'x': field.x,
              'z': field.z,
            },
          );
        } else if (exact && path.startsWith('procedural/')) {
          final request = ModelTool(path, args['seed']);
          final key = (pack, path, request.previewSeed);
          if (_modelsKey != key) {
            _models = await engine.models(request.snapshot(pack), request.key);
            _modelsKey = key;
          }
          if (variant >= _models!.length) {
            throw FormatException(
              'Choose variant 0 to ${_models!.length - 1}.',
            );
          }
          model = _models![variant];
          meta.addAll({
            'source': 'Iris',
            'variants': _models!.length,
            'variant': variant,
            'seed': request.previewSeed ?? pack.read(path)['seed'],
          });
        } else {
          final preview = ResourceRenderer(
            pack,
            draft.atlas,
            draft.noise,
            seed,
            area: field,
            interactiveObjects: true,
            alternate: args['alternate'] == true,
          ).render(path);
          meta.addAll({'source': preview.title, 'caption': preview.caption});
          model = preview.object;
          area = preview.volume;
          if (model == null && area == null) return picture(preview.png, meta);
        }
        if (model != null) {
          final size = model.size;
          meta.addAll({
            'blocks': model.voxels.length,
            'materials': model.materials,
            'size': [size.width, size.height, size.depth],
          });
          area = RegionVolume.model(model);
        }
        final volume = area!;
        final renderer = volume.renderer(draft.atlas);
        final axis = args['axis'] as String? ?? 'Y';
        final selected = volume.limits.parse(args['bounds']);
        final range = selected.along(axis);
        final cut = args['cut'] == null
            ? null
            : integer('cut', 0, range.$1, range.$2);
        final section = args['section'] == true;
        final plane =
            cut ??
            (axis == 'Y'
                ? volume.busiestLayer.clamp(range.$1, range.$2)
                : (range.$1 + range.$2) ~/ 2);
        final bounds = section
            ? selected.withRange(axis, (plane, plane))
            : selected.withCut(axis, cut);
        final camera = RegionOrbit(renderer)
          ..bounds = bounds
          ..pivot = (args['fit'] ?? bounds != volume.limits) ? bounds : null
          ..pitch = integer('pitch', 33, -89, 89) * math.pi / 180
          ..yaw = integer('yaw', 45, -360, 360) * math.pi / 180
          ..highlight = args['highlight'];
        if (section &&
            volume.width * (axis == 'Y' ? volume.width : volume.height) >
                9000000) {
          throw const FormatException('Section too large. Use a 3D cut.');
        }
        if (args['walk'] == true) {
          if (section || volume.diagnosticColors != null) {
            throw const FormatException('Walk needs solid terrain.');
          }
          final player = RegionWalk(camera);
          OrbitAnchor? hit;
          if (args['start'] != null) {
            if (args['start'] case [final int x, final int y, final int z]
                when bounds.x.contains(x) &&
                    bounds.y.contains(y) &&
                    bounds.z.contains(z)) {
              hit = (
                x: x - volume.startX + .5,
                y: y - volume.floor + 1.0,
                z: z - volume.startZ + .5,
                u: 0.0,
                v: 0.0,
              );
            } else {
              throw const FormatException(
                'Choose a starting block [x,y,z] inside the selection.',
              );
            }
          }
          if (!player.spawn(hit: hit)) {
            throw const FormatException('No floor near this point.');
          }
          player
            ..fov = integer('fov', 75, 40, 115).toDouble()
            ..yaw = integer('yaw', 0, -360, 360) * math.pi / 180
            ..pitch = integer('pitch', -8, -89, 89) * math.pi / 180;
          return picture(player.render(960, 540).png(), {
            ...meta,
            'position': player.location,
            'fov': player.fov,
            'bounds': bounds.coordinates,
          });
        }
        final pixels = section
            ? renderer.section(axis, plane, bounds: bounds)
            : camera.render();
        return picture(pixels.png(), {
          ...meta,
          'limits': volume.limits.coordinates,
          'bounds': bounds.coordinates,
          'floor': volume.floor,
          'top': volume.floor + volume.height - 1,
        });
      case 'iris_edit':
      case 'iris_undo':
      case 'iris_redo':
        return _edit(name, args, pack);
      default:
        throw const FormatException('Unknown Iris tool.');
    }
  }
}
