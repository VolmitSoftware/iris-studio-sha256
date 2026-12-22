import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';

/// StudioNoise closes its IrisData before each ready message. Its next
/// request can safely replace just the changed files in this private tree.
/// A worker never points its lazy Java readers at a mutable author folder.
class FieldInputs {
  final String root;
  Pack? _previous;
  FieldInputs(this.root);

  Future<void> prepare(Pack pack, Report? report) async {
    if (identical(_previous, pack)) return;
    final old = _previous?.files ?? const <String, Uint8List>{};
    final changes = {
      for (final e in pack.files.entries)
        if (!identical(old[e.key], e.value)) e.key: e.value,
    };
    final removed = old.keys.where((k) => !pack.files.containsKey(k)).toList();
    if (changes.isNotEmpty || removed.isNotEmpty) {
      // Cached style data is valid only for this exact set of linked files.
      final cache = Directory('$root/.cache');
      if (await cache.exists()) await cache.delete(recursive: true);
      final result = await _sync(root, changes, {}, {}, removed);
      report?.call(
        'Wrote ${result.written} · Reused ${pack.files.length - result.written} field inputs',
        1,
      );
    }
    _previous = pack;
  }
}

/// Java takes its own private working snapshot during openWorkspace. Keep
/// one input tree between calls and hold the lease only until Iris has read
/// it. Concurrent map, window and region jobs never see half an edit.
class PreviewInputs {
  Future<void> _available = Future.value();
  Directory? _root;
  Pack? _previous;
  final _originals = Expando<String>();
  final _linked = <String, String>{};

  void reference(Uint8List data, String path) {
    if (!Platform.isWindows) _originals[data] = path;
  }

  Future<void> prepare(
    Pack pack,
    String target,
    Future<void> released,
    void Function() check,
    Report? report,
  ) async {
    final prior = _available;
    final done = Completer<void>();
    _available = done.future;
    await prior;
    try {
      check();
      final root = _root ??= await Directory.systemTemp.createTemp(
        'iris-input-',
      );
      final old = _previous?.files ?? const <String, Uint8List>{};
      final removed = old.keys
          .where((k) => !pack.files.containsKey(k))
          .toList();
      final changes = <String, Uint8List>{};
      final sources = <String, String>{};
      for (final entry in pack.files.entries) {
        final key = entry.key;
        if (identical(old[key], entry.value) && !_linked.containsKey(key)) {
          continue;
        }
        changes[key] = entry.value;
        final path = _originals[entry.value];
        if (path != null) sources[key] = path;
      }
      if (changes.isNotEmpty || removed.isNotEmpty) {
        final total = changes.length - sources.length;
        report?.call(
          total == 0
              ? 'Checking local references'
              : 'Preparing $total ${total == 1 ? "file" : "files"}',
          0,
        );
        final linked = Map.of(_linked);
        final result = await _sync(
          root.path,
          changes,
          sources,
          linked,
          removed,
        );
        _previous = pack;
        _linked
          ..clear()
          ..addAll(result.links);
        report?.call(
          'Wrote ${result.written} · Referenced ${pack.files.length - result.written}',
          1,
        );
      } else {
        report?.call('Reusing ${pack.files.length} files', 1);
      }
      check();
      if (Platform.isWindows) {
        // Directory links can require elevated privileges on Windows.
        await Directory(root.path).rename(target);
        _root = null;
        _previous = null;
      } else {
        await Link(target).create(root.path);
      }
      done.complete(released);
    } catch (error) {
      if (error is! PreviewCancelled) await _clear();
      rethrow;
    } finally {
      if (!done.isCompleted) done.complete();
    }
  }

  Future<void> _clear() async {
    final root = _root;
    _root = null;
    _previous = null;
    _linked.clear();
    if (root != null && await root.exists()) await root.delete(recursive: true);
  }

  Future<void> clear() => _available = _available.then((_) => _clear());
}

// Run filesystem work off the UI isolate. Only dirty bytes cross the port
// for archive-backed projects. A link is always unlinked before replacement.
Future<({Map<String, String> links, int written})> _sync(
  String root,
  Map<String, Uint8List> changes,
  Map<String, String> sources,
  Map<String, String> links,
  List<String> removed,
) => Isolate.run(() {
  void remove(String key) {
    final path = '$root/$key';
    if (links.remove(key) != null) {
      Link(path).deleteSync();
    } else {
      File(path).deleteSync();
    }
    var parent = File(path).parent;
    while (parent.path != root && parent.listSync(followLinks: false).isEmpty) {
      parent.deleteSync();
      parent = parent.parent;
    }
  }

  for (final key in removed) {
    remove(key);
  }
  int written = 0;
  final directories = <String>{};
  for (final entry in changes.entries) {
    final key = entry.key, data = entry.value;
    final dest = File('$root/$key');
    final path = sources[key];
    final reference = path != null && _matches(path, data);
    if (reference && links[key] == path) continue;
    if (links.containsKey(key)) {
      Link(dest.path).deleteSync();
      links.remove(key);
    } else if (dest.existsSync()) {
      dest.deleteSync();
    }
    if (directories.add(dest.parent.path)) {
      dest.parent.createSync(recursive: true);
    }
    if (reference) {
      Link(dest.path).createSync(path);
      links[key] = path;
    } else {
      dest.createSync(exclusive: true);
      dest.writeAsBytesSync(data);
      written++;
    }
  }
  return (links: links, written: written);
});

bool _matches(String path, Uint8List expected) {
  try {
    final file = File(path);
    if (file.resolveSymbolicLinksSync() != path ||
        file.lengthSync() != expected.length) {
      return false;
    }
    final bytes = file.readAsBytesSync();
    if (bytes.length != expected.length) return false;
    for (int i = 0; i < bytes.length; i++) {
      if (bytes[i] != expected[i]) return false;
    }
    return true;
  } on FileSystemException {
    return false;
  }
}
