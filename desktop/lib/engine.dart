import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';

/// A child JVM owns a single snapshot. It can be reused for additional views
/// until an edit, seed change or cancellation invalidates that snapshot.
class Engine {
  final String home;
  Engine(this.home);
  bool get installed => File('$home/runtime/bin/java').existsSync();
  _Session? _session;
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
      return WorldMap(
        request,
        bytes,
        ByteData.sublistView(data),
        {
          for (final label in labels)
            label['id']: MapSubject(
              label['id'],
              label['color'],
              '${label["kind"] == "REGION" ? "regions" : "biomes"}/${label["key"]}.json',
              label['name'] ?? label['key'],
            ),
        },
        picks: [for (final section in picks) PickSection.from(section)],
      );
    });
  }

  Future<List<Model>> models(Pack pack, String key, {Report? report}) =>
      _request(pack, null, key, report, (_, bytes) async => Model.parse(bytes));

  Future<T> _request<T>(
    Pack pack,
    int? seed,
    String command,
    Report? report,
    Future<T> Function(String, Uint8List) decode,
  ) async {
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
        session = _session = _Session(home, dir, pack, seed);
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
      report?.call('Rendering preview');
      final result = await decode(session.dir.path, data);
      if (_generation != operation) throw const PreviewCancelled();
      if (seed == null) {
        await close();
      } else {
        _idle = Timer(const Duration(minutes: 3), cancel);
      }
      return result;
    } catch (error) {
      if (_generation != operation) throw const PreviewCancelled();
      await close();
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
  _Session(this.home, this.dir, this.pack, this.seed);

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _java?.kill(ProcessSignal.sigkill);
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

  void _line(String line) {
    if (_cancelled) return;
    if (line.startsWith('STUDIO_PROGRESS ')) {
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
      status?.call(seed == null ? 'Building object variants' : 'Starting Iris');
      final java = _java = await Process.start('$home/runtime/bin/java', [
        '--add-modules',
        'jdk.incubator.vector',
        '--enable-native-access=ALL-UNNAMED',
        '-Djava.awt.headless=true',
        if (Platform.isMacOS && Directory('$home/native').existsSync()) ...[
          '-Djava.library.path=$home/native',
          '-Dvolmlib.native.library=$home/native/libvolmlib_noise.dylib',
        ],
        '-Djava.io.tmpdir=${dir.path}',
        '-cp',
        '$home/lib/*',
        if (seed == null) ...[
          'StudioObjects',
          root,
          command,
          '${dir.path}/preview.bin',
        ] else ...[
          'art.arcane.iris.probe.StudioPreview',
          pack.key,
          '$seed',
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
