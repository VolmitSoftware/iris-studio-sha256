import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:iris_studio/direct.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

void main() {
  final key = List<int>.generate(32, (i) => i);
  final raw = base64Url.encode(key).replaceAll('=', '');
  final fingerprint = 'sha256:${sha256.convert(key)}';
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(minutes: 10))
      .toIso8601String();
  const tokenId = 'tok_abcdefgh';
  const address = 'http://127.0.0.1:1234';
  StudioCode code([Map<String, dynamic> overrides = const {}]) {
    final json = jsonEncode({
      'v': 1,
      'directUrl': address,
      'scopes': ['read'],
      'folders': ['demo'],
      'serverKey': raw,
      'secret': raw,
      'tokenId': tokenId,
      'fingerprint': fingerprint,
      'expiresAt': expiry,
      ...overrides,
    });
    return StudioCode.parse(
      'IRS1.${base64Url.encode(utf8.encode(json)).replaceAll('=', '')}',
    );
  }

  const dimension = 'dimensions/demo.json';
  final base = Pack('demo', {
    dimension: encodeDocument({'name': 'Demo'}),
  });
  final bytes = base.zip();
  final token = 'irs_$tokenId.$raw';
  DirectRequest request({
    String? revision,
    String? pack,
    String? identity,
    int status = 200,
  }) => (uri, {body, bearer}) async {
    if (uri.path == '/iris/v1/pair') {
      expect(uri.origin, address);
      expect(jsonDecode(body!), {'tokenId': tokenId, 'secret': raw});
      expect(bearer, isNull);
      return (
        status,
        jsonEncode({
          'token': token,
          'expiresAt': expiry,
          'pack': pack ?? 'demo',
          'fingerprint': identity ?? fingerprint,
        }),
      );
    }
    expect(uri.toString(), '$address/iris/v1/project');
    expect(body, isNull);
    expect(bearer, token);
    return (
      200,
      jsonEncode({
        'archive': base64Encode(bytes),
        'revision': revision ?? sha256.convert(bytes).toString(),
        'pack': 'demo',
      }),
    );
  };
  test('validates direct endpoint, key and read grant', () {
    for (final bad in [
      {'directUrl': 'http://example.org'},
      {'directUrl': 'http://127.0.0.1:1234/path'},
      {'directUrl': 'https://user@example.org'},
      {'directUrl': 'https://example.org?code'},
      {'relayUrl': 'wss://example.org'},
      {
        'folders': ['../demo'],
      },
      {
        'folders': ['demo', 'other'],
      },
      {
        'scopes': ['admin'],
      },
      {
        'scopes': ['apply'],
      },
      {
        'scopes': ['read', 'read'],
      },
      {
        'scopes': ['read', 'pregen', 'admin'],
      },
      {'fingerprint': 'sha256:fake'},
      {'v': 2},
    ]) {
      expect(() => code(bad), throwsFormatException);
    }
  });
  test('accepts a remote server only over HTTPS', () {
    expect(
      code({'directUrl': 'https://iris.example.org:8443'}).address.host,
      'iris.example.org',
    );
    expect(
      () => code({'directUrl': 'http://192.0.2.7:8443'}),
      throwsFormatException,
    );
  });
  test('reads each grant from the code', () {
    for (final (scopes, writable, pregen) in [
      (['read'], false, false),
      (['read', 'apply'], true, false),
      (['read', 'pregen'], false, true),
      (['read', 'apply', 'pregen'], true, true),
    ]) {
      final link = code({'scopes': scopes});
      expect((link.writable, link.pregen), (writable, pregen));
    }
  });
  test('pregeneration control needs its own grant and names one job', () async {
    final grant = code({
      'scopes': ['read', 'pregen'],
    });
    await expectLater(grant.exchange(request()), throwsFormatException);
    final readOnly = await code().exchange(request());
    await expectLater(
      readOnly.control('job-1', PregenAction.pause),
      throwsFormatException,
    );
    var status = 200;
    final sent = <Object?>[];
    final session = await grant.exchange((uri, {body, bearer}) async {
      if (uri.path.endsWith('/pair')) {
        final result = await request()(uri, body: body, bearer: bearer);
        return (
          200,
          jsonEncode({...jsonDecode(result.$2) as Map, 'pregen': true}),
        );
      }
      expect(uri.toString(), '$address/iris/v1/pregen');
      expect(bearer, token);
      sent.add(jsonDecode(body!));
      return (
        status,
        jsonEncode({
          'pack': 'demo',
          'version': '4',
          'active': false,
          'studio': false,
          'busy': false,
          'pregen': {
            'generated': 1,
            'total': 4,
            'pending': 0,
            'failed': 0,
            'paused': true,
            'stopping': false,
            'eta': 0,
            'rate': 0,
            'job': 'job-1',
            'world': 'demo_world',
          },
        }),
      );
    });
    final after = await session.control('job-1', PregenAction.pause);
    expect(after.pregen!.paused, isTrue);
    expect(after.pregen!.job, 'job-1');
    expect(after.pregen!.world, 'demo_world');
    expect(sent.single, {'job': 'job-1', 'action': 'pause'});
    status = 409;
    await expectLater(
      session.control('job-1', PregenAction.cancel),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('no longer running'),
        ),
      ),
    );
  });
  test('expiry is checked before sending the code', () async {
    var called = false;
    await expectLater(
      code({'expiresAt': '2001-01-01T00:00:00Z'})
          .exchange((_, {body, bearer}) async {
            called = true;
            return (200, '{}');
          }),
      throwsFormatException,
    );
    expect(called, isFalse);
  });
  test('checks identity, pack, one-time grant and snapshot revision', () async {
    final link = code();
    for (final invalid in [
      request(pack: 'another'),
      request(identity: 'changed'),
      request(status: 410),
    ]) {
      await expectLater(link.exchange(invalid), throwsFormatException);
    }
    final invalid = await link.exchange(request(revision: 'invalid'));
    await expectLater(invalid.fetch(), throwsFormatException);
    final client = await link.exchange(request());
    final copy = await client.fetch();
    expect(copy.source.read(dimension), base.read(dimension));
    expect(copy.revision, sha256.convert(bytes).toString());
  });
  test('Apply requires a matching grant and verified readback', () async {
    final grant = code({
      'scopes': ['read', 'apply'],
    });
    await expectLater(grant.exchange(request()), throwsFormatException);
    final original = ServerCopy(base, sha256.convert(bytes).toString());
    final journal = RevisionJournal();
    final draft = base.write(dimension, {'name': 'New'});
    final readOnly = await code().exchange(request());
    await expectLater(
      readOnly.apply(original, draft, journal),
      throwsFormatException,
    );
    final next = draft.zip();
    final revision = sha256.convert(next).toString();
    var stale = false;
    final session = await grant.exchange((uri, {body, bearer}) async {
      if (uri.path.endsWith('/pair')) {
        final result = await request()(uri, body: body, bearer: bearer);
        return (
          200,
          jsonEncode({...jsonDecode(result.$2) as Map, 'apply': true}),
        );
      }
      expect(bearer, token);
      if (uri.path.endsWith('/apply')) {
        expect(jsonDecode(body!), {
          'revision': original.revision,
          'files': {dimension: base64Encode(draft.files[dimension]!)},
        });
        return (
          200,
          jsonEncode({
            'pack': 'demo',
            'backup': 'demo-123',
            'revision': revision,
          }),
        );
      }
      if (stale) return request()(uri, bearer: bearer);
      return (
        200,
        jsonEncode({
          'pack': 'demo',
          'revision': revision,
          'archive': base64Encode(next),
        }),
      );
    });
    final (verified, backup) = await session.apply(original, draft, journal);
    expect(backup, 'demo-123');
    expect(verified.revision, revision);
    stale = true;
    await expectLater(
      session.apply(original, draft, journal),
      throwsFormatException,
    );
  });
  test('reports aggregate pregen progress and server validation', () {
    final status = ServerStatus.from({
      'version': '4',
      'active': false,
      'studio': true,
      'busy': false,
      'validated': 12345,
      'errors': 1,
      'warnings': 2,
      'pregen': {
        'generated': 15,
        'total': 20,
        'pending': 2,
        'failed': 1,
        'paused': true,
        'stopping': false,
        'eta': 10,
        'rate': 8.7,
      },
    });
    expect(status.pregen!.fraction, .75);
    expect(status.pregen!.paused, isTrue);
    expect(status.pregen!.job, isNull);
    expect(status.errors, 1);
    expect(status.validated!.millisecondsSinceEpoch, 12345);
  });
  test('three-way review handles additions, concurrent edits and deletes', () {
    final original = base
        .write('biomes/old.json', {})
        .write('biomes/gone.json', {});
    final local = original
        .write(dimension, {'name': 'Draft'})
        .write('biomes/old.json', {'name': 'Mine'})
        .write('regions/local.json', {})
        .write('biomes/common.json', {});
    final server = base
        .write(dimension, {'name': 'Remote'})
        .write('biomes/common.json', {})
        .write('regions/server.json', {});
    final journal = RevisionJournal();
    final review = ServerReview(journal, original, local, server);
    expect(review.paths, [
      'biomes/gone.json',
      'biomes/old.json',
      dimension,
      'regions/server.json',
    ]);
    expect(review.conflicts, {dimension, 'biomes/old.json'});
    final merged = review.merge(
      review.paths.toSet().difference(review.conflicts),
    );
    expect(merged.read(dimension)['name'], 'Draft');
    expect(merged.files.containsKey('biomes/old.json'), isTrue);
    expect(journal.changed(local, merged), [
      'biomes/gone.json',
      'regions/server.json',
    ]);
    expect(review.merge({dimension}).read(dimension)['name'], 'Remote');
    expect(
      () => ServerReview(journal, base, local, Pack('other', {})),
      throwsFormatException,
    );
  });
}
