import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/preview_inputs.dart';

void main() {
  test(
    'a field reuses linked files and drops stale assets and cached styles',
    () async {
      final scratch = await Directory.systemTemp.createTemp('iris-field-test-');
      addTearDown(() => scratch.delete(recursive: true));
      final inputs = FieldInputs(scratch.path);
      const path = 'image-maps/test.json';
      final pack = Pack('field', {
        path: encodeDocument({'source': 'first'}),
        'images/first.png': Uint8List(20),
      });
      await inputs.prepare(pack, null);
      final image = File('${scratch.path}/images/first.png');
      final stamp = DateTime(2005);
      await image.setLastModified(stamp);
      final cache = File('${scratch.path}/.cache/style')
        ..createSync(recursive: true);
      await inputs.prepare(Pack('field', pack.files), null);
      expect(cache.existsSync(), isTrue);
      await inputs.prepare(
        pack.write(path, {'source': 'first', 'inverted': true}),
        null,
      );
      expect(cache.existsSync(), isFalse);
      expect(image.lastModifiedSync(), stamp);
      await inputs.prepare(
        Pack('field', {
          'expressions/next.json': encodeDocument({'expression': 'x'}),
        }),
        null,
      );
      expect(image.existsSync(), isFalse);
      expect(File('${scratch.path}/$path').existsSync(), isFalse);
      expect(
        File('${scratch.path}/expressions/next.json').existsSync(),
        isTrue,
      );
    },
  );

  test(
    'jobs share an input tree and never write through a source link',
    () async {
      final scratch = await Directory.systemTemp.createTemp('iris-input-test-');
      final inputs = PreviewInputs();
      final release = Completer<void>();
      try {
        final source = File('${scratch.path}/model.iob')
          ..writeAsStringSync('data');
        final bytes = source.readAsBytesSync();
        inputs.reference(bytes, source.resolveSymbolicLinksSync());
        final pack = Pack('test', {
          'dimensions/test.json': encodeDocument({'name': 'first'}),
          'objects/model.iob': bytes,
          'objects/extra.iob': Uint8List(4),
        });
        final log = <String>[];
        Future<void> prepare(Pack value, int id, [Future<void>? read]) =>
            inputs.prepare(
              value,
              '${scratch.path}/$id',
              read ?? Future.value(),
              () {},
              (text, [fraction]) => log.add(text),
            );
        await prepare(pack, 1, release.future);
        final link = Link('${scratch.path}/1/objects/model.iob');
        expect(link.existsSync(), isTrue);
        final updated = pack.write(pack.dimension, {'name': 'second'});
        final loading = prepare(updated, 2);
        await Future<void>.delayed(Duration.zero);
        expect(Directory('${scratch.path}/2').existsSync(), isFalse);
        release.complete();
        await loading;
        expect(log.last, 'Wrote 1 · Referenced 2');
        await prepare(updated, 3);
        expect(log.last, 'Wrote 0 · Referenced 3');
        source.writeAsStringSync('edit');
        await prepare(updated.remove('objects/extra.iob'), 4);
        expect(link.existsSync(), isFalse);
        expect(File(link.path).readAsStringSync(), 'data');
        expect(
          File('${scratch.path}/4/objects/extra.iob').existsSync(),
          isFalse,
        );
        await prepare(updated.write('objects/model.iob', Uint8List(3)), 5);
        expect(source.readAsStringSync(), 'edit');
      } finally {
        if (!release.isCompleted) release.complete();
        await inputs.clear();
        await scratch.delete(recursive: true);
      }
    },
    skip: Platform.isWindows,
  );
}
