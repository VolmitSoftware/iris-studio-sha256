import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/resources.dart';
import 'preview_inputs.dart';

/// A world JVM owns a single immutable snapshot. Independent fields use a
/// separate JVM that releases its inputs between requests.
class Engine implements StandaloneNoiseWorker, MapWorker {
  final String home;
  final PreviewInputs? _shared;
  late final inputs = _shared ?? PreviewInputs();
  Engine(this.home, {PreviewInputs? sharedInputs}) : _shared = sharedInputs;
  File? textureArchive;
  bool get installed => File(_javaPath(home)).existsSync();
  _Session? _session;
  _Session? _window;
  int _windowId = 0;

  Future<void> closeStudio() async {
    _windowId++;
    final session = _window;
    _window = null;
    if (session != null) {
      session.cancel();
      await session.finished;
    }
  }

  Future<void> openStudio(Pack pack, int seed, StudioWindow options) async {
    final last = closeStudio();
    final id = _windowId;
    await last;
    final dir = await Directory.systemTemp.createTemp('iris-window-');
    if (id != _windowId) {
      await dir.delete();
      throw const PreviewCancelled();
    }
    final window = _window = _Session(
      home,
      dir,
      pack,
      seed,
      window: options,
      inputs: inputs,
      textureArchive: textureArchive,
    );
    try {
      await window.openWindow().timeout(const Duration(minutes: 5));
    } catch (_) {
      if (id == _windowId) await closeStudio();
      rethrow;
    }
    unawaited(
      window.finished.then((_) {
        if (id != _windowId) return;
        _window = null;
        options.closed();
      }),
    );
  }

  /// Move a completed plan between views without ever sharing an active
  /// command stream. Both views must belong to the same desktop workspace.
  bool reuseIdleFrom(Engine source, Pack pack, int seed, {bool preferSource = false}) {
    final session = source._session;
    if (session == null || session.field != null || _running || source._running ||
        identical(source, this) || home != source.home ||
        !identical(inputs, source.inputs) ||
        !identical(session.pack, pack) || session.seed != seed ||
        source._idle?.isActive != true ||
        !preferSource && identical(_session?.pack, pack) && _session?.seed == seed) {
      return false;
    }
    cancel();
    source._idle?.cancel();
    source._session = null;
    _session = session;
    session.status = null;
    _idle = Timer(const Duration(minutes: 3), cancel);
    return true;
  }

  int _generation = 0;
  bool _running = false;
  Timer? _idle;

  @override
  void cancel() {
    _generation++;
    _idle?.cancel();
    _running = false;
    final session = _session;
    _session = null;
    session?.cancel();
  }

  Future<void> close() async {
    await Future.wait([closeStudio(), _closePreview()]);
    if (_shared == null) await inputs.clear();
  }

  Future<void> _closePreview() async {
    final session = _session;
    cancel();
    await session?.finished;
  }

  Future<Chunk> generate(Pack pack, int seed, int x, int z, {Report? report}) =>
      _request(pack, seed, 'chunk $x $z', report, (dir, bytes) async {
        final chunk = Chunk.read(Uint8List.fromList(gzip.decode(bytes)));
        if (chunk.x != x || chunk.z != z) {
          throw const FormatException('Iris returned a different chunk');
        }
        return chunk;
      });

  Future<Uint8List> generateRegion(Pack pack, int seed, int x, int z, {Report? report, int chunks = 32}) =>
      _request(pack, seed, 'region $x $z $chunks', report, (_, bytes) async => bytes);

  @override
  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
    bool progressive = false,
  }) {
    String encode(String? s) =>
        s == null ? '-' : base64Url.encode(utf8.encode(s));
    final line = [
      'map',
      request.x,
      request.z,
      request.layer,
      request.scale,
      request.size,
      request.shading,
      request.borders,
      request.water,
      request.display,
      encode(request.region),
      encode(request.highlight),
      request.visibleWidth,
      request.visibleHeight,
      if (request.structure != null || progressive) encode(request.structure),
      if (progressive) 'progressive',
    ].join(' ');
    if (line.contains(RegExp(r'[\r\n]'))) {
      throw const FormatException('Invalid map layer');
    }
    return _request(pack, seed, line, report, (dir, bytes) async {
      final data = await File('$dir/labels.bin').readAsBytes();
      if (data.length != 2 * request.size * request.size) {
        throw const FormatException('Incomplete map');
      }
      final labels =
          jsonDecode(await File('$dir/labels.json').readAsString()) as List;
      final List picks = jsonDecode(
        await File('$dir/picks.json').readAsString(),
      );
      Int16List? heights;
      if (request.layer == 'HEIGHT') {
        final raw = ByteData.sublistView(await File('$dir/heights.bin').readAsBytes());
        if (raw.lengthInBytes != data.length) throw const FormatException('Incomplete elevations');
        heights = Int16List(data.length ~/ 2);
        for (int i = 0; i < heights.length; i++) {
          heights[i] = raw.getInt16(i*2);
        }
      }
      final coverage = jsonDecode(await File('$dir/coverage.json').readAsString());
      WaterMaterials? materials;
      final palette = coverage['materials'];
      if (request.layer == 'RIVER' && palette is List && palette.isNotEmpty) {
        final ids = await File('$dir/water.bin').readAsBytes();
        if (ids.length != data.length) {
          throw const FormatException('Incomplete water material grid');
        }
        materials = WaterMaterials(ByteData.sublistView(ids), palette.cast<String>());
      }
      return WorldMap(
        request,
        bytes,
        ByteData.sublistView(data),
        {
          for (final label in labels)
            label['id']: MapSubject(
              label['id'],
              label['color'],
              label["kind"] == "WATER"
                  ? 'water/${label["key"]}'
                  : '${label["kind"] == "REGION" ? "regions" : "biomes"}/${label["key"]}.json',
              label['name'] ?? label['key'],
            ),
        },
        complete: coverage['complete'] == true,
        waterMaterials: materials,
        picks: [for (final section in picks) PickSection.from(section)],
        starts: request.structure == null ? const [] :
            readStarts(request, jsonDecode(await File('$dir/starts.json').readAsString())),
        heights: heights,
      );
    });
  }

  Future<Json> assemble(
    Pack pack,
    int seed,
    String path,
    int layoutSeed, {
    Report? report,
  }) {
    final key = base64Url.encode(utf8.encode(loadKey(path)));
    return _request(
      pack,
      seed,
      'assemble 0 0 $key $layoutSeed',
      report,
      (dir, bytes) async => jsonDecode(utf8.decode(bytes)) as Json,
    );
  }

  Future<CaveVolume> cave(
    Pack pack,
    int seed,
    CavePosition position, {
    Report? report,
  }) {
    final path = position.path;
    final key = path == null
        ? '-'
        : base64Url.encode(
            utf8.encode(path.replaceFirst(RegExp(r'\.json$'), '')),
          );
    return _request(
      pack,
      seed,
      'cave ${position.x} ${position.z} ${position.y} $key ${position.offset}',
      report,
      (dir, bytes) async {
        final meta = jsonDecode(await File('$dir/cave.json').readAsString());
        return CaveVolume.decode(bytes, meta);
      },
    );
  }

  @override
  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => _noise(pack, seed, grid, report, standalone: false);

  @override
  Future<Float32List> sampleField(
    Pack dependencies,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) => _noise(dependencies, seed, grid, report, standalone: true);

  Future<Float32List> _noise(
    Pack pack, int seed, NoiseRequest grid, Report? report, {required bool standalone}
  ) {
    final key = base64Url.encode(utf8.encode(loadKey(grid.path)));
    final type = switch (grid.path.split('/').first) {
      'expressions' => 'expression',
      'image-maps' => 'image',
      _ => 'generator',
    };
    final command =
        'noise ${grid.x} ${grid.z} $key ${grid.span / grid.size} ${grid.size} $type';
    return _request(pack, seed, command, report, (_, bytes) async {
      final n = grid.size * grid.size;
      if (bytes.length != 4 * n) {
        throw const FormatException('Incomplete noise samples');
      }
      final data = ByteData.sublistView(bytes);
      final out = Float32List(n);
      for (int i = 0; i < n; i++) {
        out[i] = data.getFloat32(i * 4);
      }
      return out;
    }, standalone: standalone);
  }

  Future<List<Model>> models(Pack pack, String key, {Report? report}) =>
      _request(pack, null, key, report, (_, bytes) async => Model.parse(bytes));

  Future<ExportResult> prepareExport(
    Pack source,
    ExportRequest request, {
    Report? report,
  }) => _request(source, null, '', report, (dir, bytes) async {
    final data = jsonDecode(utf8.decode(bytes)) as Json;
    final successful = (data['errors'] as List).isEmpty;
    final product = successful && request.kind != ExportKind.validate
        ? await File('$dir/product').readAsBytes()
        : null;
    return ExportResult(data, product);
  }, export: request);

  Future<T> _request<T>(
    Pack pack,
    int? seed,
    String command,
    Report? report,
    Future<T> Function(String, Uint8List) decode, {
    ExportRequest? export,
    bool standalone = false,
  }) async {
    _idle?.cancel();
    final reuse = standalone
        ? _session?.field != null
        : _session?.field == null && _session?.pack == pack &&
            _session?.seed == seed && seed != null;
    if (_running || !reuse) {
      cancel();
    }
    _running = true;
    final operation = ++_generation;
    try {
      var session = _session;
      if (session == null) {
        final dir = await Directory.systemTemp.createTemp('iris-preview-');
        if (_generation != operation) {
          await dir.delete();
          throw const PreviewCancelled();
        }
        session = _session = _Session(home, dir, pack, seed, export: export,
            field: standalone ? FieldInputs('${dir.path}/input') : null,
            inputs: seed == null || standalone ? null : inputs);
      }
      final data = await session
          .run(standalone ? '$command $seed' : command, report,
              dependencies: standalone ? pack : null)
          .timeout(
            const Duration(minutes: 5),
            onTimeout: () => throw TimeoutException(
              'Iris took longer than five minutes. Try a smaller view or inspect the pack.',
            ),
          );
      if (_generation != operation) throw const PreviewCancelled();
      final T result;
      if (data == null) {
        final cached = session.partial;
        if (cached == null || cached.command != command || cached.frame is! T) {
          throw const FormatException('Missing partial water preview');
        }
        result = cached.frame as T;
      } else {
        report?.call(
          export == null ? 'Rendering preview' : 'Reading the export report',
        );
        result = await decode(session.dir.path, data);
        session.partial = result is WorldMap && !result.complete &&
                result.request.layer == 'RIVER'
            ? (command: command, frame: result)
            : null;
      }
      if (_generation != operation) throw const PreviewCancelled();
      if (seed == null) {
        await _closePreview();
      } else {
        _idle = Timer(const Duration(minutes: 3), cancel);
      }
      return result;
    } catch (error) {
      if (_generation != operation) throw const PreviewCancelled();
      await _closePreview();
      rethrow;
    } finally {
      if (operation == _generation) _running = false;
    }
  }
}

// javaw keeps Windows from opening a console next to the editor.
String _javaPath(String home) =>
    '$home/runtime/bin/${Platform.isWindows ? 'javaw.exe' : 'java'}';

String _classPath(String home) {
  final libraries = '$home/lib/*';
  String? bridge;
  assert(() {
    if (Platform.isMacOS) bridge = workspaceBridge(Platform.resolvedExecutable, home);
    return true;
  }());
  return bridge == null ? libraries : '$bridge:$libraries';
}

/// The checkout's bridge jar for a local macOS debug build. A Flutter hot
/// reload cannot replace the jar in the signed application.
String? workspaceBridge(String executable, String home) {
  const suffix = '/desktop/build/macos/Build/Products/Debug/';
  final offset = executable.lastIndexOf(suffix);
  if (offset < 0 || !home.startsWith(executable.substring(0, offset + suffix.length))) return null;
  final root = executable.substring(0, offset);
  final path = File('$root/build/engine-path');
  try {
    final engine = path.readAsStringSync().trim();
    final jar = File('$engine/lib/studio-objects.jar');
    return engine.startsWith('$root/build/engine.') && jar.existsSync() ? jar.path : null;
  } on FileSystemException {
    // The app sandbox can see the checkout but not read it. Every debug build
    // embeds the current bridge, so a restart picks up a rebuilt one.
    return null;
  }
}

class _Session {
  final String home;
  final Directory dir;
  Pack pack;
  final int? seed;
  final _closed = Completer<void>();
  Future<void> get finished => _closed.future;
  bool _cancelled = false, _preparing = false;
  final diagnostics = <String>[];
  Report? status;
  Process? _java;
  Completer<void>? _response;
  ({String command, WorldMap frame})? partial;
  bool _unchanged = false;
  final StudioWindow? window;
  final File? textureArchive;
  final ExportRequest? export;
  final PreviewInputs? inputs;
  final FieldInputs? field;
  final _loaded = Completer<void>();
  void _release() {
    if (!_loaded.isCompleted) _loaded.complete();
  }
  _Session(
    this.home,
    this.dir,
    this.pack,
    this.seed, {
    this.window,
    this.inputs,
    this.field,
    this.textureArchive,
    this.export,
  });

  Future<void> openWindow() async {
    final ready = _response = Completer<void>();
    await _prepare('');
    await ready.future;
    _check();
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final process = _java;
    if (window != null && process != null && !_preparing) {
      unawaited(process.stdin.close().catchError((Object _) {}));
      unawaited(
        process.exitCode.timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            process.kill(ProcessSignal.sigkill);
            return -1;
          },
        ),
      );
    } else {
      process?.kill(ProcessSignal.sigkill);
    }
    if (!_preparing) unawaited(_dispose());
  }

  Future<void> _dispose() async {
    try {
      await _java?.exitCode;
      // A cancelled JVM can leave its filesystem clone helper finishing
      // the working directory after exit. Retain the input lease until
      // the session directory has been removed.
      for (var retry = 0; await dir.exists(); retry++) {
        try {
          await dir.delete(recursive:true);
        } on FileSystemException catch (e) {
          if (retry >= 6 || ![39,66,145].contains(e.osError?.errorCode)) rethrow;
          await Future<void>.delayed(Duration(milliseconds:40 << retry));
        }
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Failed to remove temporary Iris preview: $error');
    } finally {
      _release();
      _closed.complete();
    }
  }

  void _check() {
    if (_cancelled) throw const PreviewCancelled();
  }

  Future<void> _windowEvent(String line) async {
    final callback = window!;
    try {
      if (line.startsWith('STUDIO_EDIT ')) {
        final name = utf8.decode(base64Decode(line.substring(12)));
        if (pack.files.containsKey(name) && !_cancelled) callback.edit(name);
      } else if (line == 'STUDIO_CAPTURE' && callback.capture != null) {
        final image = await File('${dir.path}/window.png').readAsBytes();
        if (!_cancelled) callback.capture!(image);
      } else if (RegExp(r'^STUDIO_REVIEW review-\d+\.zip$').hasMatch(line)) {
        final file = File('${dir.path}/${line.substring(14)}');
        final files = Pack.readArchive(await file.readAsBytes());
        await file.delete();
        for (final entry in files.entries) {
          if (!RegExp(
            r'^(?:(?:dimensions|image-maps|procedural)/.+\.json|images/.+\.png)$',
          ).hasMatch(entry.key)) {
            throw FormatException('Unsupported snapshot file ${entry.key}');
          }
          if (entry.key.endsWith('.json') &&
              jsonDecode(utf8.decode(entry.value)) is! Map) {
            throw FormatException('Invalid snapshot file ${entry.key}');
          }
        }
        if (!_cancelled) callback.review(files);
      }
    } catch (error) {
      if (!_cancelled) callback.error(error.toString());
    }
  }

  void _line(String line) {
    if (_cancelled) return;
    // StudioPreview reports this only after openWorkspace cloned its input.
    if (line == 'STUDIO_PROGRESS Loading ${pack.key} and its generators') {
      _release();
    }
    if (Platform.environment['IRIS_STUDIO_TRACE'] == '1') stderr.writeln(line);
    if (window != null &&
        line.startsWith('STUDIO_') &&
        line != 'STUDIO_READY') {
      unawaited(_windowEvent(line));
    } else if (line.startsWith('STUDIO_PROGRESS ')) {
      status?.call(line.substring(16));
    } else if (line == 'STUDIO_UNCHANGED') {
      _unchanged = true;
    } else if (line == 'STUDIO_READY') {
      _complete();
    } else if (RegExp(
          'pack error|Error|exception|failed|Caused by',
          caseSensitive: false,
        ).hasMatch(line) &&
        diagnostics.length < 12) {
      diagnostics.add(line.replaceAll(dir.path, '<preview>'));
    }
  }

  void _complete([Object? problem]) {
    final pending = _response;
    if (pending == null || pending.isCompleted) return;
    if (problem != null) {
      pending.completeError(problem);
    } else {
      pending.complete();
    }
  }

  Future<void> _monitor(Process java) async {
    Future<void> drain(Stream<List<int>> stream) => stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach(_line);
    await Future.wait([drain(java.stdout), drain(java.stderr)]);
    final code = await java.exitCode;
    if (window != null && !_cancelled) {
      final error = diagnostics.isEmpty
          ? 'Studio closed with code $code'
          : diagnostics.join('\n');
      if (_response?.isCompleted != true) {
        _complete(StateError(error));
      } else if (code != 0) {
        window!.error(error);
      }
      _cancelled = true;
      if (!_preparing) await _dispose();
      return;
    }
    if (_cancelled) {
      _complete(const PreviewCancelled());
    } else if (code != 0 || seed != null) {
      _complete(
        StateError(
          diagnostics.isEmpty
              ? 'Iris stopped with exit code $code'
              : diagnostics.join('\n'),
        ),
      );
    } else {
      _complete();
    }
  }

  Future<void> _prepare(String command) async {
    _preparing = true;
    try {
      final root = '${dir.path}/input';
      if (inputs != null) {
        await inputs!.prepare(pack, root, _loaded.future, _check, status);
      } else if (field == null) {
      var done = 0;
      final total = pack.files.length;
      // Report progress while copying. A cancellation never touches the source.
      final created = <String>{};
      for (final entry in pack.files.entries) {
        _check();
        if (done % 100 == 0) {
          status?.call('Copying $done of $total files', done / total);
        }
        final file = File('$root/${entry.key}');
        if (created.add(file.parent.path)) {
          await file.parent.create(recursive: true);
        }
        await file.writeAsBytes(entry.value);
        done++;
      }
      }
      _check();
      status?.call(
        seed == null && export == null
            ? 'Building object variants'
            : 'Starting Iris',
      );
      final java = _java = await Process.start(_javaPath(home), [
        '--add-modules',
        'jdk.incubator.vector',
        '--enable-native-access=ALL-UNNAMED',
        '-Djava.awt.headless=${window == null}',
        if (window != null && textureArchive != null)
          '-Diris.studio.textures=${textureArchive!.absolute.path}',
        if (window != null && Platform.isMacOS) '-Xdock:name=Iris Studio',
        if (Platform.isMacOS && Directory('$home/native').existsSync()) ...[
          '-Djava.library.path=$home/native',
          '-Dflatlaf.nativeLibraryPath=$home/native',
          '-Dvolmlib.native.library=$home/native/libvolmlib_noise.dylib',
        ],
        '-Duser.home=${dir.path}',
        '-Djava.io.tmpdir=${dir.path}',
        '-cp',
        _classPath(home),
        if (field != null)
          'StudioNoise'
        else if (export != null) ...[
          'StudioExport',
          pack.key,
          ...export!.arguments,
        ] else if (seed == null) ...[
          'StudioObjects',
          root,
          command,
          '${dir.path}/preview.bin',
        ] else ...[
          'art.arcane.iris.probe.StudioPreview',
          pack.key,
          '$seed',
          if (window != null) ...[
            'window',
            '${window!.x}',
            '${window!.z}',
            window!.view,
            '${window!.dark}',
            if (window!.capture != null) 'check',
          ],
        ],
      ], workingDirectory: dir.path);
      unawaited(_monitor(java).catchError((Object e) => _complete(e)));
      java.stdin.done.catchError((Object e) => _complete(e));
      if (_cancelled) java.kill(ProcessSignal.sigkill);
      _check();
    } finally {
      _preparing = false;
      if (_cancelled) unawaited(_dispose());
    }
  }

  Future<Uint8List?> run(String command, Report? report, {Pack? dependencies}) async {
    status = report;
    _unchanged = false;
    _check();
    if (dependencies != null) {
      _preparing = true;
      try {
        await field!.prepare(dependencies, report);
        pack = dependencies;
      } finally {
        _preparing = false;
        if (_cancelled) unawaited(_dispose());
      }
      _check();
    }
    if (_java == null) await _prepare(command);
    _check();
    final done = _response = Completer<void>();
    if (seed != null) {
      _java!.stdin.writeln(command);
    }
    await done.future;
    _check();
    status = null;
    if (_unchanged && partial != null) return null;
    return File('${dir.path}/preview.bin').readAsBytes();
  }
}
