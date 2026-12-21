part of 'pack.dart';

/// SnippetFolder.keyOf accepts both snippet/range/hills and snippet/hills.
/// The Iris loader adds the suffix, even if the reference contains a dot.
String? snippetFile(String type, String reference) {
  if (!reference.startsWith('snippet/')) return null;
  final name = reference.startsWith('$type/')
      ? reference.substring(type.length + 1)
      : reference.substring('snippet/'.length);
  if (name.isEmpty ||
      name.split('/').any((p) => p.isEmpty || p == '.' || p == '..')) {
    return null;
  }
  return '$type/$name.json';
}

/// World coordinates use an exclusive ceiling. The logical height is a
/// distance from the floor, while fluidHeight is an absolute world Y.
class WorldHeight {
  final int floor, ceiling, logical, sea;
  final String? rangeError, logicalError;
  const WorldHeight(
    this.floor,
    this.ceiling,
    this.logical,
    this.sea, {
    this.rangeError,
    this.logicalError,
  });

  factory WorldHeight.read(Json doc, [Pack? pack]) {
    final configured = doc.containsKey('dimensionHeight');
    final raw = doc['dimensionHeight'];
    Json? range = raw is Json ? raw : null;
    if (raw is String && pack != null) {
      final path = snippetFile('snippet/range', raw);
      if (path != null && pack.files.containsKey(path)) {
        try {
          range = pack.read(path);
        } on FormatException {
          // Surface a broken link on the dimension as well as the file.
        }
      }
    }
    String? rangeError;
    if (configured && range == null) {
      rangeError = 'dimensionHeight needs a range or a readable range snippet.';
    }
    num? number(dynamic value) {
      final n = value is num ? value : num.tryParse('$value');
      return n != null && n.isFinite ? n : null;
    }

    int endpoint(String key, int fallback) {
      final value = range?[key];
      if (value == null) return fallback;
      final n = number(value);
      if (n == null) {
        rangeError ??= 'dimensionHeight.$key must be a finite number.';
        return fallback;
      }
      // PackDimensionValidator casts each IrisRange double to a Java int.
      return n.clamp(-2147483648, 2147483647).toInt();
    }

    // An absent dimensionHeight uses IrisDimension's initializer. A partial
    // object (including a snippet) inherits IrisRange's own field defaults.
    final floor = endpoint('min', range == null ? -64 : 16);
    final ceiling = endpoint('max', range == null ? 320 : 32);
    final logical = number(doc['logicalHeight'] ?? 256);
    final valid =
        logical != null &&
        logical == logical.truncateToDouble() &&
        logical >= -2147483648 &&
        logical <= 2147483647;
    return WorldHeight(
      floor,
      ceiling,
      valid ? logical.toInt() : 256,
      number(doc['fluidHeight'])?.clamp(-2147483648, 2147483647).toInt() ?? 63,
      rangeError: rangeError,
      logicalError: valid ? null : 'logicalHeight must be a whole number.',
    );
  }

  int get span => ceiling - floor;
  int get minSea => floor.clamp(0, 1025);
  int get maxSea => (ceiling - 1).clamp(-1, 1024);
  String? get boundsIssue {
    if (rangeError != null) return rangeError;
    if (floor < -2032 || floor > 2031 || floor % 16 != 0) {
      return 'Choose a floor from −2032 to 2031 in steps of 16.';
    }
    if (span < 16 || span > 4064 || span % 16 != 0) {
      return 'Choose a height of 16 to 4064 blocks in steps of 16.';
    }
    return null;
  }

  String? get issue =>
      boundsIssue ??
      logicalError ??
      (logical < 0 || logical > span
          ? 'logicalHeight must be between 0 and $span blocks.'
          : null);

  /// Preserve unknown inline fields and the original snippet reference when
  /// only changing sea level or logical height.
  void apply(Json doc, WorldHeight previous) {
    if (issue case final message?) throw FormatException(message);
    if (previous.boundsIssue != null ||
        floor != previous.floor ||
        ceiling != previous.ceiling) {
      final raw = doc['dimensionHeight'];
      doc['dimensionHeight'] = <String, dynamic>{
        if (raw is Json) ...raw,
        'min': floor,
        'max': ceiling,
      };
    }
    if (previous.logicalError != null || logical != previous.logical) {
      doc['logicalHeight'] = logical;
    }
    if (sea != previous.sea) doc['fluidHeight'] = sea;
  }
}
