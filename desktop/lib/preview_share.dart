import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/preview_link.dart' show PreviewLink;
import 'package:iris_studio/preview_map.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/samples.dart';

import 'engine.dart';

/// Accepts chunk coordinates and map options for the shared revision only.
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
      final x = body['x'], z = body['z'], seed = body['seed'];
      MapRequest? grid;
      if (seed is! int || seed < -9007199254740991 || seed > 9007199254740991) {
        await send(400);
        return;
      }
      if (body.containsKey('map')) {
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
        if (grid != null) {
          final result = await _engine.map(_pack, seed, grid);
          if (!_closed) await send(200, PreviewMap.encode(result, seed));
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
