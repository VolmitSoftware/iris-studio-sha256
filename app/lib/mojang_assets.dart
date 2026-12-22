import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'entity_textures.dart';

/// HTTP access to Mojang. [start] and [end] are an inclusive byte range;
/// without them the whole resource is returned.
abstract interface class RangeReader {
  Future<Uint8List> get(Uri url, {int? start, int? end});
}

/// Persistent cache for one Minecraft version.
abstract interface class AssetStore {
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List value);
}

class _Entry {
  final String name;
  final int method;
  final int crc;
  final int compressed;
  final int size;
  final int offset;
  final int end;
  const _Entry(this.name, this.method, this.crc, this.compressed, this.size, this.offset, this.end);
}

/// Reads single files out of Mojang's official client jar with range
/// requests, so only the requested media is downloaded and cached.
class MojangAssets {
  static const String studioVersion = '26.4.1';
  static const String blocks = 'assets/minecraft/textures/block/';
  static final Uri _manifest = Uri.https('piston-meta.mojang.com', '/mc/game/version_manifest_v2.json');
  static const int _tail = 65536;
  static const int _gap = 65536;
  static const int _span = 8 * 1024 * 1024;

  final String version;
  final Uri _url;
  final RangeReader _http;
  final AssetStore _store;
  final Map<String, _Entry> _entries;

  MojangAssets._(this.version, this._url, this._http, this._store, this._entries);

  static Future<MojangAssets> open(String version, RangeReader http, AssetStore store) async {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$').hasMatch(version)) {
      throw FormatException('Invalid Minecraft version $version');
    }
    final Uint8List? cachedClient = await store.read('client.json');
    final Map<String, dynamic> client;
    if (cachedClient != null) {
      client = jsonDecode(utf8.decode(cachedClient)) as Map<String, dynamic>;
    } else {
      client = await _resolve(version, http);
      await store.write('client.json', utf8.encode(jsonEncode(client)));
    }
    final Uri url = _mojang(client['url'] as String);
    final int size = client['size'] as int;
    Uint8List? directory = await store.read('directory.bin');
    if (directory == null || directory.length < 16 || _get64(directory, 0) != size) {
      directory = await _directory(url, size, http);
      await store.write('directory.bin', directory);
    }
    return MojangAssets._(version, url, http, store, _parse(directory));
  }

  /// Every file in the jar whose name starts with [prefix], sorted.
  List<String> names(String prefix) => <String>[
    for (final String name in _entries.keys)
      if (name.startsWith(prefix) && !name.endsWith('/')) name,
  ]..sort();

  /// Every vanilla block texture PNG.
  Future<Map<String, Uint8List>> blockTextures() =>
      fetch(names(blocks).where((String name) => name.endsWith('.png') && !name.substring(blocks.length).contains('/')));

  Future<Map<String, Uint8List>> previewTextures() async {
    final blocks = await blockTextures();
    blocks.addAll(await fetch(entityFiles.where(_entries.containsKey), optional: true));
    return blocks;
  }

  Future<Map<String, Uint8List>> entityTextures() =>
      fetch(entityFiles.where(_entries.containsKey));

  static const modelCache = 'block-models.zlib';

  static Uint8List encodeModels(Map<String, String> models) =>
      ZLibEncoder().encodeBytes(utf8.encode(jsonEncode(models)));

  static Map<String, String> decodeModels(Uint8List bytes) {
    final data = const ZLibDecoder().decodeBytes(bytes,
        verify: true, maxOutputSize: 24 * 1024 * 1024);
    return (jsonDecode(utf8.decode(data)) as Map).cast<String, String>();
  }

  /// Keep the many small JSON definitions in one private cache entry.
  /// Individual states, parents and texture aliases are resolved on demand.
  Future<Map<String, String>> blockModels() async {
    final wanted = _entries.values.where((e) =>
        (e.name.startsWith('assets/minecraft/blockstates/') ||
         e.name.startsWith('assets/minecraft/models/block/')) &&
        e.name.endsWith('.json')).toList();
    if (wanted.isEmpty) return const {};
    final cached = await _store.read(modelCache);
    if (cached != null) {
      try {
        final models = decodeModels(cached);
        if (models.length == wanted.length && wanted.every((e) {
          final value = models[e.name];
          if (value == null) return false;
          final bytes = utf8.encode(value);
          return bytes.length == e.size && getCrc32(bytes) == e.crc;
        })) {
          return models;
        }
      } catch (_) {
        // A broken entry can be rebuilt without touching the texture cache.
      }
    }
    final files = await _download(wanted, persist: false);
    final models = files.map((name, bytes) => MapEntry(name, utf8.decode(bytes)));
    await _store.write(modelCache, encodeModels(models));
    return models;
  }

  /// Old texture caches and offline sessions can still use the bundled shapes.
  Future<Map<String, String>> previewModels() async {
    try {
      return await blockModels();
    } on Exception {
      return const {};
    }
  }

  /// The named files, from the cache when intact and otherwise from Mojang.
  Future<Map<String, Uint8List>> fetch(Iterable<String> names, {bool optional = false}) async {
    final List<String> wanted = names.toList();
    final Map<String, Uint8List> found = <String, Uint8List>{};
    final List<_Entry> missing = <_Entry>[];
    for (final String name in wanted) {
      final _Entry? entry = _entries[name];
      if (entry == null) throw FormatException('Not in the Minecraft client: $name');
      final Uint8List? cached = await _store.read('files/$name');
      if (cached != null && cached.length == entry.size && getCrc32(cached) == entry.crc) {
        found[name] = cached;
      } else {
        missing.add(entry);
      }
    }
    try {
      found.addAll(await _download(missing, persist: true));
    } on Exception {
      // An old cache may lack a newly supported entity. Keep every sheet
      // that already passed size and CRC verification while offline.
      if (!optional) rethrow;
      return found;
    }
    return <String, Uint8List>{for (final String name in wanted) name: found[name]!};
  }

  Future<Map<String, Uint8List>> _download(List<_Entry> missing, {required bool persist}) async {
    final found = <String, Uint8List>{};
    missing.sort((_Entry a, _Entry b) => a.offset.compareTo(b.offset));
    final List<List<_Entry>> groups = <List<_Entry>>[];
    for (final _Entry entry in missing) {
      final List<_Entry>? last = groups.isEmpty ? null : groups.last;
      if (last != null && entry.offset - last.last.end <= _gap && entry.end - last.first.offset <= _span) {
        last.add(entry);
      } else {
        groups.add(<_Entry>[entry]);
      }
    }
    await Future.wait(<Future<void>>[
      for (final List<_Entry> group in groups)
        () async {
          final int start = group.first.offset;
          final Uint8List block = await _http.get(_url, start: start, end: group.last.end - 1);
          if (block.length != group.last.end - start) throw const FormatException('Short read from Mojang');
          for (final _Entry entry in group) {
            final Uint8List data = _extract(entry, block, entry.offset - start);
            if (persist) await _store.write('files/${entry.name}', data);
            found[entry.name] = data;
          }
        }(),
    ]);
    return found;
  }

  static Uint8List _extract(_Entry entry, Uint8List block, int at) {
    final ByteData header = _le(block);
    if (header.getUint32(at, Endian.little) != 0x04034b50) {
      throw FormatException('Bad local header for ${entry.name}');
    }
    final int start = at + 30 + header.getUint16(at + 26, Endian.little) + header.getUint16(at + 28, Endian.little);
    final Uint8List raw = Uint8List.sublistView(block, start, start + entry.compressed);
    final Uint8List data = switch (entry.method) {
      0 => Uint8List.fromList(raw),
      8 => Uint8List.fromList(Inflate(raw, uncompressedSize: entry.size).getBytes()),
      _ => throw FormatException('Unsupported compression for ${entry.name}'),
    };
    if (data.length != entry.size || getCrc32(data) != entry.crc) {
      throw FormatException('Checksum mismatch for ${entry.name}');
    }
    return data;
  }

  /// Cached form: jar size (8 bytes), directory offset (8 bytes), raw central directory.
  static Future<Uint8List> _directory(Uri url, int size, RangeReader http) async {
    final int tail = size < _tail ? size : _tail;
    // An open-ended range stays a CORS-safelisted request in browsers.
    final Uint8List end = await http.get(url, start: size - tail, end: size - 1);
    final ByteData buf = _le(end);
    int eocd = -1;
    for (int i = end.length - 22; i >= 0 && eocd < 0; i--) {
      if (buf.getUint32(i, Endian.little) == 0x06054b50) eocd = i;
    }
    if (eocd < 0) throw const FormatException('Not a zip archive');
    final int length = buf.getUint32(eocd + 12, Endian.little);
    final int offset = buf.getUint32(eocd + 16, Endian.little);
    if (length == 0xffffffff || offset == 0xffffffff || offset + length > size) {
      throw const FormatException('Unsupported zip layout');
    }
    final Uint8List central = await http.get(url, start: offset, end: offset + length - 1);
    if (central.length != length) throw const FormatException('Short read from Mojang');
    final Uint8List out = Uint8List(16 + length);
    _set64(out, 0, size);
    _set64(out, 8, offset);
    out.setRange(16, out.length, central);
    return out;
  }

  static Map<String, _Entry> _parse(Uint8List directory) {
    final ByteData buf = _le(directory);
    final int centralOffset = _get64(directory, 8);
    final List<(String, int, int, int, int, int)> raw = <(String, int, int, int, int, int)>[];
    int p = 16;
    while (p + 46 <= directory.length) {
      if (buf.getUint32(p, Endian.little) != 0x02014b50) throw const FormatException('Bad central directory');
      final int nameLength = buf.getUint16(p + 28, Endian.little);
      final int extra = buf.getUint16(p + 30, Endian.little);
      final int comment = buf.getUint16(p + 32, Endian.little);
      raw.add((
        utf8.decode(Uint8List.sublistView(directory, p + 46, p + 46 + nameLength)),
        buf.getUint16(p + 10, Endian.little),
        buf.getUint32(p + 16, Endian.little),
        buf.getUint32(p + 20, Endian.little),
        buf.getUint32(p + 24, Endian.little),
        buf.getUint32(p + 42, Endian.little),
      ));
      p += 46 + nameLength + extra + comment;
    }
    final List<int> offsets = <int>[for (final (String, int, int, int, int, int) r in raw) r.$6]..sort();
    int following(int offset) {
      int low = 0, high = offsets.length;
      while (low < high) {
        final int mid = (low + high) >> 1;
        if (offsets[mid] <= offset) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      return low < offsets.length ? offsets[low] : centralOffset;
    }

    return <String, _Entry>{
      for (final (String name, int method, int crc, int compressed, int size, int offset) in raw)
        name: _Entry(name, method, crc, compressed, size, offset, following(offset)),
    };
  }

  static Future<Map<String, dynamic>> _resolve(String version, RangeReader http) async {
    final Map<String, dynamic> manifest = jsonDecode(utf8.decode(await http.get(_manifest))) as Map<String, dynamic>;
    for (final dynamic item in manifest['versions'] as List<dynamic>) {
      final Map<String, dynamic> entry = item as Map<String, dynamic>;
      if (entry['id'] == version) {
        final Map<String, dynamic> meta =
            jsonDecode(utf8.decode(await http.get(_mojang(entry['url'] as String)))) as Map<String, dynamic>;
        final Map<String, dynamic> client = (meta['downloads'] as Map<String, dynamic>)['client'] as Map<String, dynamic>;
        return <String, dynamic>{'url': client['url'], 'size': client['size'], 'sha1': client['sha1']};
      }
    }
    throw FormatException('Mojang does not list Minecraft $version');
  }

  static Uri _mojang(String url) {
    final Uri uri = Uri.parse(url);
    if (uri.scheme != 'https' || !uri.host.endsWith('.mojang.com')) {
      throw FormatException('Refusing non-Mojang URL $url');
    }
    return uri;
  }

  static ByteData _le(Uint8List data) => ByteData.sublistView(data);

  // ByteData 64-bit accessors are unavailable when compiled to JavaScript.
  static int _get64(Uint8List data, int at) =>
      _le(data).getUint32(at, Endian.little) + _le(data).getUint32(at + 4, Endian.little) * 0x100000000;

  static void _set64(Uint8List data, int at, int value) {
    _le(data)
      ..setUint32(at, value % 0x100000000, Endian.little)
      ..setUint32(at + 4, value ~/ 0x100000000, Endian.little);
  }
}
