import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:arcane_ui_jaspr/arcane_ui_jaspr.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:jaspr/client.dart';
import 'package:web/web.dart' as web;

@JS('volmitAtlas')
external String get atlasData;
@JS('irisRegistry')
external String get registryData;
@JS('irisSchemas')
external String get schemaData;

void main() {
  Jaspr.initializeApp();
  runApp(
    ArcaneApp(
      child: Studio(
        Atlas(base64Decode(atlasData)),
        Schemas(base64Decode(schemaData), base64Decode(registryData)),
        Browser(),
      ),
    ),
  );
}

class Browser extends StudioHost {
  Future<List<web.File>> files(String extension, {bool folder = false}) {
    final result = Completer<List<web.File>>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..webkitdirectory = folder
      ..accept = folder ? '' : '.$extension';
    input.addEventListener(
      'cancel',
      ((web.Event _) => result.complete([])).toJS,
    );
    input.onChange.first.then((_) {
      final list = input.files!;
      result.complete([for (var i = 0; i < list.length; i++) list.item(i)!]);
    });
    input.click();
    return result.future;
  }

  Future<Uint8List> bytes(web.File file) async =>
      (await file.arrayBuffer().toDart).toDart.asUint8List();

  @override
  Future<Uint8List?> pick(String extension) async {
    final selected = await files(extension);
    return selected.isEmpty ? null : bytes(selected.single);
  }

  @override
  Future<Pack?> open({bool folder = false}) async {
    if (!folder) {
      final data = await pick('zip');
      return data == null ? null : Pack.unzip(data);
    }
    final selected = await files('', folder: true);
    if (selected.isEmpty) return null;
    final input = <String, Uint8List>{};
    for (final f in selected) {
      if (!f.webkitRelativePath.split('/').contains('.git'))
        input[f.webkitRelativePath] = await bytes(f);
    }
    return Pack.open(input);
  }

  @override
  Future<bool> save(String name, Uint8List data) async {
    final url = web.URL.createObjectURL(web.Blob([data.toJS].toJS));
    web.HTMLAnchorElement()
      ..href = url
      ..download = name
      ..click();
    Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
    return true;
  }

  // Packs routinely exceed the localStorage quota. Wait for transaction
  // completion to catch quota failures before publishing a draft ID.
  late final Future<web.IDBDatabase> db = _connect();
  Future<web.IDBDatabase> _connect() {
    final ready = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open('iris-studio', 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore('drafts');
    }).toJS;
    request.onsuccess = ((web.Event _) => ready.complete(
      request.result as web.IDBDatabase,
    )).toJS;
    request.onerror = ((web.Event _) => ready.completeError(
      StateError('Draft storage unavailable'),
    )).toJS;
    return ready.future;
  }

  Future<String?> _draft(String key, [String? value]) async {
    final database = await db;
    final done = Completer<String?>();
    final transaction = database.transaction(
      'drafts'.toJS,
      value == null ? 'readonly' : 'readwrite',
    );
    final store = transaction.objectStore('drafts');
    final request = value == null
        ? store.get(key.toJS)
        : store.put(value.toJS, key.toJS);
    transaction.oncomplete = ((web.Event _) {
      done.complete(
        value == null ? (request.result as JSString?)?.toDart : null,
      );
    }).toJS;
    transaction.onabort = ((web.Event _) => done.completeError(
      StateError('Draft transaction failed'),
    )).toJS;
    return done.future;
  }

  @override
  Future<String?> read(String key) => _draft(key);
  @override
  Future<void> write(String key, String value) async {
    await _draft(key, value);
  }
}
