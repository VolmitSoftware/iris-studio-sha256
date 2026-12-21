import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

void main() {
  const file = 'dimensions/frost.json';
  const asset = 'objects/cabin.iob';
  final initial = Pack('frost', {
    file: utf8.encode('{ "title": "Ice" }\n'),
    asset: Uint8List.fromList([0, 255, 4, 8]),
  });
  final edited = initial.write(file, {'title': 'Winter'});
  final changed = edited.remove(asset).write('credits.txt', utf8.encode('A'));
  test('restores exact bytes, additions, removals and undo cursor', () {
    final timeline = History(initial)
      ..edit(edited)
      ..edit(changed)
      ..undo();
    final journal = RevisionJournal();
    journal.named[initial] = 'Original';
    final data = journal.encode(timeline);
    expect(data, isNot(contains(base64Encode(initial.files[asset]!))));
    final copy = RevisionJournal();
    final history = copy.restore(Pack.unzip(edited.zip()), data);
    expect(history.index, 1);
    expect(history.canRedo && history.canUndo, isTrue);
    expect(copy.named[history.versions.first], 'Original');
    expect(copy.date(history.versions.first), journal.date(initial));
    history.undo();
    expect(history.current.files, initial.files);
    history.redo();
    history.redo();
    expect(history.current.files, changed.files);
    expect(
      copy.restore(changed, copy.encode(history)).versions.first.files,
      initial.files,
    );
  });
  test('only named revisions survive on a discarded branch', () {
    final history = History(initial)
      ..edit(edited)
      ..edit(changed);
    final journal = RevisionJournal();
    journal.named[changed] = 'Launch';
    history
      ..undo()
      ..undo()
      ..edit(initial.write(file, {'title': 'Snow'}));
    final copy = RevisionJournal();
    final result = copy.restore(history.current, journal.encode(history));
    expect(result.versions.length, 2);
    expect(result.canRedo, isFalse);
    expect(copy.named.values.single, 'Launch');
    expect(copy.named.keys.single.files, changed.files);
    expect(result.versions.contains(copy.named.keys.single), isFalse);
  });
  test('rejects stale journals and corrupted bytes before adopting labels', () {
    final journal = RevisionJournal();
    journal.named[initial] = 'Test';
    final data = journal.encode(History(initial)..edit(edited));
    final copy = RevisionJournal();
    expect(() => copy.restore(initial, data), throwsFormatException);
    final doc = jsonDecode(data);
    doc['objects'][doc['objects'].keys.single] = 'AAAA';
    expect(() => copy.restore(edited, jsonEncode(doc)), throwsFormatException);
    expect(copy.named, isEmpty);
  });
  test('a dimension rename and repeated binary edits round trip', () {
    final renamed = Pack('ice', {
      'dimensions/ice.json': initial.files[file]!,
      asset: initial.files[asset]!,
    });
    final history = History(initial)
      ..edit(renamed)
      ..edit(renamed.write(asset, Uint8List(8)))
      ..edit(renamed);
    final copy = RevisionJournal().restore(
      renamed,
      RevisionJournal().encode(history),
    );
    expect(copy.versions.first.key, 'frost');
    expect(copy.versions[2].files[asset], Uint8List(8));
    expect(copy.versions[1].files[asset], same(copy.current.files[asset]));
    expect(copy.versions.first.files, initial.files);
  });
}
