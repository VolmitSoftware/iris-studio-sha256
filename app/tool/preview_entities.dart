import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';

/// The file preview may read a verified local client or its private cache.
/// It must never download assets or write extracted files.
class _LocalReader extends IoRangeReader {
  _LocalReader(File? jar) : super(localClient: jar);

  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) {
    if (localClient == null || start == null || end == null) {
      throw const FileSystemException('Missing cached Minecraft assets');
    }
    return super.get(url, start: start, end: end);
  }
}

Future<void> main(List<String> args) async {
  const version = MojangAssets.studioVersion;
  final root = Directory(args.single);
  final cache = DirectoryStore(root, localClient: true);
  final jar = File('${root.path}/minecraft-client-$version.jar');
  try {
    final metadata = await cache.read('client.json');
    if (metadata == null || await cache.read('directory.bin') == null) return;
    final local =
        await jar.exists() &&
        await jar.length() == jsonDecode(utf8.decode(metadata))['size'];
    final assets = await MojangAssets.open(
      version,
      _LocalReader(local ? jar : null),
      cache,
    );
    final sheets = await assets.entityTextures();
    stdout.write(
      jsonEncode({
        for (final entry in sheets.entries)
          entry.key.substring('assets/minecraft/textures/'.length):
              base64Encode(entry.value),
      }),
    );
  } on Exception catch (e) {
    stderr.writeln('Using cached block textures without entity sheets ($e)');
  }
}
