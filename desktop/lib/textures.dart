import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';

/// Block images for the editor and [file], the archive the Java preview window reads.
class DesktopTextures {
  final File file;
  final Map<String, Uint8List> images;
  final String label;
  final Map<String, String> models;
  const DesktopTextures(this.file, this.images, this.label, [this.models = const {}]);
}

/// Vanilla block textures read from Mojang's client download one file at a
/// time and cached, with a chosen resource pack used when Mojang is unreachable.
class TextureSource {
  static const String version = MojangAssets.studioVersion;
  final Directory directory;
  final Future<Map<String, Uint8List>> Function()? vanilla;

  TextureSource(Directory support, {this.vanilla})
    : directory = Directory('${support.path}/textures/$version');

  File get blocks => File('${directory.path}/minecraft-blocks.zip');
  File get pack => File('${directory.path}/resource-pack.zip');

  Future<DesktopTextures> automatic() async {
    try {
      final assets = vanilla == null ? await openMojangAssets(directory.parent) : null;
      final files = await (assets?.previewTextures() ?? vanilla!());
      final Map<String, Uint8List> images = await Isolate.run(() => Atlas.blockImages(files));
      final archive = blocks;
      final update = await Isolate.run(() =>
          _containsImages(archive, images) ? null : _zip(images));
      if (update != null) await _write(archive, update);
      final models = await assets?.previewModels();
      return DesktopTextures(blocks, images, 'Minecraft $version', models ?? const {});
    } on Exception {
      if (!await pack.exists()) rethrow;
      return _open(pack);
    }
  }

  Future<DesktopTextures> choose(File source) async {
    if (!source.path.toLowerCase().endsWith('.zip')) {
      throw const FormatException('Select a ZIP resource pack.');
    }
    if (await source.length() > 256 * 1024 * 1024) {
      throw const FormatException('Choose a resource pack under 256 MiB.');
    }
    final Uint8List bytes = await source.readAsBytes();
    final DesktopTextures result = await _decode(pack, bytes);
    await _write(pack, bytes);
    return result;
  }

  Future<DesktopTextures> _open(File file) async => _decode(file, await file.readAsBytes());

  static Future<DesktopTextures> _decode(File file, Uint8List bytes) async {
    final Map<String, Uint8List> images = await Isolate.run(() {
      final Archive archive = ZipDecoder().decodeBytes(bytes, verify: true);
      return Atlas.blockImages(<String, Uint8List>{
        for (final ArchiveFile entry in archive)
          if (entry.isFile && entry.size <= 4 * 1024 * 1024) entry.name: entry.content,
      });
    });
    return DesktopTextures(file, images, 'Resource pack');
  }

  // Upgrade the Java preview archive in place only when the cached
  // directory lacks a verified image. Avoid unpacking the archive on boot.
  static bool _containsImages(File archive, Map<String, Uint8List> images) {
    if (!archive.existsSync()) return false;
    final input = InputFileStream(archive.path);
    try {
      final pending = images.keys.toSet();
      for (final entry in ZipDirectory().headers(input, files: false)) {
        if (pending.contains(entry.filename) &&
            entry.crc32 == getCrc32(images[entry.filename]!)) {
          pending.remove(entry.filename);
        }
      }
      return pending.isEmpty;
    } on Exception {
      return false;
    } finally {
      input.closeSync();
    }
  }

  static Uint8List _zip(Map<String, Uint8List> images) {
    final Archive archive = Archive();
    for (final MapEntry<String, Uint8List> image in images.entries) {
      archive.add(ArchiveFile.bytes(image.key, image.value));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  Future<void> _write(File target, Uint8List bytes) async {
    await directory.create(recursive: true);
    final Directory staging = await directory.createTemp('.pending-');
    try {
      final File temp = File('${staging.path}/archive');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
