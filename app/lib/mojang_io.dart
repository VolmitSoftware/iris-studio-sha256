import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'atlas.dart';
import 'entity_textures.dart';
import 'mojang_assets.dart';

/// Range requests through dart:io.
class IoRangeReader implements RangeReader {
  final File? localClient;
  IoRangeReader({this.localClient});

  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    final local = localClient;
    if (local != null && start != null && end != null) {
      final file = await local.open();
      try {
        await file.setPosition(start);
        return await file.read(end - start + 1);
      } finally {
        await file.close();
      }
    }
    final HttpClient http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest request = await http.getUrl(url);
      request.followRedirects = false;
      if (start != null) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${end ?? ''}');
      final HttpClientResponse response = await request.close().timeout(const Duration(seconds: 30));
      final int expected = start == null ? HttpStatus.ok : HttpStatus.partialContent;
      if (response.statusCode != expected) {
        throw HttpException('Mojang returned ${response.statusCode}', uri: url);
      }
      final BytesBuilder data = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.timeout(const Duration(seconds: 30))) {
        data.add(chunk);
      }
      return data.takeBytes();
    } finally {
      http.close(force: true);
    }
  }
}

/// One folder per Minecraft version, written atomically.
class DirectoryStore implements AssetStore {
  final Directory root;
  final bool localClient;
  DirectoryStore(this.root, {this.localClient = false});

  File _file(String key) {
    final String path = '${root.absolute.path}/$key';
    if (key.split('/').any((String part) => part.isEmpty || part == '.' || part == '..')) {
      throw FormatException('Unsafe cache key $key');
    }
    return File(path);
  }

  @override
  Future<Uint8List?> read(String key) async {
    final File file = _file(key);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String key, Uint8List value) async {
    // Existing clients can supply small entity sheets directly by offset.
    if (localClient && key.startsWith('files/$entityPrefix')) return;
    final File file = _file(key);
    await file.parent.create(recursive: true);
    // Isolates share a pid and may fetch the same file at once.
    final File temp = File('${file.path}.$pid-${Random().nextInt(1 << 32)}.part');
    await temp.writeAsBytes(value, flush: true);
    await temp.rename(file.path);
  }
}

/// Opens [version] cached under `cache/<version>`.
Future<MojangAssets> openMojangAssets(Directory cache, [String version = MojangAssets.studioVersion]) async {
  final root = Directory('${cache.path}/$version');
  // Reuse a matching client from older installations. Entries still have to
  // match the size and CRC in the cached Mojang directory.
  final jar = File('${root.path}/minecraft-client-$version.jar');
  final store = DirectoryStore(root);
  final client = await jar.exists() ? await store.read('client.json') : null;
  final local = client != null && jsonDecode(utf8.decode(client))['size'] == await jar.length();
  return MojangAssets.open(version, IoRangeReader(localClient: local ? jar : null), local ? DirectoryStore(root, localClient: true) : store);
}

/// Atlas for command-line tools and tests in this repository. Mojang images
/// are cached in `<repository>/.cache/mojang`.
Future<Atlas> repositoryAtlas(String repository) async {
  final MojangAssets assets = await openMojangAssets(Directory('$repository/.cache/mojang'));
  return Atlas(
    File('$repository/app/lib/assets/shapes.zip').readAsBytesSync(),
    Atlas.blockImages(await assets.previewTextures()),
    modelFiles: await assets.previewModels(),
    sourceLabel: 'Minecraft ${assets.version}',
  );
}
