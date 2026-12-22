import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/mojang_assets.dart';
import 'package:web/web.dart' as web;

/// Browser range requests. Mojang's CDN allows any origin, and a plain
/// `bytes=start-end` Range header needs no CORS preflight.
class FetchRangeReader implements RangeReader {
  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    final web.Headers headers = web.Headers();
    if (start != null) headers.set('Range', 'bytes=$start-${end ?? ''}');
    final web.Response response = await web.window
        .fetch(url.toString().toJS, web.RequestInit(headers: headers, redirect: 'error'))
        .toDart;
    final int expected = start == null ? 200 : 206;
    if (response.status != expected) {
      throw FormatException('Mojang returned ${response.status} for $url');
    }
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  }
}

/// Cache Storage for one Minecraft version. Pages without Cache Storage,
/// such as local file previews, fetch again on each load.
class BrowserStore implements AssetStore {
  final String name;
  BrowserStore(String version) : name = 'iris-studio-mojang-$version';

  String _key(String key) => '${web.window.location.origin}/.mojang/${Uri.encodeComponent(key)}';

  Future<web.Cache?> _cache() async {
    try {
      return await web.window.caches.open(name).toDart;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> read(String key) async {
    final web.Cache? cache = await _cache();
    if (cache == null) return null;
    try {
      final JSAny? hit = await cache.match(_key(key).toJS).toDart;
      if (hit == null) return null;
      return (await (hit as web.Response).arrayBuffer().toDart).toDart.asUint8List();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Uint8List value) async {
    final web.Cache? cache = await _cache();
    if (cache == null) return;
    try {
      await cache.put(_key(key).toJS, web.Response(value.toJS)).toDart;
    } catch (_) {
      // A full or blocked cache only costs a fetch on the next load.
    }
  }
}

/// Vanilla block textures for [MojangAssets.studioVersion], cached in the browser.
final browserAssets = MojangAssets.open(
    MojangAssets.studioVersion,
    FetchRangeReader(),
    BrowserStore(MojangAssets.studioVersion),
  );

Future<Map<String, Uint8List>> browserBlockTextures() async =>
    (await browserAssets).previewTextures();
