import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart'
    show rootBundle, HardwareKeyboard, KeyDownEvent;
import 'package:iris_studio/surface.dart';

import 'surface.dart';

import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/samples.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/direct.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/sketch.dart';
import 'package:path_provider/path_provider.dart';

import 'engine.dart';
import 'mcp_port.dart';
import 'pairing_launch.dart';
import 'preview_share.dart';
import 'region_window.dart';
import 'river_jobs.dart';
import 'texture_setup.dart';
import 'textures.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Future<Uint8List> bytes(String file) async => Uint8List.sublistView(
    await rootBundle.load('packages/iris_studio/assets/$file'),
  );
  final noise = await bytes('noise.zip');
  final Uint8List shapes = await bytes('shapes.zip');
  final schemas = Schemas(
    await bytes('schemas.zip'),
    await bytes('registry.zip'),
  );
  final check = Platform.environment['IRIS_STUDIO_CHECK'];
  final checking = const [
    '1',
    'ui',
    'pack',
    'water',
    'window',
    'pair',
    'gallery',
    'panes',
  ].contains(check);
  final host = checking
      ? _CheckedDesktop(await Directory.systemTemp.createTemp('studio-check-'))
      : Desktop(await getApplicationSupportDirectory());
  if (checking) {
    FlutterError.onError = (details) {
      stderr.writeln(details);
      stderr.writeln(details.stack);
      exit(1);
    };
    if (check == 'panes') {
      try {
        await checkPaneWindows();
      } catch (error, stack) {
        stderr.writeln('$error\n$stack');
        exitCode = 1;
      } finally {
        await host.support.delete(recursive:true);
      }
      exit(exitCode);
    }
  }
  final DesktopTextures textures;
  if (checking) {
    // Checks share the real texture cache so they stay offline after one fetch.
    textures = await TextureSource(await getApplicationSupportDirectory()).automatic();
  } else {
    final Completer<DesktopTextures> ready = Completer<DesktopTextures>();
    String? look;
    try {
      look = await host.read('appearance');
    } on FileSystemException {
      // The editor can still start if preferences are unavailable.
    }
    runApp(TextureSetup(TextureSource(host.support), ready.complete,
        dark: look == 'Match system' ? host.systemDark : look != 'Light'));
    textures = await ready.future;
  }
  host.engine.textureArchive = textures.file;
  final Atlas atlas = Atlas(shapes, textures.images, sourceLabel: textures.label, modelFiles: textures.models);
  final slots = nativeSlots()
    ..registerLayout(paneSlot,(pane,render)=>nativePane(pane,render(pane.child)))
    ..registerLayout(editorTabSlot, (tab, render) =>
        nativeEditorTab(tab, render(tab.child)))
    ..registerLayout(previewCanvasSlot, (canvas, render) =>
        NativePreviewCanvas(canvas.label, child: render(canvas.child)))
    ..register(switchSlot, NativeSwitch.new)
    ..register(surfaceSlot, desktopSurface)
    ..register(terrainSlot, NativeTerrain.new);
  WidgetsBinding.instance.addObserver(host);
  HardwareKeyboard.instance.addHandler((event) {
    if (event is! KeyDownEvent) return false;
    if (FocusManager.instance.primaryFocus?.debugLabel=='Iris walk') return false;
    final key = event.logicalKey.keyLabel.toUpperCase();
    final context = FocusManager.instance.primaryFocus?.context;
    if (key != 'ESCAPE' &&
        key != 'ARROW UP' &&
        key != 'ARROW DOWN' &&
        (context?.widget is EditableText ||
            context?.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    return host.onKey?.call(
          key,
          keyboard.isMetaPressed || keyboard.isControlPressed,
          keyboard.isShiftPressed,
        ) ??
        false;
  });
  final capture = GlobalKey();
  final visual = check == 'ui' || check == 'pack' || check == 'gallery' || check == 'water';
  final sample = checking
      ? (Creation(Foundation.overworld)
              ..key = 'smoke'
              ..name = 'Smoke test'
              ..trees = true)
            .build()
      : null;
  final initial = check == 'pack' || check == 'window' || check == 'water'
      ? Pack.unzip(
          (await stdin.fold(
            BytesBuilder(copy: false),
            (b, data) => b..add(data),
          )).takeBytes(),
        )
      : check == 'ui'
      ? sample
      : null;
  final app = ArcaneApp(
    slots: slots,
    child: Studio(
      atlas,
      schemas,
      host,
      noise: noise,
      catalog: LandscapeCatalog(await bytes('landscapes.zip')),
      samples: TerrainSamples(await bytes('samples.zip')),
      initialPack: visual ? initial : null,
    ),
  );
  runApp(nativeMouseNavigation(
    (key) => host.onKey?.call(key, false, false),
    visual ? RepaintBoundary(key: capture, child: app) : app,
  ));
  if (checking) {
    await WidgetsBinding.instance.endOfFrame;
    try {
      if (check == 'pair') {
        final code = StudioCode.parse(
          await stdin.transform(utf8.decoder).join(),
        );
        final client = await code.exchange(host.direct);
        final copy = await client.fetch();
        final chunk = await host.generate(copy.source, 1337, 0, 0);
        stdout.writeln(
          'Paired ${client.key}, ${copy.source.files.length} files, ${chunk.height} levels',
        );
        await host.engine.close();
        await host.support.delete(recursive: true);
        exit(0);
      }
      if (check == 'window') {
        await (host as _CheckedDesktop).window(initial!);
        await host.engine.close();
        exit(0);
      }
      if (visual) {
        await (host as _CheckedDesktop).frames(
          capture,
          gallery: check == 'gallery',
          water: check == 'water',
        );
        await host._live.close();
        await host.engine.close();
        exit(0);
      }
      final chunk = await host.generate(sample!, 1337, 0, 0);
      final models = await host.models(sample, 'procedural/trees/canopy');
      stdout.writeln(
        'Iris Studio: ${atlas.blocks.length} blocks, ${schemas.types.length} schemas, ${models.length} variants, ${chunk.height} levels',
      );
      await host.engine.close();
      await host.support.delete(recursive: true);
      exit(0);
    } catch (e, stack) {
      stderr.writeln('$e\n$stack');
      await host.engine.close();
      exit(1);
    }
  }
}

class _WaterWorker implements MapWorker {
  final Engine parent;
  late final engine = Engine(parent.home, sharedInputs: parent.inputs);
  late final jobs = RiverJobs(engine);
  _WaterWorker(this.parent);

  @override
  Future<WorldMap> map(Pack pack, int seed, MapRequest request, {Report? report}) async {
    engine.reuseIdleFrom(parent, pack, seed);
    final frame = request.layer == 'RIVER'
        ? await jobs.map(pack, seed, request, report: report)
        : await engine.map(pack, seed, request, report: report);
    // Review and the world explorer can continue from the water plan.
    if (frame.complete) parent.reuseIdleFrom(engine, pack, seed);
    return frame;
  }

  @override
  void cancel() {
    jobs.cancelPreview();
    engine.cancel();
  }
}

class Desktop extends StudioHost with WidgetsBindingObserver {
  @override
  double get titleInset=>Platform.isMacOS ? 82 : 0;
  @override
  Future<WorldMap> localMap(Pack pack,int seed,MapRequest request) {
    // Exclude objects and texture bytes from the isolate message.
    final fields=Pack(pack.key,{
      for(final e in pack.files.entries)
        if(e.key.startsWith('dimensions/') || e.key.startsWith('regions/') ||
           e.key.startsWith('biomes/') || e.key.startsWith('snippet/range/')) e.key:e.value,
    });
    return Isolate.run(()=>sketch(fields,request,seed));
  }
  @override
  String? takeCheckpoint() {
    String? resume;
    assert(() {
      final file=File('${support.path}/development-restart');
      if(file.existsSync()) {
        resume=file.readAsStringSync();
        file.deleteSync();
      }
      return true;
    }());
    return resume;
  }
  @override
  PaneWindow createPaneWindow() => MacPaneWindow();
  @override
  bool get canDetachRegion => Platform.isMacOS;
  @override
  RegionWindow createRegionWindow() => MacRegionWindow();
  @override
  Future<Uint8List> sampleRegion(String name) async {
    final bytes = Uint8List.sublistView(
      await rootBundle.load('packages/iris_studio/assets/regions/$name.gz'),
    );
    return Isolate.run(() => Uint8List.fromList(gzip.decode(bytes)));
  }

  @override
  Future<Uint8List> generateRegion(Pack pack, int seed, int x, int z, {Report? report}) =>
      engine.generateRegion(pack, seed, x, z, report: report);

  final _launch = PairingLaunch();
  @override
  void watchPairing(void Function(String code)? show) =>
      unawaited(_launch.watch(show));

  @override
  bool get systemDark =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;
  @override
  void didChangePlatformBrightness() => onAppearance?.call();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      agent.stop();
      unawaited(engine.close());
      unawaited(_live.close());
    }
  }

  @override
  Future<(int, String)> direct(Uri uri, {String? body, String? bearer}) async {
    final client = HttpClient()
      ..autoUncompress = false
      ..findProxy = (_) => 'DIRECT';
    final timer = Timer(
      const Duration(seconds: 95),
      () => client.close(force: true),
    );
    try {
      final request = await client.openUrl(body == null ? 'GET' : 'POST', uri);
      request.followRedirects = false;
      if (bearer != null) {
        request.headers.set('Authorization', 'Bearer $bearer');
      }
      if (body != null) {
        final bytes = utf8.encode(body);
        request.headers.contentType = ContentType.json;
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close();
      // A proxy may drop Content-Length, so the limit applies while reading.
      final limit = directResponseLimit(uri);
      final bytes = BytesBuilder(copy: false);
      await for (final part in response) {
        bytes.add(part);
        if (bytes.length > limit) {
          throw const FormatException('Unexpected Studio response size.');
        }
      }
      return (response.statusCode, utf8.decode(bytes.takeBytes()));
    } finally {
      timer.cancel();
      client.close(force: true);
    }
  }

  final Directory support;
  Desktop(this.support);
  @override
  late final DesktopAgentPort agent = DesktopAgentPort(support, engine, terrainCaptures);
  final engine = Engine(
    Platform.environment['IRIS_STUDIO_ENGINE'] ??
        '${File(Platform.resolvedExecutable).parent.path}/${Platform.isMacOS ? '../Resources/' : ''}engine',
  );
  @override
  Future<ExportResult> prepareExport(
    Pack source,
    ExportRequest request, {
    Report? report,
  }) => engine.prepareExport(source, request, report: report);
  @override
  bool get hasEngine => engine.installed;
  @override
  RegionWorker createBiomeWorker() => GeographyWorker(engine);
  @override
  MapWorker? createMapWorker() => hasEngine ? _WaterWorker(engine) : null;
  @override
  NoiseWorker? createNoiseWorker() =>
      hasEngine ? Engine(engine.home, sharedInputs: engine.inputs) : null;
  late final _live = Engine(engine.home, sharedInputs: engine.inputs);
  late final _rivers = RiverJobs(engine);
  int _liveRevision = 0;
  @override
  void releaseInputs() => unawaited(engine.inputs.clear());
  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async {
    final revision = ++_liveRevision;
    await _rivers.transferTo(_live, pack, seed, () => revision == _liveRevision);
    if (revision != _liveRevision) throw const PreviewCancelled();
    return _live.generateRegion(pack, seed, x, z, report: report, chunks: chunks);
  }
  @override
  void cancelLiveRegion() {
    _liveRevision++;
    _live.cancel();
  }
  @override
  Future<LocalPreview> sharePreview(Pack source, void Function() refresh) =>
      LocalPreview.start(engine.home, source, refresh);
  @override
  bool get hasStudioWindow => hasEngine;
  @override
  Future<void> openStudio(Pack pack, int seed, StudioWindow options) =>
      engine.openStudio(pack, seed, options);
  @override
  void closeStudio() => unawaited(engine.closeStudio());
  @override
  Future<Json> assemble(
    Pack pack,
    int seed,
    String path,
    int layoutSeed, {
    Report? report,
  }) => engine.assemble(pack, seed, path, layoutSeed, report: report);
  @override
  Future<CaveVolume> cave(
    Pack pack,
    int seed,
    CavePosition position, {
    Report? report,
  }) => engine.cave(pack, seed, position, report: report);
  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => engine.noise(pack, seed, grid, report: report);
  @override
  Future<List<Model>> models(Pack pack, String key, {Report? report}) =>
      engine.models(pack, key, report: report);
  @override
  void cancelPreview() => _rivers.cancelPreview();
  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
  }) {
    if (request.layer == 'RIVER' || request.layer == 'BIOME' &&
        request.water && request.display == 'PICKS' && request.structure == null) {
      return _rivers.map(pack, seed, request, report: report, terrain: _live);
    }
    return engine.map(pack, seed, request, report: report);
  }
  @override
  Future<void> saveDraft(String key, Pack pack) async {
    final temp = File('${support.path}/$key.tmp');
    await temp.writeAsBytes(await Isolate.run(pack.zip), flush: true);
    await temp.rename('${support.path}/$key');
  }

  @override
  Future<Pack> loadDraft(String key) async {
    final bytes = await File('${support.path}/$key').readAsBytes();
    return Isolate.run(
      () => bytes.first == 0x50
          ? Pack.unzip(bytes)
          : Pack.fromDraft(String.fromCharCodes(bytes)),
    );
  }

  @override
  Future<Chunk> generate(Pack pack, int seed, int x, int z, {Report? report}) =>
      engine.generate(pack, seed, x, z, report: report);
  @override
  Future<Uint8List?> pick(String extension) async {
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: extension, extensions: [extension]),
      ],
    );
    return file?.readAsBytes();
  }

  @override
  Future<Pack?> open({bool folder = false}) async {
    if (!folder) {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Iris dimension',
            extensions: ['zip', 'iris'],
          ),
        ],
      );
      if (file == null) return null;
      final name = file.name;
      final bytes = await file.readAsBytes();
      return Isolate.run(() => Pack.unzip(bytes, filename: name));
    }
    final path = await getDirectoryPath();
    if (path == null) return null;
    final input = <String, Uint8List>{};
    Future<void> visit(Directory dir) async {
      await for (final item in dir.list(followLinks: false)) {
        final name = item.path
            .substring(path.length + 1)
            .replaceAll(Platform.pathSeparator, '/');
        if (name.split('/').last == '.git') continue;
        checkPath(name);
        if (item is Directory) await visit(item);
        if (item is File) {
          final data = input[name] = await item.readAsBytes();
          engine.inputs.reference(data, item.absolute.path);
        }
        if (item is Link) {
          throw FormatException('Linked files are not supported: $name');
        }
      }
    }

    await visit(Directory(path));
    return Pack.open(input);
  }

  @override
  bool get canExportFolder => true;
  @override
  Future<bool> exportFolder(Pack pack) async {
    final parent = await getDirectoryPath();
    if (parent == null) return false;
    final destination = Directory('$parent/${pack.key}');
    if (await FileSystemEntity.type(destination.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError(
        'Choose a folder without an existing ${pack.key} entry.',
      );
    }
    final stage = await Directory(parent).createTemp('.iris-export-');
    try {
      for (final entry in pack.files.entries) {
        final file = File('${stage.path}/${entry.key}');
        await file.create(recursive: true, exclusive: true);
        await file.writeAsBytes(entry.value);
      }
      await stage.rename(destination.path);
      return true;
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  @override
  Future<bool> save(String name, Uint8List data) async {
    final dest = await getSaveLocation(suggestedName: name);
    if (dest == null) return false;
    await File(dest.path).writeAsBytes(data, flush: true);
    return true;
  }

  @override
  Future<String?> read(String key) async {
    final file = File('${support.path}/$key');
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String key, String value) async {
    final temp = File('${support.path}/$key.tmp');
    await temp.writeAsString(value, flush: true);
    await temp.rename('${support.path}/$key');
  }
}

// A packaged check uses a disposable support directory, including for themes.
// Input arrives over stdin so a sandboxed check needs no file-picker grants.
class _CheckedDesktop extends Desktop {
  _CheckedDesktop(super.support);
  final ready = Completer<WorldMap>();
  final waterReady = Completer<WorldMap>();
  final waterAfterTerrain = Completer<WorldMap>();
  final regionReady = Completer<void>();
  final _tiles = <(int, int)>{};

  @override
  Future<Uint8List> liveRegion(Pack pack, int seed, int x, int z, Report report, {int chunks = 32}) async {
    final bytes = await super.liveRegion(pack, seed, x, z, report, chunks: chunks);
    if (chunks == 8 && x >= 0 && x < 32 && z >= 0 && z < 32) {
      _tiles.add((x, z));
      if (_tiles.length == 16 && !regionReady.isCompleted) regionReady.complete();
    }
    return bytes;
  }

  @override
  void mapReady(WorldMap map) {
    stdout.writeln('Map ready ${map.request.layer} (${map.shares.length} features)');
    if (!ready.isCompleted) ready.complete(map);
    if (map.request.layer != 'RIVER') return;
    final pending = regionReady.isCompleted ? waterAfterTerrain : waterReady;
    if (!pending.isCompleted) pending.complete(map);
  }

  Future<void> window(Pack project) async {
    stdout.writeln('Frames in ${support.path}');
    final selected = <String>{};
    final ready = Completer<void>();
    Uint8List? frame;
    void check() {
      if (!ready.isCompleted && selected.length >= 2 && frame != null) {
        ready.complete();
      }
    }

    final options = StudioWindow(
      x: 256,
      z: -288,
      view: Platform.environment['IRIS_STUDIO_VIEW'] ?? 'Biomes',
      dark: true,
      edit: (name) {
        if (!project.files.containsKey(name)) throw StateError('Missing $name');
        stdout.writeln('Selected $name');
        selected.add(name);
        check();
      },
      review: (_) {},
      closed: () {
        if (!ready.isCompleted) {
          ready.completeError(StateError('Window closed'));
        }
      },
      error: (message) {
        if (!ready.isCompleted) ready.completeError(StateError(message));
      },
      capture: (image) {
        frame = image;
        check();
      },
    );
    await openStudio(project, 1337, options);
    await ready.future.timeout(const Duration(minutes: 2));
    await File('${support.path}/studio.png').writeAsBytes(frame!);
    if (selected.where((s) => s.startsWith('biomes/')).isEmpty ||
        selected.where((s) => s.startsWith('regions/')).isEmpty) {
      throw StateError('Unexpected resource selection');
    }
    stdout.writeln('Iris Studio window and resource selection passed');
  }

  Future<void> frames(GlobalKey capture, {required bool gallery, required bool water}) async {
    Future<void> saveFrame(String name) async {
      await Future<void>.delayed(const Duration(milliseconds: 420));
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ImageByteFormat.png);
      image.dispose();
      await File('${support.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      stdout.writeln('Captured $name');
    }

    stdout.writeln('Frames in ${support.path}');
    if (gallery) return saveFrame('gallery');
    final map = await ready.future.timeout(const Duration(minutes: 6));
    if (map.subjects.isEmpty) throw StateError('No biome labels');
    if (water) {
      onKey!('4', false, false);
      final rivers = await waterReady.future.timeout(const Duration(minutes: 5));
      if (rivers.shares.isEmpty || rivers.regionAt(null) != (0, 0)) {
        throw StateError('Expected a wet starting region');
      }
      await saveFrame('rivers');
      onKey!('5', false, false);
      await regionReady.future.timeout(const Duration(minutes: 5));
      await saveFrame('world');
      onKey!('4', false, false);
      final refreshed = await waterAfterTerrain.future.timeout(const Duration(minutes: 2));
      if (!refreshed.request.matches(rivers.request)) {
        throw StateError('Lost the starting region on return to Rivers');
      }
      for (int i = 0; i < rivers.labels.lengthInBytes; i += 2) {
        final id = rivers.labels.getInt16(i);
        if (id >= 0 && refreshed.labels.getInt16(i) != id) {
          throw StateError('Lost a planned feature on return to Rivers');
        }
      }
      await saveFrame('rivers-return');
      stdout.writeln('Captured ${rivers.shares.length} water features and ${_tiles.length} region tiles');
      return;
    }
    await saveFrame('biomes');
    onKey!('E', true, false);
    await saveFrame('settings');
    onKey!('S', true, false);
    await saveFrame('export');
    onKey!('/', false, false);
    await saveFrame('shortcuts');
    onKey!('ESCAPE', false, false);
    onKey!('F5', false, false);
    await saveFrame('references');
    for (final view in const {
      '9': 'geography',
      'U': 'blocks-and-mods',
      'E': 'entities-and-loot',
      'P': 'palette',
      'O': 'object',
      'D': 'designer',
      'F2': 'comparison',
      'N': 'noise',
      'I': 'images',
      'F1': 'cave',
      'H': 'hydrology',
      'J': 'jigsaw',
      'F4': 'connections',
    }.entries) {
      onKey!(view.key, false, false);
      await saveFrame(view.value);
    }
  }
}
