import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/resources.dart';

/// A child JVM owns a single snapshot. It can be reused for additional views
/// until an edit, seed change or cancellation invalidates that snapshot.
class Engine {
  final String home;
  Engine(this.home);
  bool get installed => File('$home/runtime/bin/java').existsSync();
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
    final window = _window = _Session(home, dir, pack, seed, window: options);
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

  int _generation = 0;
  bool _running = false;
  Timer? _idle;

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

  Future<Uint8List> generateRegion(Pack pack, int seed, int x, int z, {Report? report}) =>
      _request(pack, seed, 'region $x $z 32', report, (_, bytes) async => bytes);

  Future<WorldMap> map(
    Pack pack,
    int seed,
    MapRequest request, {
    Report? report,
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
      if (request.structure != null) encode(request.structure),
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
        complete:
            jsonDecode(
              await File('$dir/coverage.json').readAsString(),
            )['complete'] ==
            true,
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

  Future<Float32List> noise(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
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
    });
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
  }) async {
    _idle?.cancel();
    if (_running ||
        _session?.pack != pack ||
        _session?.seed != seed ||
        seed == null) {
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
        session = _session = _Session(home, dir, pack, seed, export: export);
      }
      final data = await session
          .run(command, report)
          .timeout(
            const Duration(minutes: 5),
            onTimeout: () => throw TimeoutException(
              'Iris took longer than five minutes. Try a smaller view or inspect the pack.',
            ),
          );
      if (_generation != operation) throw const PreviewCancelled();
      report?.call(
        export == null ? 'Rendering preview' : 'Reading the export report',
      );
      final result = await decode(session.dir.path, data);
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

class _Session {
  final String home;
  final Directory dir;
  final Pack pack;
  final int? seed;
  final _closed = Completer<void>();
  Future<void> get finished => _closed.future;
  bool _cancelled = false, _preparing = false;
  final diagnostics = <String>[];
  Report? status;
  Process? _java;
  Completer<void>? _response;
  final StudioWindow? window;
  final ExportRequest? export;
  _Session(
    this.home,
    this.dir,
    this.pack,
    this.seed, {
    this.window,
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
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException catch (error) {
      stderr.writeln('Failed to remove temporary Iris preview: $error');
    } finally {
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
    if (Platform.environment['IRIS_STUDIO_TRACE'] == '1') stderr.writeln(line);
    if (window != null &&
        line.startsWith('STUDIO_') &&
        line != 'STUDIO_READY') {
      unawaited(_windowEvent(line));
    } else if (line.startsWith('STUDIO_PROGRESS ')) {
      status?.call(line.substring(16));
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
      _check();
      status?.call(
        seed == null && export == null
            ? 'Building object variants'
            : 'Starting Iris',
      );
      final java = _java = await Process.start('$home/runtime/bin/java', [
        '--add-modules',
        'jdk.incubator.vector',
        '--enable-native-access=ALL-UNNAMED',
        '-Djava.awt.headless=${window == null}',
        if (window != null && Platform.isMacOS) '-Xdock:name=Iris Studio',
        if (Platform.isMacOS && Directory('$home/native').existsSync()) ...[
          '-Djava.library.path=$home/native',
          '-Dflatlaf.nativeLibraryPath=$home/native',
          '-Dvolmlib.native.library=$home/native/libvolmlib_noise.dylib',
        ],
        '-Duser.home=${dir.path}',
        '-Djava.io.tmpdir=${dir.path}',
        '-cp',
        '$home/lib/*',
        if (export != null) ...[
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

  Future<Uint8List> run(String command, Report? report) async {
    status = report;
    _check();
    if (_java == null) await _prepare(command);
    _check();
    final done = _response = Completer<void>();
    if (seed != null) {
      _java!.stdin.writeln(command);
    }
    await done.future;
    _check();
    status = null;
    return File('${dir.path}/preview.bin').readAsBytes();
  }
}
