import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'direct.dart';
import 'host.dart';
import 'preview_map.dart';
import 'preview_tools.dart';
import 'pack.dart';
import 'preview.dart';
import 'samples.dart';

class PreviewLink {
  static const route = '/iris/v1/preview';
  final DirectRequest _request;
  final Uri _address;
  final String _token;
  final Pack _source;
  final DateTime expires;
  Future<void> _pending = Future.value();
  int _generation = 0;
  bool _closed = false;
  final bool supportsMaps, supportsTools;
  final RegionDownload? _download;
  bool get supportsRegions => _download != null;
  int? _activeRegion;
  PreviewLink._(
    this._request,
    this._address,
    this._token,
    this._source,
    this.expires,
    this.supportsMaps,
    this.supportsTools,
    this._download,
  );

  static Future<PreviewLink> connect(
    String code,
    Pack pack,
    DirectRequest request, {
    RegionDownload? download,
  }) async {
    final match = RegExp(r'^IRP1\.([1-9][0-9]{0,4})\.([A-Za-z0-9_-]{43})$')
        .firstMatch(code.trim());
    final port = match == null ? 0 : int.parse(match[1]!);
    if (match == null || port < 1024 || port > 65535) {
      throw const FormatException(
        'Paste the preview code from Studio desktop on this computer.',
      );
    }
    final uri = Uri.http('127.0.0.1:$port', route);
    final response = await _post(request, uri, match[2]!, {
      'project': TerrainSamples.fingerprint(pack),
    });
    final token = response['token'];
    final until = DateTime.tryParse('${response["expires"]}');
    if (token is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(token) ||
        until == null ||
        !until.isAfter(DateTime.now())) {
      throw const FormatException(
        'Desktop returned an invalid preview session.',
      );
    }
    return PreviewLink._(
      request,
      uri,
      token,
      pack,
      until,
      response['maps'] == true,
      response['tools'] == true,
      response['regions'] == true ? download : null,
    );
  }

  static Future<Map> _post(
    DirectRequest request,
    Uri uri,
    String token,
    Map data,
  ) async {
    final (int, String) response;
    try {
      response = await request(uri, body: jsonEncode(data), bearer: token);
    } catch (_) {
      throw const FormatException(
        'Cannot reach Studio desktop. Check the preview link and local network access.',
      );
    }
    if (response.$1 != 200) {
      throw FormatException(switch (response.$1) {
        400 => 'Check the selected resource and preview options.',
        413 => 'This preview is too large for the link. Open it on desktop.',
        409 => 'The projects differ. Open the same authoring ZIP on desktop and in this browser.',
        429 => 'Desktop is generating a preview. Try again when it finishes.',
        422 => 'Iris could not generate this preview. Check the project in Studio desktop.',
        _ => 'Preview unavailable. Start a new link in Studio desktop.',
      });
    }
    final result = jsonDecode(response.$2);
    if (result is! Map) {
      throw const FormatException('Invalid preview response.');
    }
    return result;
  }

  // The isolated engine serves one view at a time. During a pan, skip
  // superseded requests instead of sending a backlog of intermediate tiles.
  void cancel() {
    _generation++;
    final region = _activeRegion;
    _activeRegion = null;
    if (region != null && !_closed) unawaited(_cancelRegion(region));
  }

  Future<void> _cancelRegion(int id) async {
    try {
      await _post(_request, _address, _token, {'cancelRegion': id});
    } catch (_) {
      // A disconnected desktop will also discard the isolated engine.
    }
  }

  Future<Map> _render(Pack source, Map data) =>
      _queue(source, (_) => _post(_request, _address, _token, data));

  Future<T> _queue<T>(Pack source, Future<T> Function(int) send) {
    cancel();
    final id = _generation;
    final operation = _pending.then((_) async {
      if (id != _generation) throw const PreviewCancelled();
      if (_closed ||
          !identical(source, _source) ||
          !expires.isAfter(DateTime.now())) {
        throw const FormatException(
          'Start a new link for this project revision.',
        );
      }
      try {
        final response = await send(id);
        if (id != _generation) throw const PreviewCancelled();
        return response;
      } catch (_) {
        if (id != _generation) throw const PreviewCancelled();
        rethrow;
      }
    });
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<Uint8List> generateRegion(
    Pack source,
    int seed,
    int x,
    int z,
    Report report,
  ) => _queue(source, (id) async {
    final download = _download;
    if (download == null) {
      throw const FormatException('Update Studio desktop for region previews.');
    }
    report('Generating 1,024 chunks on desktop');
    _activeRegion = id;
    try {
      return await download(_address, _token, {
        'region': id,
        'seed': seed,
        'x': x,
        'z': z,
      }, report);
    } finally {
      _activeRegion = null;
    }
  });

  Future<T> sample<T>(Pack source, PreviewTool<T> tool) async {
    if (!supportsTools) {
      throw const FormatException('Update Studio desktop for tool previews.');
    }
    final data = await _render(source, tool.options);
    if (!tool.matches(data['request'])) throw PreviewTool.mismatch;
    try {
      return tool.decode(data['result']);
    } catch (_) {
      throw PreviewTool.mismatch;
    }
  }

  Future<WorldMap> map(Pack source, int seed, MapRequest grid) async {
    if (!supportsMaps) {
      throw const FormatException('Update Studio desktop for map previews.');
    }
    final data = await _render(source, {
      'seed': seed,
      'map': PreviewMap.options(grid),
    });
    return PreviewMap.decode(data, grid, seed);
  }

  Future<Chunk> generate(Pack source, int seed, int x, int z) async {
    final response = await _render(source, {'seed': seed, 'x': x, 'z': z});
    try {
      final volume = Chunk.read(base64Decode(response['volume']));
      if (volume.x != x ||
          volume.z != z ||
          volume.dimension != source.key ||
          volume.seed != '$seed') {
        throw const FormatException('Unexpected preview coordinates.');
      }
      return volume;
    } catch (_) {
      throw const FormatException(
        'Desktop returned an incomplete or mismatched chunk.',
      );
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    cancel();
    try {
      await _request(_address, body: '{"stop":true}', bearer: _token);
    } catch (_) {
      // The desktop may already have stopped the share.
    }
  }
}
