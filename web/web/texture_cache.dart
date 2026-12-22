import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/entity_textures.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'mojang_web.dart';
import 'package:web/web.dart' as web;

@JS('irisPreviewBlocks')
external JSObject? get _previewBlocks;

@JS('irisPreviewModels')
external String? get _previewModels;

Future<Map<String, String>> browserModels(StudioHost host) async {
  if (web.window.location.protocol != 'file:') {
    return (await browserAssets).previewModels();
  }
  if (web.document.documentElement?.hasAttribute('data-studio-preview') == true) {
    final local = _previewModels;
    if (local != null) return MojangAssets.decodeModels(base64Decode(local));
    if (_previewBlocks != null) return const {};
  }
  const key = 'minecraft-models/${MojangAssets.studioVersion}';
  try {
    final cached = await host.read(key);
    if (cached != null) return MojangAssets.decodeModels(base64Decode(cached));
  } catch (_) {
    // Retry through the client directory if the local record is damaged.
  }
  final models = await (await browserAssets).blockModels();
  if (models.isNotEmpty) {
    try {
      await host.write(key, base64Encode(MojangAssets.encodeModels(models)));
    } catch (_) {
      // Storage can be disabled for local pages.
    }
  }
  return models;
}

/// File URLs cannot reliably store HTTP responses in Cache Storage. Keep
/// one complete set of block PNGs per version next to local preferences in
/// IndexedDB. These keys never enter the project manifest or ZIP.
Future<Map<String, Uint8List>> fileTextures(
  StudioHost host,
  String version,
  Future<Map<String, Uint8List>> Function() fetch,
) async {
  if (web.window.location.protocol != 'file:') return fetch();
  const prefix = MojangAssets.blocks;
  const textures = 'assets/minecraft/textures/';
  final key = 'minecraft-blocks/$version';
  Map<String, Uint8List> decode(Map images) => {
    for (final entry in images.entries)
      if (entityFiles.contains('$textures${entry.key}'))
        '$textures${entry.key}': base64Decode(entry.value as String)
      else if (!(entry.key as String).contains('/'))
        '$prefix${entry.key}': base64Decode(entry.value as String),
  };

  if (web.document.documentElement?.hasAttribute('data-studio-preview') ==
      true) {
    final local = _previewBlocks?.dartify() as Map?;
    if (local != null) return decode(local);
  }
  final images = <String, Uint8List>{};
  try {
    final cached = await host.read(key);
    if (cached != null) images.addAll(decode(jsonDecode(cached) as Map));
  } catch (_) {
    // A blocked or damaged cache must not prevent a fresh download.
  }
  if (images.isEmpty) {
    images.addAll(await fetch());
  } else {
    final missing = entityFiles.where((path) => !images.containsKey(path));
    if (missing.isEmpty) return images;
    try {
      // Upgrade older IndexedDB records without fetching the block set again.
      images.addAll(await (await browserAssets).fetch(missing));
    } catch (_) {
      return images;
    }
  }
  try {
    await host.write(
      key,
      jsonEncode({
        for (final entry in images.entries)
          if (entry.key.startsWith(prefix))
            entry.key.substring(prefix.length): base64Encode(entry.value)
          else if (entityFiles.contains(entry.key))
            entry.key.substring(textures.length): base64Encode(entry.value),
      }),
    );
  } catch (_) {
    // Private browsing can disallow IndexedDB. The current session still works.
  }
  return images;
}
