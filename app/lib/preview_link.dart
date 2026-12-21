import 'dart:convert';

import 'direct.dart';
import 'pack.dart';
import 'preview.dart';
import 'samples.dart';

/// Desktop owns an isolated, read-only snapshot for a limited time.
abstract interface class PreviewShare {
  String get code;
  bool get connected;
  DateTime get expires;
  void stop();
}

class PreviewLink {
  static const route = '/iris/v1/preview';
  final DirectRequest _request;
  final Uri _address;
  final String _token;
  final Pack _source;
  final DateTime expires;
  PreviewLink._(
    this._request,
    this._address,
    this._token,
    this._source,
    this.expires,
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
        'Paste the preview code from 3D world on this computer.',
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
    return PreviewLink._(request, uri, token, pack, until);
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
        409 => 'The projects differ. Open the same authoring ZIP on desktop and in this browser.',
        429 => 'Desktop is generating a chunk. Try again when it finishes.',
        422 => 'Iris could not generate this chunk. Check the project in Studio desktop.',
        _ => 'Preview unavailable. Start a new link in Studio desktop.',
      });
    }
    final result = jsonDecode(response.$2);
    if (result is! Map) {
      throw const FormatException('Invalid preview response.');
    }
    return result;
  }

  Future<Chunk> generate(Pack source, int seed, int x, int z) async {
    if (!identical(source, _source) || !expires.isAfter(DateTime.now())) {
      throw const FormatException(
        'Start a new link for this project revision.',
      );
    }
    final response = await _post(_request, _address, _token, {
      'seed': seed,
      'x': x,
      'z': z,
    });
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
    try {
      await _request(_address, body: '{"stop":true}', bearer: _token);
    } catch (_) {
      // The desktop may already have stopped the share.
    }
  }
}
