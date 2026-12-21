import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'atlas.dart';
import 'pack.dart';
import 'revisions.dart';

// A 48 MiB archive expands to 64 MiB in the JSON transport.
int directResponseLimit(Uri uri) =>
    uri.path == '/iris/v1/project' ? (64 << 20) + 4096 : 16384;

typedef DirectRequest = Future<(int, String)> Function(
  Uri uri, {
  String? body,
  String? bearer,
});

/// VolmLib editor-link v1. A link is only exchanged after the author sees the
/// selected pack and endpoint. No URL fragment or credential goes into a draft.
class StudioCode {
  final Uri address;
  final String pack, fingerprint, _id, _secret;
  final DateTime expires;
  StudioCode._(
    this.address,
    this.pack,
    this.fingerprint,
    this._id,
    this._secret,
    this.expires,
  );

  static StudioCode parse(String value) {
    const invalid = FormatException('Choose a valid, direct Iris Studio code.');
    final code = value.trim();
    if (code.length > 4096 ||
        !RegExp(r'^IRS1\.[a-zA-Z0-9_-]+$').hasMatch(code)) {
      throw invalid;
    }
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(code.substring(5)))),
      ) as Json;
      final uri = Uri.parse(payload['directUrl']);
      final key = payload['serverKey'] as String;
      final secret = payload['secret'] as String;
      final id = payload['tokenId'] as String;
      final pack = (payload['folders'] as List).single as String;
      final fingerprint = payload['fingerprint'] as String;
      final raw = RegExp(r'^[A-Za-z0-9_-]{43}$');
      if (payload['v'] != 1 ||
          payload.containsKey('relayUrl') ||
          (payload['scopes'] as List).single != 'read' ||
          !identifier.hasMatch(pack) ||
          !RegExp(r'^tok_[a-zA-Z0-9_-]{8,60}$').hasMatch(id) ||
          !raw.hasMatch(secret) ||
          !raw.hasMatch(key) ||
          fingerprint !=
              'sha256:${sha256.convert(base64Url.decode(base64Url.normalize(key)))}' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          uri.hasQuery ||
          uri.path.isNotEmpty ||
          uri.port <= 0 ||
          uri.port > 65535 ||
          uri.scheme != 'https' &&
              !(uri.scheme == 'http' &&
                  ['127.0.0.1', 'localhost'].contains(uri.host))) {
        throw invalid;
      }
      final expires = DateTime.parse(payload['expiresAt']);
      if (!expires.isUtc) throw invalid;
      return StudioCode._(uri, pack, fingerprint, id, secret, expires);
    } catch (_) {
      throw invalid;
    }
  }

  Future<DirectSession> exchange(DirectRequest request) async {
    if (!expires.isAfter(DateTime.now())) {
      throw const FormatException(
        'This code expired. Request another from Iris.',
      );
    }
    final answer = await _send(
      request,
      address.resolve('/iris/v1/pair'),
      body: jsonEncode({'tokenId': _id, 'secret': _secret}),
    );
    final token = answer['token'];
    final until = DateTime.tryParse('${answer["expiresAt"]}');
    if (answer['fingerprint'] != fingerprint ||
        answer['pack'] != pack ||
        token is! String ||
        !token.startsWith('irs_$_id.') ||
        !RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(token.split('.').last) ||
        token.split('.').length != 2 ||
        until == null ||
        !until.isUtc ||
        !until.isAfter(DateTime.now())) {
      throw const FormatException(
        'The server did not confirm this Studio link.',
      );
    }
    return DirectSession._(address, pack, token, until, request);
  }
}

Future<Json> _send(
  DirectRequest request,
  Uri url, {
  String? bearer,
  String? body,
}) async {
  final (int, String) response;
  try {
    response = await request(
      url,
      body: body,
      bearer: bearer,
    ).timeout(const Duration(seconds: 100));
  } catch (_) {
    throw const FormatException(
      'Cannot reach Iris. Check the server and local network access.',
    );
  }
  if (response.$1 != 200) {
    throw FormatException(switch (response.$1) {
      401 ||
      410 => 'This link expired or was used. Request a fresh code in Iris.',
      409 => 'The pack is busy, changed during transfer or could not be read. Retry or open a ZIP.',
      429 => 'Too many pairing attempts. Wait a minute before trying again.',
      _ => 'Iris declined the connection (${response.$1}).',
    });
  }
  try {
    return jsonDecode(response.$2) as Json;
  } catch (_) {
    throw const FormatException('Iris returned an unreadable response.');
  }
}

class DirectSession {
  final Uri address;
  final String key, _token;
  final DateTime expires;
  final DirectRequest _request;
  DirectSession._(
    this.address,
    this.key,
    this._token,
    this.expires,
    this._request,
  );

  Future<ServerCopy> fetch() async {
    if (!expires.isAfter(DateTime.now())) {
      throw const FormatException(
        'Session expired. Request a fresh code in Iris.',
      );
    }
    final doc = await _send(
      _request,
      address.resolve('/iris/v1/project'),
      bearer: _token,
    );
    try {
      if ((doc['archive'] as String).length > (64 << 20)) {
        throw const FormatException();
      }
      final bytes = base64Decode(doc['archive']);
      final revision = sha256.convert(bytes).toString();
      if (doc['pack'] == key && revision == doc['revision']) {
        final pack = Pack.unzip(bytes);
        if (pack.key == key && pack.files.containsKey(pack.dimension)) {
          return ServerCopy(pack, revision);
        }
      }
    } catch (_) {
      // No transport response or pack content belongs in a connection error.
    }
    throw const FormatException(
      'The snapshot is incomplete or does not match the paired pack.',
    );
  }
}

class ServerCopy {
  final Pack source;
  final String revision;
  ServerCopy(this.source, this.revision);
}

/// Three-way review. Server deletions participate in the same revision as
/// additions. A file changed only in the local editor is never offered.
class ServerReview {
  final Pack local, incoming;
  final List<String> paths;
  final Set<String> conflicts;
  ServerReview(RevisionJournal journal, Pack base, this.local, this.incoming)
    : paths = journal
          .changed(base, incoming)
          .where(journal.changed(local, incoming).toSet().contains)
          .toList(),
      conflicts = journal.changed(base, local).toSet() {
    if (base.key != local.key || base.key != incoming.key) {
      throw const FormatException('Wrong project.');
    }
    conflicts.retainAll(paths);
  }

  Pack merge(Set<String> selection) {
    final files = {...local.files};
    for (final path in paths.where(selection.contains)) {
      final bytes = incoming.files[path];
      if (bytes == null) {
        files.remove(path);
      } else {
        files[path] = bytes;
      }
    }
    return Pack(local.key, files);
  }
}
