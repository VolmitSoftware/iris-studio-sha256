import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/preview_link.dart' show PreviewLink;
import 'package:iris_studio/preview_map.dart';
import 'package:iris_studio/preview_tools.dart';
import 'package:iris_studio/direct.dart' show directResponseLimit;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/samples.dart';

import 'engine.dart';

/// Accepts rendering options for the shared revision only.
/// No route can upload a pack or change the desktop project.
class LocalPreview implements PreviewShare {
  final HttpServer _http;
  final Engine _engine;
  final Pack _pack;
  final String _revision;
  final void Function() _refresh;
  final String _secret = _random(), _session = _random();
  late Timer _timer;
  bool _closed = false, _busy = false;
  String? _origin;
  int? _region;
  @override
  String get code => connected || _closed ? '' : 'IRP1.${_http.port}.$_secret';
  @override
  bool get connected => _origin != null && !_closed;
  @override
  DateTime expires = DateTime.now().add(const Duration(minutes: 10));

  static String _random() {
    final rng = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => rng.nextInt(256)))
        .replaceAll('=', '');
  }

  static Future<LocalPreview> start(
    String home,
    Pack source,
    void Function() refresh,
  ) async {
    final revision = TerrainSamples.fingerprint(source);
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return LocalPreview._(http, Engine(home), source, revision, refresh);
  }

  LocalPreview._(
    this._http,
    this._engine,
    this._pack,
    this._revision,
    this._refresh,
  ) {
    _http.idleTimeout = const Duration(seconds: 10);
    _http.listen(_receive, onError: (_) => _expire());
    _timer = Timer(expires.difference(DateTime.now()), _expire);
  }

  void _expire() {
    if (_closed) return;
    stop();
    _refresh();
  }

  @override
  void stop() {
    if (_closed) return;
    _closed = true;
    _timer.cancel();
    unawaited(_http.close(force: true));
    unawaited(_engine.close());
  }

  Future<void> _receive(HttpRequest request) async {
    final response = request.response;
    Future<void> send(int status, [Map data = const {}]) async {
      final bytes = utf8.encode(jsonEncode(data));
      if (bytes.length > directResponseLimit(request.uri)) {
        response.statusCode = 413;
        await response.close();
        return;
      }
      response.statusCode = status;
      response.contentLength = bytes.length;
      response.headers.contentType = ContentType.json;
      response.headers.set('Cache-Control', 'no-store');
      response.add(bytes);
      await response.close();
    }

    try {
      final origin = request.headers.value('origin');
      if (_closed ||
          request.headers.value('host') != '127.0.0.1:${_http.port}' ||
          request.uri.toString() != PreviewLink.route ||
          !const {
            'null',
            'https://iris-dimension-studio.web.app',
            'https://iris-dimension-studio.firebaseapp.com',
            'https://iris.volmitsoftware.com',
          }.contains(origin) ||
          (connected && _origin != origin)) {
        await send(403);
        return;
      }
      response.headers.set('Access-Control-Allow-Origin', origin!);
      if (request.method == 'OPTIONS') {
        response.headers.set('Access-Control-Allow-Methods', 'POST');
        response.headers.set(
          'Access-Control-Allow-Headers',
          'authorization, content-type',
        );
        response.headers.set('Access-Control-Allow-Private-Network', 'true');
        await send(200);
        return;
      }
      final auth = request.headers.value('authorization');
      if (request.method != 'POST' ||
          request.headers.contentType?.mimeType != 'application/json' ||
          request.contentLength < 1 ||
          request.contentLength > 1024) {
        await send(400);
        return;
      }
      final body = jsonDecode(
        await utf8.decoder
            .bind(request)
            .join()
            .timeout(const Duration(seconds: 5)),
      );
      if (_closed ||
          body is! Map ||
          auth != 'Bearer ${connected ? _session : _secret}') {
        await send(401);
        return;
      }
      if (!connected) {
        if (body['project'] != _revision) {
          await send(409);
          return;
        }
        _origin = origin;
        _timer.cancel();
        expires = DateTime.now().add(const Duration(hours: 1));
        _timer = Timer(const Duration(hours: 1), _expire);
        _refresh();
        await send(200, {
          'maps': true,
          'tools': true,
          'regions': true,
          'token': _session,
          'expires': expires.toUtc().toIso8601String(),
        });
        return;
      }
      if (body['stop'] == true) {
        await send(200);
        _expire();
        return;
      }
      if (body.containsKey('cancelRegion')) {
        final id = body['cancelRegion'];
        if (id is! int || body.length != 1) {
          await send(400);
          return;
        }
        if (_region == id) _engine.cancel();
        await send(200);
        return;
      }
      final region = body['region'];
      if (body.containsKey('region') &&
          (region is! int ||
              region <= 0 ||
              region > 9007199254740991 ||
              body.length != 4 ||
              body.containsKey('map'))) {
        await send(400);
        return;
      }
      final x = body['x'], z = body['z'], seed = body['seed'];
      MapRequest? grid;
      PreviewTool? tool;
      if (body.containsKey('tool')) {
        try {
          tool = PreviewTool.parse(_pack, body);
        } on FormatException {
          await send(400);
          return;
        }
      } else if (seed is! int ||
          seed < -9007199254740991 ||
          seed > 9007199254740991) {
        await send(400);
        return;
      } else if (body.containsKey('map')) {
        try {
          final fields = body['map'];
          if (fields is! Json) throw const FormatException();
          grid = PreviewMap.request(_pack, fields);
        } on FormatException {
          await send(400);
          return;
        }
      } else if (x is! int ||
          z is! int ||
          x < -1875000 ||
          x > 1875000 ||
          z < -1875000 ||
          z > 1875000) {
        await send(400);
        return;
      }
      if (_busy) {
        await send(429);
        return;
      }
      _busy = true;
      try {
        if (tool != null) {
          final result = switch (tool) {
            NoiseTool() => tool.encode(
              await _engine.noise(_pack, tool.seed, tool.grid),
            ),
            CaveTool() => tool.encode(
              await _engine.cave(_pack, tool.seed, tool.point),
            ),
            ModelTool() => tool.encode(
              await _engine.models(tool.snapshot(_pack), tool.key),
            ),
            AssemblyTool() => await _engine.assemble(
              _pack,
              tool.seed,
              tool.path,
              tool.layout,
            ),
          };
          if (!_closed) {
            await send(200, {'request': tool.options, 'result': result});
          }
          return;
        }
        if (grid != null) {
          final result = await _engine.map(_pack, seed, grid);
          if (!_closed) await send(200, PreviewMap.encode(result, seed));
          return;
        }
        if (region is int) {
          _region = region;
          final bytes = await _engine.generateRegion(_pack, seed, x, z);
          if (_closed) return;
          if (bytes.length > maxLinkedRegionBytes) {
            await send(413);
            return;
          }
          _region = null;
          final identity = regionIdentity({
            'region': region,
            'seed': seed,
            'x': x,
            'z': z,
          });
          response.headers
            ..contentType = ContentType.binary
            ..set('Cache-Control', 'no-store')
            ..set(
              'Access-Control-Expose-Headers',
              'X-Iris-Length, X-Iris-Region',
            )
            ..set('X-Iris-Length', bytes.length)
            ..set('X-Iris-Region', identity)
            ..set('Content-Encoding', 'gzip');
          // Stream compressed runs directly instead of constructing a second
          // copy of a whole region as base64 JSON.
          const step = 256 * 1024;
          final blocks = Stream<List<int>>.fromIterable([
            for (int i = 0; i < bytes.length; i += step)
              Uint8List.sublistView(bytes, i, min(i + step, bytes.length)),
          ]);
          await response.addStream(
            blocks.transform(GZipCodec(level: 1).encoder),
          );
          await response.close();
          return;
        }
        final chunk = await _engine.generate(_pack, seed, x, z);
        if (!_closed) {
          await send(200, {
            'volume': base64Encode(
              chunk.data.buffer.asUint8List(
                chunk.data.offsetInBytes,
                chunk.data.lengthInBytes,
              ),
            ),
          });
        }
      } finally {
        _region = null;
        _busy = false;
      }
    } catch (_) {
      if (!_closed) {
        try {
          await send(422);
        } catch (_) {
          /* Browser disconnected. */
        }
      }
    }
  }
}
