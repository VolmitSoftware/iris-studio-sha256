import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_link.dart';
import 'package:iris_studio/samples.dart';
import 'package:test/test.dart';

void main() {
  final samples = TerrainSamples(
    File('lib/assets/samples.zip').readAsBytesSync(),
  );
  final source =
      (Creation(Foundation.blank)
            ..name = 'Blank'
            ..key = 'blank')
          .build();
  final chunk = samples.chunk(Foundation.blank, 0);
  final raw = Uint8List.sublistView(chunk.data);
  final secret = 'a' * 43, token = 'b' * 43;
  final code = 'IRP1.41555.$secret';
  test(
    'only download regions from a capable peer for the paired revision',
    () async {
      final begun = Completer<int>();
      final cancelled = Completer<int>();
      final completed = Completer<Uint8List>();
      var capable = false;
      final requests = <int>[];
      Future<PreviewLink> connect() => PreviewLink.connect(
        code,
        source,
        (uri, {body, bearer}) async {
          final data = jsonDecode(body!) as Map;
          if (data.containsKey('project')) {
            expect(bearer, secret);
            return (
              200,
              jsonEncode({
                'token': token,
                if (capable) 'regions': true,
                'expires': DateTime.now()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              }),
            );
          }
          expect(bearer, token);
          if (data['cancelRegion'] case final int id) cancelled.complete(id);
          return (200, '{}');
        },
        download: (uri, bearer, data, report) {
          expect(uri.toString(), 'http://127.0.0.1:41555/iris/v1/preview');
          expect(bearer, token);
          final id = data['region']!;
          expect(data, {'region': id, 'seed': -246, 'x': -7, 'z': 12});
          expect(regionIdentity(data), '$id/-246/-7/12');
          requests.add(id);
          if (!begun.isCompleted) {
            begun.complete(id);
            return completed.future;
          }
          return Future.value(raw);
        },
      );
      void progress(String message, [double? fraction]) {}
      final old = await connect();
      expect(old.supportsRegions, isFalse);
      await expectLater(
        old.generateRegion(source, -246, -7, 12, progress),
        throwsFormatException,
      );
      await old.close();
      capable = true;
      final link = await connect();
      expect(link.supportsRegions, isTrue);
      final edited = source.write(source.dimension, {'name': 'changed'});
      await expectLater(
        link.generateRegion(edited, -246, -7, 12, progress),
        throwsFormatException,
      );
      expect(requests, isEmpty);
      final pending = link.generateRegion(source, -246, -7, 12, progress);
      final first = await begun.future;
      link.cancel();
      expect(await cancelled.future, first);
      final next = link.generateRegion(source, -246, -7, 12, progress);
      completed.complete(Uint8List(0));
      await expectLater(pending, throwsA(isA<PreviewCancelled>()));
      expect(await next, same(raw));
      expect(requests.last, greaterThan(first));
      await link.close();
      await expectLater(
        link.generateRegion(source, -246, -7, 12, progress),
        throwsFormatException,
      );
      expect(requests, hasLength(2));
    },
  );
  test(
    'pairing identifies a ZIP by its contents independent of file order',
    () {
      final reversed = Pack(
        source.key,
        Map.fromEntries(source.files.entries.toList().reversed),
      );
      final desktop = Pack.unzip(reversed.zip());
      expect(
        TerrainSamples.fingerprint(desktop),
        TerrainSamples.fingerprint(source),
      );
      final edited = desktop.write('README.txt', utf8.encode('Author notes'));
      expect(
        TerrainSamples.fingerprint(edited),
        isNot(TerrainSamples.fingerprint(source)),
      );
    },
  );
  test('only accepts local preview codes before any request', () async {
    for (final bad in [
      'IRP1.443.$secret',
      'IRP1.65536.$secret',
      'IRP1.remote.$secret',
      'IRS1.$secret',
    ]) {
      await expectLater(
        PreviewLink.connect(bad, source, (uri, {body, bearer}) async {
          fail('Unexpected request to $uri');
        }),
        throwsFormatException,
      );
    }
  });
  test('shares only the revision and coordinates and rejects stale or damaged chunks', () async {
    final requests = <Map>[];
    final bytes = Uint8List.fromList(raw);
    final link = await PreviewLink.connect(code, source, (
      uri, {
      body,
      bearer,
    }) async {
      expect(uri.toString(), 'http://127.0.0.1:41555/iris/v1/preview');
      requests.add(jsonDecode(body!));
      if (requests.length == 1) {
        expect(bearer, secret);
        expect(requests.single, {
          'project': TerrainSamples.fingerprint(source),
        });
        return (
          200,
          jsonEncode({
            'token': token,
            'expires': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          }),
        );
      }
      expect(bearer, token);
      return (200, jsonEncode({'volume': base64Encode(bytes)}));
    });
    final read = await link.generate(source, 1337, chunk.x, chunk.z);
    expect(read.dimension, source.key);
    expect(read.seed, '1337');
    expect(requests.last, {'seed': 1337, 'x': chunk.x, 'z': chunk.z});
    final edited = source.write(source.dimension, {'name': 'changed'});
    await expectLater(link.generate(edited, 1337, 0, 0), throwsFormatException);
    expect(requests, hasLength(2));
    await expectLater(
      link.generate(source, 2, chunk.x, chunk.z),
      throwsFormatException,
    );
    await expectLater(
      link.generate(source, 1337, chunk.x + 1, chunk.z),
      throwsFormatException,
    );
    bytes[chunk.start] = 255;
    await expectLater(
      link.generate(source, 1337, chunk.x, chunk.z),
      throwsFormatException,
    );
    await link.close();
    expect(requests.last, {'stop': true});
  });
}
