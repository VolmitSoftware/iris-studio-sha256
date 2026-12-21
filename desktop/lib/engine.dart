import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';

class Engine {
  final String home;
  Engine(this.home);
  bool get installed => File('$home/runtime/bin/java').existsSync();

  Future<Chunk> generate(Pack pack, int seed, int x, int z) => _run(
    pack,
    null,
    [pack.key, '1', '1', '$x', '$z', 'false', 'false', '$seed'],
    (dump) => Chunk.read(Uint8List.fromList(gzip.decode(dump))),
  );

  Future<List<Model>> models(Pack pack, String key) =>
      _run(pack, key, [], Model.parse);

  Future<T> _run<T>(
    Pack pack,
    String? object,
    List<String> arguments,
    T Function(Uint8List) decode,
  ) async {
    final work = await Directory.systemTemp.createTemp('iris-preview-');
    try {
      final root = '${work.path}/input';
      for (final entry in pack.files.entries) {
        final file = File('$root/${entry.key}');
        await file.create(recursive: true, exclusive: true);
        await file.writeAsBytes(entry.value);
      }
      final dump = File('${work.path}/chunk.gz');
      final result = await Process.run('$home/runtime/bin/java', [
        '--add-modules',
        'jdk.incubator.vector',
        '-Djava.awt.headless=true',
        if (Platform.isMacOS && Directory('$home/native').existsSync()) ...[
          '-Djava.library.path=$home/native',
          '-Dvolmlib.native.library=$home/native/libvolmlib_noise.dylib',
        ],
        '-Djava.io.tmpdir=${work.path}',
        '-Diris.probe.dumpFile=${dump.path}',
        '-cp',
        '$home/lib/*',
        if (object == null) ...[
          'art.arcane.iris.probe.GenerationProbe',
          root,
          ...arguments,
        ] else ...[
          'StudioObjects',
          root,
          object,
          dump.path,
        ],
      ], workingDirectory: work.path);
      if (result.exitCode != 0 || !dump.existsSync()) {
        final lines = '${result.stdout}\n${result.stderr}'.split('\n');
        final diagnostic = lines
            .where((s) => RegExp('pack error|FAIL|Exception|Error').hasMatch(s))
            .take(6)
            .join('\n');
        throw StateError(
          diagnostic.isEmpty ? lines.take(6).join('\n') : diagnostic,
        );
      }
      return decode(await dump.readAsBytes());
    } finally {
      await work.delete(recursive: true);
    }
  }
}
