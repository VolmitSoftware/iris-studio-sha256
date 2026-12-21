import 'dart:io';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:path_provider/path_provider.dart';

import 'engine.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Future<Uint8List> bytes(String file) async => Uint8List.sublistView(
    await rootBundle.load('packages/iris_studio/assets/$file'),
  );
  final atlas = Atlas(await bytes('VolmitAtlas.zip'));
  final schemas = Schemas(await bytes('schemas.zip'));
  final host = Desktop(await getApplicationSupportDirectory());
  final checking = Platform.environment['IRIS_STUDIO_CHECK'] == '1';
  if (checking) {
    FlutterError.onError = (details) {
      stderr.writeln(details.exceptionAsString());
      exit(1);
    };
  }
  runApp(ArcaneApp(child: Studio(atlas, schemas, host)));
  if (checking) {
    await WidgetsBinding.instance.endOfFrame;
    try {
      final sample =
          (Creation(Foundation.overworld)
                ..key = 'smoke'
                ..name = 'Smoke test'
                ..trees = true)
              .build();
      final chunk = await host.generate(sample, 1337, 0, 0);
      final models = await host.models(sample, 'procedural/trees/canopy');
      stdout.writeln(
        'Iris Studio: ${atlas.blocks.length} blocks, ${schemas.types.length} schemas, ${models.length} variants, ${chunk.height} levels',
      );
      exit(0);
    } catch (e) {
      stderr.writeln(e);
      exit(1);
    }
  }
}

class Desktop extends StudioHost {
  final Directory support;
  Desktop(this.support);
  final engine = Engine(
    Platform.environment['IRIS_STUDIO_ENGINE'] ??
        '${File(Platform.resolvedExecutable).parent.path}/${Platform.isMacOS ? '../Resources/' : ''}engine',
  );
  @override
  bool get hasEngine => engine.installed;
  @override
  Future<List<Model>> models(Pack pack, String key) => engine.models(pack, key);
  @override
  Future<Chunk> generate(Pack pack, int seed, int x, int z) =>
      engine.generate(pack, seed, x, z);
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
      final bytes = await pick('zip');
      return bytes == null ? null : Pack.unzip(bytes);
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
        if (item is Directory) await visit(item);
        if (item is File) input[name] = await item.readAsBytes();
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
