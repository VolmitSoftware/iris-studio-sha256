import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.standard)
            ..name = 'Stone hills'
            ..key = 'hills'
            ..spawns = true)
          .build();
  test('keeps references and runtime libraries, omits loose notes and unused biomes', () {
    final source = pack
        .write('notes.txt', Uint8List(3))
        .write('biomes/unused.json', {})
        .write('blocks/moss.json', {'block': 'minecraft:moss_block'});
    final index = PackInspector(
      Schemas(File('lib/assets/schemas.zip').readAsBytesSync()),
    ).index(source);
    final output = distributionFiles(index);
    expect(
      output.files.keys,
      containsAll([...pack.files.keys, 'blocks/moss.json']),
    );
    expect(output.files.keys, isNot(contains('notes.txt')));
    expect(output.files.keys, isNot(contains('biomes/unused.json')));
  });
  test('Git bundle handles repeated, empty and UTF-8 file names', () {
    final data = Uint8List.fromList([1, 4, 9]);
    final input = pack
        .write('read me', Uint8List(0))
        .write('notes/é.txt', data)
        .write('notes.txt', data);
    final time = DateTime.utc(2026);
    final output = gitHandoff(input, at: time);
    expect(gitHandoff(input, at: time), output);
    expect(
      String.fromCharCodes(output.take(15)),
      startsWith('# v2 git bundle'),
    );
    expect(() => gitHandoff(input.write('notes', data)), throwsFormatException);
  });
  test('compiled archive filename chooses the starting dimension', () {
    final next = pack.write('dimensions/marsh.json', pack.read(pack.dimension));
    expect(Pack.unzip(next.zip(), filename: 'marsh.iris').key, 'marsh');
    expect(Pack.unzip(next.zip()).key, 'hills');
  });
  test('only supported export targets reach the runtime', () {
    expect(
      () => const ExportRequest(
        ExportKind.datapack,
        namespace: '../bad',
      ).arguments,
      throwsFormatException,
    );
    expect(
      () => const ExportRequest(ExportKind.datapack, version: '1.20').arguments,
      throwsFormatException,
    );
    expect(const ExportRequest(ExportKind.datapack).arguments, [
      'datapack',
      '26.4.1',
      'overworld',
      'iris_export',
      'true',
    ]);
  });
}
