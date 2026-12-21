import 'dart:convert';

import 'direct.dart';
import 'host.dart';
import 'preview_map.dart';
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
  final bool supportsMaps;
  PreviewLink._(
    this._request,
    this._address,
    this._token,
    this._source,
    this.expires,
    this.supportsMaps,
  );

  static Future<PreviewLink> connect(
    String code,
    Pack pack,
    DirectRequest request,
  ) async {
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
        400 => 'Check the coordinates and map options.',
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
  void cancel() => _generation++;

  Future<Map> _render(Pack source, Map data) {
    final id = ++_generation;
    final operation = _pending.then((_) async {
      if (id != _generation) throw const PreviewCancelled();
      if (_closed ||
          !identical(source, _source) ||
          !expires.isAfter(DateTime.now())) {
        throw const FormatException(
          'Start a new link for this project revision.',
        );
      }
      final response = await _post(_request, _address, _token, data);
      if (id != _generation) throw const PreviewCancelled();
      return response;
    });
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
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
