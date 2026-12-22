import 'atlas.dart';
import 'pack.dart';
import 'resources.dart';
import 'terrain_source.dart';

/// The inspector and the generation trial consume the very same placement.
/// Focusing the terrain is private to the preview, never to the exported pack.
class ObjectPlacement {
  final Pack draft;
  final String owner;
  final int index;
  late final Pack preview = terrainSource(draft, owner);

  ObjectPlacement._(this.draft, this.owner, this.index);

  factory ObjectPlacement(
    Pack source,
    String owner,
    String key, {
    required double chance,
    required int density,
    required String mode,
    int shift = 0,
    int separation = 0,
    bool underwater = false,
    bool onwater = false,
    bool waterloggable = false,
  }) {
    if (!source.files.containsKey(owner) ||
        !const {'biomes', 'regions'}.contains(owner.split('/').first)) {
      throw const FormatException('Choose a biome or region.');
    }
    final object = targetPath('objects', key);
    if (object == null || !source.files.containsKey(object)) {
      throw FormatException('Missing object $key.');
    }
    if (key.contains('#')) {
      final variant = int.tryParse(key.substring(key.indexOf('#') + 1));
      final variants = object.startsWith('procedural/')
          ? source.read(object)['variants'] ?? 6
          : 0;
      if (variants is! int ||
          variant == null ||
          variant < 0 ||
          variant >= variants ||
          variant >= 64) {
        throw FormatException('Unknown variant $key.');
      }
    }
    if (!chance.isFinite || chance < 0 || chance > 1) {
      throw const FormatException('Chance must be between 0 and 1.');
    }
    if (density < 1 || density > 2147483647) {
      throw const FormatException('Density must be a positive whole number.');
    }
    if (separation < 0 || separation > 128) {
      throw const FormatException('Spacing must be between 0 and 128 blocks.');
    }
    if (shift.abs() > 128) {
      throw const FormatException(
        'Y offset must be between −128 and 128 blocks.',
      );
    }
    if (underwater && onwater) {
      throw const FormatException('Choose either the surface or the bed.');
    }
    final root = source.read(owner);
    final list = root.putIfAbsent('objects', () => <dynamic>[]);
    if (list is! List) {
      throw const FormatException(
        'Open the target’s objects setting to edit its placement format.',
      );
    }
    final Json row = {
      'place': [key],
      'chance': chance,
      if (separation == 0) 'density': density else 'separation': separation,
      'mode': mode,
      if (mode == 'CEILING_HANG') ...{
        'carvingSupport': 'CARVING_ONLY',
        'caveAnchorMode': 'CEILING',
      },
      if (shift != 0) 'translate': {'y': shift},
      if (underwater) 'underwater': true,
      if (onwater) 'onwater': true,
      if (waterloggable) 'waterloggable': true,
    };
    list.add(row);
    return ObjectPlacement._(source.write(owner, root), owner, list.length - 1);
  }
}
