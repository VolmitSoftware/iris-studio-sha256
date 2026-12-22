import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:test/test.dart';

const String _client = 'https://piston-data.mojang.com/v1/objects/abc/client.jar';

Uint8List _jar(Map<String, List<int>> files, {required bool stored}) {
  final Archive archive = Archive();
  for (final MapEntry<String, List<int>> file in files.entries) {
    final ArchiveFile entry = ArchiveFile.bytes(file.key, file.value);
    if (stored) entry.compression = CompressionType.none;
    archive.add(entry);
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Map<String, List<int>> _sample() => <String, List<int>>{
  'net/minecraft/Main.class': utf8.encode('code' * 5000),
  'assets/minecraft/textures/block/stone.png': utf8.encode('stone' * 40),
  'assets/minecraft/textures/block/dirt.png': utf8.encode('dirt' * 40),
  'assets/minecraft/models/block/stone.json': utf8.encode('{}'),
};

class _Mojang implements RangeReader {
  Uint8List jar;
  int reads = 0;
  int bytes = 0;
  _Mojang(this.jar);

  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    reads++;
    if (url.host == 'piston-meta.mojang.com' && url.path.endsWith('manifest_v2.json')) {
      return utf8.encode(
        jsonEncode(<String, Object>{
          'versions': <Object>[
            <String, String>{'id': '9.9', 'url': 'https://piston-meta.mojang.com/v1/9.9.json'},
          ],
        }),
      );
    }
    if (url.path == '/v1/9.9.json') {
      return utf8.encode(
        jsonEncode(<String, Object>{
          'downloads': <String, Object>{
            'client': <String, Object>{'url': _client, 'size': jar.length, 'sha1': 'x'},
          },
        }),
      );
    }
    expect(url.toString(), _client);
    final int from = start!;
    final int to = end!;
    bytes += to - from + 1;
    return Uint8List.sublistView(jar, from, to + 1);
  }
}

class _Store implements AssetStore {
  final Map<String, Uint8List> data = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String key) async => data[key];
  @override
  Future<void> write(String key, Uint8List value) async => data[key] = value;
}

void main() {
  test('optional sheets are allowlisted and repair does not invalidate block PNGs', () async {
    const sheet = 'assets/minecraft/textures/entity/chest/normal.png';
    final store = _Store();
    final reader = _Mojang(_jar({
      ..._sample(),
      sheet: utf8.encode('chest'),
      'assets/minecraft/textures/entity/unknown.png': utf8.encode('unused'),
    }, stored: true));
    final assets = await MojangAssets.open('9.9', reader, store);
    final blocks = await assets.blockTextures();
    expect(blocks, hasLength(2));
    final expected = {...blocks, sheet: utf8.encode('chest')};
    expect(await assets.previewTextures(), expected);
    final reads = reader.reads;
    expect(await assets.previewTextures(), expected);
    expect(reader.reads, reads);
    store.data['files/$sheet']![0] ^= 1;
    expect(await assets.previewTextures(), expected);
    expect(reader.reads, reads + 1);
    store.data.remove('files/$sheet');
    reader.jar.fillRange(0, reader.jar.length, 0);
    expect(await assets.previewTextures(), blocks);
  });

  test('a missing statue sheet does not evict cached entities offline', () async {
    const statue = 'assets/minecraft/textures/entity/copper_golem/copper_golem.png';
    const head = 'assets/minecraft/textures/entity/enderdragon/dragon.png';
    final store = _Store();
    final reader = _Mojang(_jar({
      ..._sample(), statue: utf8.encode('copper'), head: utf8.encode('dragon'),
    }, stored: true));
    final assets = await MojangAssets.open('9.9', reader, store);
    final initial = await assets.previewTextures();
    expect(initial.keys, containsAll([statue, head]));
    store.data.remove('files/$statue');
    reader.jar.fillRange(0, reader.jar.length, 0);
    expect(await assets.previewTextures(), {...initial}..remove(statue));
  });

  test('one verified model cache repairs damage independently of PNGs', () async {
    const state = 'assets/minecraft/blockstates/stone.json';
    const model = 'assets/minecraft/models/block/stone.json';
    final store = _Store();
    final reader = _Mojang(_jar({
      ..._sample(),
      state: utf8.encode('{"variants":{}}'),
      'assets/minecraft/models/item/stone.json': utf8.encode('{}'),
    }, stored: true));
    final assets = await MojangAssets.open('9.9', reader, store);
    final images = await assets.blockTextures();
    final expected = {state: '{"variants":{}}', model: '{}'};
    expect(await assets.blockModels(), expected);
    expect(store.data.keys.where((k) => k.endsWith('.json')), ['client.json']);
    final count = reader.reads;
    expect(await assets.blockModels(), expected);
    expect(reader.reads, count);
    store.data[MojangAssets.modelCache] = MojangAssets.encodeModels({
      ...expected, model: '[]',
    });
    expect(await assets.blockModels(), expected);
    expect(reader.reads, count + 1);
    store.data[MojangAssets.modelCache] = Uint8List(3);
    expect(await assets.blockModels(), expected);
    store.data.remove(MojangAssets.modelCache);
    reader.jar.fillRange(0, reader.jar.length, 0);
    expect(await assets.previewModels(), isEmpty);
    expect(await assets.blockTextures(), images);
  });

  for (final bool stored in <bool>[false, true]) {
    test('fetches only requested media (stored: $stored)', () async {
      final Map<String, List<int>> files = _sample();
      final _Mojang mojang = _Mojang(_jar(files, stored: stored));
      final MojangAssets assets = await MojangAssets.open('9.9', mojang, _Store());
      mojang.bytes = 0;
      final Map<String, Uint8List> got = await assets.fetch(
        assets.names('assets/minecraft/textures/'),
      );
      expect(got.keys, hasLength(2));
      expect(got['assets/minecraft/textures/block/stone.png'], files['assets/minecraft/textures/block/stone.png']);
      expect(got['assets/minecraft/textures/block/dirt.png'], files['assets/minecraft/textures/block/dirt.png']);
      expect(mojang.bytes, lessThan(files['net/minecraft/Main.class']!.length));
    });
  }

  test('a warm cache makes no requests', () async {
    final Map<String, List<int>> files = _sample();
    final _Store store = _Store();
    const String name = 'assets/minecraft/textures/block/stone.png';
    await (await MojangAssets.open('9.9', _Mojang(_jar(files, stored: false)), store)).fetch(<String>[name]);
    final _Mojang second = _Mojang(_jar(files, stored: false));
    final Map<String, Uint8List> got = await (await MojangAssets.open('9.9', second, store)).fetch(<String>[name]);
    expect(second.reads, 0);
    expect(got[name], files[name]);
  });

  test('a corrupt cached file is fetched again', () async {
    final Map<String, List<int>> files = _sample();
    final _Store store = _Store();
    const String name = 'assets/minecraft/textures/block/dirt.png';
    await (await MojangAssets.open('9.9', _Mojang(_jar(files, stored: false)), store)).fetch(<String>[name]);
    store.data['files/$name'] = Uint8List.fromList(<int>[1, 2, 3]);
    final _Mojang again = _Mojang(_jar(files, stored: false));
    final Map<String, Uint8List> got = await (await MojangAssets.open('9.9', again, store)).fetch(<String>[name]);
    expect(got[name], files[name]);
    expect(again.reads, 1);
  });

  test('changed remote bytes fail the checksum', () async {
    final Map<String, List<int>> files = _sample();
    final _Mojang mojang = _Mojang(_jar(files, stored: true));
    final MojangAssets assets = await MojangAssets.open('9.9', mojang, _Store());
    final Uint8List jar = Uint8List.fromList(mojang.jar);
    final List<int> needle = utf8.encode('stonestone');
    int at = -1;
    for (int i = 0; i <= jar.length - needle.length && at < 0; i++) {
      bool same = true;
      for (int j = 0; j < needle.length && same; j++) {
        same = jar[i + j] == needle[j];
      }
      if (same) at = i;
    }
    jar[at] ^= 1;
    mojang.jar = jar;
    await expectLater(
      assets.fetch(<String>['assets/minecraft/textures/block/stone.png']),
      throwsFormatException,
    );
  });

  test('unknown versions and entries are rejected', () async {
    final _Mojang mojang = _Mojang(_jar(_sample(), stored: false));
    await expectLater(MojangAssets.open('1.0', mojang, _Store()), throwsFormatException);
    final MojangAssets assets = await MojangAssets.open('9.9', mojang, _Store());
    await expectLater(assets.fetch(<String>['assets/minecraft/missing.png']), throwsFormatException);
  });
}
