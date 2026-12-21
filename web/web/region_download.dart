import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:web/web.dart' as web;

/// The browser transparently decompresses the HTTP body. Bound the decoded
/// bytes as they arrive, before parsing any run or palette from the peer.
Future<Uint8List> downloadRegion(
  Uri address,
  String token,
  Map<String, int> query,
  Report report,
) async {
  final controller = web.AbortController();
  final timer = Timer(const Duration(minutes: 5), () => controller.abort());
  try {
    final headers = web.Headers()
      ..set('Authorization', 'Bearer $token')
      ..set('Content-Type', 'application/json');
    final response = await web.window
        .fetch(
          address.toString().toJS,
          web.RequestInit(
            method: 'POST',
            body: jsonEncode(query).toJS,
            headers: headers,
            credentials: 'omit',
            redirect: 'error',
            referrerPolicy: 'no-referrer',
            cache: 'no-store',
            signal: controller.signal,
          ),
        )
        .toDart;
    if (response.status != 200) {
      throw FormatException(switch (response.status) {
        413 =>
          'This region is too large to transfer. Open it in Studio desktop.',
        422 =>
          'Iris could not generate the region. Check the project on desktop.',
        429 => 'Desktop is already generating a preview.',
        _ => 'Region unavailable. Check the desktop preview link.',
      });
    }
    final size = int.tryParse(response.headers.get('X-Iris-Length') ?? '');
    final stream = response.body;
    if (size == null ||
        size < 24 ||
        size > maxLinkedRegionBytes ||
        stream == null ||
        response.headers.get('X-Iris-Region') != regionIdentity(query)) {
      throw const FormatException('Unexpected region from desktop.');
    }
    final bytes = Uint8List(size);
    final reader = web.ReadableStreamDefaultReader(stream);
    int offset = 0;
    while (true) {
      final part = await reader.read().toDart;
      if (part.done) break;
      final data = (part.value as JSUint8Array).toDart;
      if (offset + data.length > size) {
        throw const FormatException('Unexpected region length.');
      }
      bytes.setRange(offset, offset + data.length, data);
      offset += data.length;
      report('Receiving region', offset / size);
    }
    if (offset != size) throw const FormatException('Incomplete region.');
    return bytes;
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException('The desktop region transfer was interrupted.');
  } finally {
    timer.cancel();
    controller.abort();
  }
}
