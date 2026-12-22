import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:arcane_ui_jaspr/arcane_ui_jaspr.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/samples.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/direct.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/surface.dart';

import 'mojang_web.dart';
import 'surface.dart';
import 'region_download.dart';
import 'region_window.dart';
import 'texture_cache.dart';

import 'package:jaspr/client.dart';
import 'package:web/web.dart' as web;

@JS('irisCheckpoint')
external set irisCheckpoint(JSFunction callback);

@JS('irisShapes')
external String get shapeData;
@JS('irisNoise')
external String get noiseData;
@JS('irisRegistry')
external String get registryData;
@JS('irisLandscapes')
external String get landscapeData;
@JS('irisSamples')
external String get sampleData;
@JS('irisSchemas')
external String get schemaData;

Future<void> main() async {
  Jaspr.initializeApp();
  final host = Browser();
  Map<String, Uint8List> images = const <String, Uint8List>{};
  String label = 'Minecraft ${MojangAssets.studioVersion}';
  try {
    images = Atlas.blockImages(await fileTextures(
      host, MojangAssets.studioVersion, browserBlockTextures,
    ));
  } catch (error) {
    web.console.warn('Mojang block textures unavailable: $error'.toJS);
    label = 'Textures offline · Reconnect and reload to restore Minecraft textures';
  }
  Map<String, String> models = const {};
  if (images.isNotEmpty) {
    try {
      models = await browserModels(host);
    } catch (error) {
      web.console.warn('Using bundled shapes: $error'.toJS);
    }
  }
  runApp(
    ArcaneApp(
      slots: webSlots()
        ..registerLayout(paneSlot,(pane,render)=>BrowserPane(pane.window as BrowserPaneWindow,render(pane.child)))
        ..registerLayout(editorTabSlot, (tab, render) =>
            browserEditorTab(tab, render(tab.child)))
        ..register(surfaceSlot, BrowserSurface.new)
        ..register(terrainSlot, BrowserTerrain.new),
      child: Studio(
        Atlas(base64Decode(shapeData), images, sourceLabel: label, modelFiles: models),
        Schemas(base64Decode(schemaData), base64Decode(registryData)),
        host,
        noise: base64Decode(noiseData),
        catalog: LandscapeCatalog(base64Decode(landscapeData)),
        samples: TerrainSamples(base64Decode(sampleData)),
      ),
    ),
  );
}

@JS('irisRegion')
external JSPromise<JSUint8Array> _region(JSString name);

class Browser extends StudioHost {
  @override
  PaneWindow createPaneWindow() => BrowserPaneWindow();
  @override
  bool get canDetachRegion => true;
  @override
  RegionWindow createRegionWindow() => BrowserRegionWindow();
  @override
  RegionDownload get regionDownload => downloadRegion;

  @override
  Future<Uint8List> sampleRegion(String name) async =>
      (await _region(name.toJS).toDart).toDart;

  JSFunction? _pairingListener;

  @override
  void watchPairing(void Function(String code)? show) {
    if (_pairingListener case final previous?) {
      web.window.removeEventListener('hashchange', previous);
      _pairingListener = null;
    }
    if (show == null) return;
    void review() {
      if (web.window.location.hash != '#connect') return;
      web.window.history.replaceState(
        web.window.history.state,
        '',
        web.window.location.href.split('#').first,
      );
      show('');
    }

    _pairingListener = ((web.Event _) => review()).toJS;
    web.window.addEventListener('hashchange', _pairingListener);
    review();
  }

  @override
  void Function()? get openDesktop =>
      web.window.navigator.platform.startsWith('Mac')
          ? () => web.window.location.assign('iris-studio://connect')
          : null;

  final preference = web.window.matchMedia('(prefers-color-scheme: dark)');
  @override
  bool get systemDark => preference.matches;
  bool get localPreview =>
      web.window.location.protocol == 'file:' &&
      web.document.documentElement?.hasAttribute('data-studio-preview') == true;
  @override
  String? takeCheckpoint() {
    if (!localPreview) return null;
    final storage = web.window.sessionStorage;
    final key = storage.getItem('iris.reload');
    storage.removeItem('iris.reload');
    return key;
  }

  @override
  void focusProjectSearch() {
    // HTML autofocus is processed only once per document.
    web.window.requestAnimationFrame(((num _) {
      final field = web.document.querySelector('input[name="Search files, settings and actions"]');
      if (field is web.HTMLInputElement) field.focus();
    }).toJS);
  }

  Browser() {
    web.window.addEventListener('mouseup', ((web.MouseEvent event) {
      if (event.button != 3 && event.button != 4) return;
      if (onKey?.call(event.button == 3 ? 'MOUSEBACK' : 'MOUSEFORWARD',
          false, false) == true) {
        event.preventDefault();
      }
    }).toJS, true.toJS);
    if (localPreview) irisCheckpoint = (() => onCheckpoint?.call()).toJS;
    preference.addEventListener(
      'change',
      ((web.Event _) {
        onAppearance?.call();
      }).toJS,
    );
    web.window.onKeyDown.listen((event) {
      final key = event.key.toUpperCase();
      if (key != 'ESCAPE' &&
          key != 'ARROWUP' &&
          key != 'ARROWDOWN' &&
          [
            'INPUT',
            'TEXTAREA',
            'SELECT',
          ].contains(web.document.activeElement?.tagName))
        return;
      if (onKey?.call(key, event.ctrlKey || event.metaKey, event.shiftKey) ==
          true)
        event.preventDefault();
    });
  }
  @override
  Future<(int, String)> direct(Uri uri, {String? body, String? bearer}) async {
    final headers = web.Headers();
    if (body != null) headers.set('Content-Type', 'application/json');
    if (bearer != null) headers.set('Authorization', 'Bearer $bearer');
    final stop = web.AbortController();
    final timer = Timer(const Duration(seconds: 95), () => stop.abort());
    try {
      final response = await web.window
          .fetch(
            uri.toString().toJS,
            web.RequestInit(
              method: body == null ? 'GET' : 'POST',
              headers: headers,
              body: body?.toJS,
              credentials: 'omit',
              redirect: 'error',
              cache: 'no-store',
              referrerPolicy: 'no-referrer',
              signal: stop.signal,
            ),
          )
          .toDart;
      return (response.status, await _limited(response, directResponseLimit(uri)));
    } catch (_) {
      stop.abort();
      rethrow;
    } finally {
      timer.cancel();
    }
  }

  // A proxy may drop Content-Length, so the limit applies while reading.
  static Future<String> _limited(web.Response response, int limit) async {
    final reader = response.body?.getReader() as web.ReadableStreamDefaultReader?;
    final bytes = BytesBuilder(copy: false);
    while (reader != null) {
      final part = await reader.read().toDart;
      if (part.done) break;
      bytes.add((part.value as JSUint8Array).toDart);
      if (bytes.length > limit) {
        throw const FormatException('Unexpected Studio response size.');
      }
    }
    return utf8.decode(bytes.takeBytes());
  }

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
      final selected = await files('zip,.iris');
      if (selected.isEmpty) return null;
      final file = selected.single;
      return Pack.unzip(await bytes(file), filename: file.name);
    }
    final selected = await files('', folder: true);
    if (selected.isEmpty) return null;
    final input = <String, Uint8List>{};
    for (final f in selected) {
      if (f.webkitRelativePath.split('/').contains('.git')) continue;
      checkPath(f.webkitRelativePath);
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
    final request = web.window.indexedDB.open('iris-studio', 2);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains('drafts'))
        db.createObjectStore('drafts');
      if (!db.objectStoreNames.contains('files')) db.createObjectStore('files');
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      db.onversionchange = ((web.Event _) => db.close()).toJS;
      ready.complete(db);
    }).toJS;
    request.onerror = ((web.Event _) => ready.completeError(
      StateError('Draft storage unavailable'),
    )).toJS;
    return ready.future;
  }

  // Files and the manifest commit together. A single property edit writes only
  // that file. Keeping the old archive reader allows opening earlier drafts.
  String? _loadedId;
  Pack? _previous;
  static web.IDBKeyRange _range(String id) =>
      web.IDBKeyRange.bound('$id/'.toJS, '${id}0'.toJS, false, true);

  Future<void> _complete(web.IDBTransaction tx) {
    final result = Completer<void>();
    tx.oncomplete = ((web.Event _) => result.complete()).toJS;
    tx.onabort = ((web.Event _) => result.completeError(
      StateError(tx.error?.message ?? 'Could not commit the draft'),
    )).toJS;
    return result.future;
  }

  @override
  Future<void> saveDraft(String key, Pack pack) async {
    final database = await db;
    final old = key == _loadedId ? _previous : null;
    final tx = database.transaction(
      ['drafts'.toJS, 'files'.toJS].toJS,
      'readwrite',
    );
    final done = _complete(tx);
    final store = tx.objectStore('files');
    try {
      if (old == null) {
        store.delete(_range(key));
      } else {
        for (final path in old.files.keys) {
          if (!pack.files.containsKey(path)) store.delete('$key/$path'.toJS);
        }
      }
      for (final entry in pack.files.entries) {
        if (old?.files[entry.key] == entry.value) continue;
        final data = entry.value;
        final compact = data.buffer.lengthInBytes == data.length
            ? data
            : Uint8List.fromList(data);
        store.put(compact.toJS, '$key/${entry.key}'.toJS);
      }
      tx.objectStore('drafts').put('files:${pack.key}'.toJS, key.toJS);
    } catch (_) {
      tx.abort();
      await done;
      rethrow;
    }
    await done;
    _previous = pack;
    _loadedId = key;
  }

  @override
  Future<Pack> loadDraft(String key) async {
    final database = await db;
    final tx = database.transaction(
      ['drafts'.toJS, 'files'.toJS].toJS,
      'readonly',
    );
    final done = _complete(tx);
    final manifest = tx.objectStore('drafts').get(key.toJS);
    final store = tx.objectStore('files');
    final names = store.getAllKeys(_range(key));
    final values = store.getAll(_range(key));
    await done;
    final descriptor = (manifest.result as JSString?)?.toDart;
    if (descriptor == null) throw StateError('Draft is missing');
    if (!descriptor.startsWith('files:')) return Pack.fromDraft(descriptor);
    final keys = (names.result as JSArray<JSString>).toDart;
    final data = (values.result as JSArray<JSUint8Array>).toDart;
    final pack = Pack(descriptor.substring(6), {
      for (final (i, name) in keys.indexed)
        name.toDart.substring(key.length + 1): data[i].toDart,
    });
    if (!pack.files.containsKey(pack.dimension))
      throw StateError('Draft dimension is missing');
    _previous = pack;
    _loadedId = key;
    return pack;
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
