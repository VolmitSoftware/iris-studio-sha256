import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';

import 'lib/textures.dart';

void check(bool ok, String condition) {
  if (!ok) throw StateError(condition);
}

Future<void> reject(Future<DesktopTextures> attempt) async {
  try {
    await attempt;
  } on FormatException {
    return;
  }
  throw StateError('Invalid input was accepted');
}

Map<String, Uint8List> fixture(int red) {
  final im.Image image = im.Image(width: 16, height: 16, numChannels: 4);
  im.fill(image, color: im.ColorRgba8(red, 70, 90, 255));
  final Uint8List png = im.encodePng(image);
  return <String, Uint8List>{
    'assets/minecraft/textures/block/stone.png': png,
    'assets/minecraft/textures/block/quartz_pillar_side.png': png,
    'assets/minecraft/textures/block/../dirt.png': png,
    'assets/other/textures/block/gold.png': png,
  };
}

Uint8List zip(Map<String, Uint8List> files) {
  final Archive archive = Archive();
  files.forEach((String name, Uint8List data) => archive.add(ArchiveFile.bytes(name, data)));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Future<void> main() async {
  final Directory support = await Directory.systemTemp.createTemp('iris-texture-test-');
  try {
    final Uint8List shapes = File('../app/lib/assets/shapes.zip').readAsBytesSync();
    int calls = 0;
    final TextureSource source = TextureSource(
      support,
      vanilla: () async {
        calls++;
        return fixture(42);
      },
    );
    final DesktopTextures first = await source.automatic();
    check(first.images.length == 3, 'Unexpected paths or missing alias');
    check(first.file.path == source.blocks.path && await source.blocks.exists(), 'Preview archive missing');
    final Archive preview = ZipDecoder().decodeBytes(await source.blocks.readAsBytes());
    check(preview.length == 3, 'Preview archive contents');
    final Atlas atlas = Atlas(shapes, first.images, sourceLabel: first.label);
    check(atlas.texture('minecraft:block/stone').getPixel(0, 0).r == 42, 'Vanilla stone');
    check(calls == 1, 'Unexpected fetch count');

    const statue = 'assets/minecraft/textures/entity/copper_golem/copper_golem.png';
    final updated = TextureSource(support, vanilla: () async => {
      ...fixture(42), statue:fixture(55).values.first,
    });
    final current = await updated.automatic();
    final repaired = ZipDecoder().decodeBytes(await current.file.readAsBytes());
    check(repaired.findFile(statue) != null, 'Missing newly supported statue sheet');
    final existing = DateTime.utc(2024,1,2);
    await current.file.setLastModified(existing);
    await updated.automatic();
    check(await current.file.lastModified() == existing.toLocal(), 'Unchanged preview archive rewritten');

    final TextureSource offline = TextureSource(
      support,
      vanilla: () => throw const SocketException('Offline'),
    );
    await source.blocks.delete();
    try {
      await offline.automatic();
      throw StateError('Offline failure was hidden');
    } on SocketException {
      // The UI offers the resource pack picker after this failure.
    }
    final File pack = File('${support.path}/custom.zip');
    await pack.writeAsBytes(zip(<String, Uint8List>{}));
    await reject(offline.choose(pack));
    await reject(offline.choose(File('${support.path}/client.jar')));
    await pack.writeAsBytes(zip(fixture(130)));
    await offline.choose(pack);
    await pack.delete();
    final DesktopTextures cached = await offline.automatic();
    final Atlas custom = Atlas(shapes, cached.images, sourceLabel: cached.label);
    check(custom.texture('minecraft:block/stone').getPixel(0, 0).r == 130, 'Cached resource pack');
    stdout.writeln('Desktop texture checks passed');
  } finally {
    await support.delete(recursive: true);
  }
}
