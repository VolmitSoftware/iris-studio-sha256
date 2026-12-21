part of 'creation.dart';

/// The presets write ordinary resources. Only foundation-specific features
/// belong here. A change of landscape never depends on a remote template.
extension WorldProfile on Foundation {
  List<String> get habitats => switch (this) {
    Foundation.blank || Foundation.sandbox => [],
    Foundation.overworld => ['orchards', 'redwoods'],
    Foundation.standard => [
      'orchards',
      'redwoods',
      'marsh',
      'summits',
      'rainforest',
    ],
    Foundation.continental => ['summits', 'redwoods', 'mesas', 'marsh'],
    Foundation.islands => ['reefs', 'rainforest', 'marsh'],
    Foundation.tropical => ['rainforest', 'reefs', 'caldera', 'marsh'],
    Foundation.cavernous => ['fungi', 'geodes', 'glass'],
    Foundation.underworld => ['embers', 'souls', 'warped', 'basalt'],
    Foundation.fantasy => ['orchid', 'needles', 'glass', 'geodes'],
    Foundation.frozen => ['rime', 'taiga'],
    Foundation.desert => ['dunes', 'mesas'],
    Foundation.volcanic => ['caldera', 'glass'],
    Foundation.skylands => ['needles', 'orchid'],
  };
  String get summary => switch (this) {
    Foundation.blank => 'Four starter resources',
    Foundation.overworld => 'Orchards and redwood foothills',
    Foundation.standard => 'Five climates and carved valleys',
    Foundation.continental => 'Large landmasses and long coasts',
    Foundation.islands => 'Sandy islands and deep ocean',
    Foundation.skylands => 'Floating meadows over low hills',
    Foundation.cavernous => 'Pillar halls and a vaulted roof',
    Foundation.volcanic => 'Basalt ridges and lava basins',
    Foundation.frozen => 'Glaciers and packed ice',
    Foundation.tropical => 'Jungle canopy and warm shores',
    Foundation.desert => 'Sand dunes over sandstone',
    Foundation.fantasy => 'Pink trees, ledges and spires',
    Foundation.underworld => 'Emberbark, soul glass and lava',
    Foundation.sandbox => 'Level building ground',
  };
  bool get roof =>
      this == Foundation.cavernous || this == Foundation.underworld;
  bool get hasCoast => const [
    Foundation.standard,
    Foundation.continental,
    Foundation.tropical,
    Foundation.islands,
    Foundation.frozen,
    Foundation.underworld,
    Foundation.volcanic,
  ].contains(this);
  double get chance => switch (this) {
    Foundation.islands => .31,
    Foundation.skylands || Foundation.sandbox || Foundation.cavernous => 1,
    Foundation.desert => .94,
    Foundation.underworld => .54,
    Foundation.continental => .83,
    Foundation.tropical => .57,
    _ => .68,
  };
  double get scale => switch (this) {
    Foundation.continental => 2.6,
    Foundation.islands => .48,
    Foundation.fantasy => 1.6,
    Foundation.tropical => .81,
    _ => 1,
  };
  int get sea => this == Foundation.underworld ? 36 : 63;
  bool get caves =>
      roof ||
      const [
        Foundation.standard,
        Foundation.volcanic,
        Foundation.desert,
        Foundation.frozen,
        Foundation.fantasy,
        Foundation.tropical,
        Foundation.continental,
        Foundation.islands,
      ].contains(this);
  String get cave => switch (this) {
    Foundation.volcanic || Foundation.underworld => 'Magma tubes',
    Foundation.cavernous => 'Fungal caverns',
    _ => 'Pillar halls',
  };
  bool get trees => const [
    Foundation.tropical,
    Foundation.fantasy,
    Foundation.standard,
  ].contains(this);
  int get treeHeight => this == Foundation.tropical
      ? 16
      : this == Foundation.fantasy
      ? 12
      : 8;
  String get trunk => this == Foundation.tropical
      ? 'jungle_log'
      : this == Foundation.fantasy
      ? 'cherry_log'
      : 'oak_log';
  String get leaves => this == Foundation.tropical
      ? 'jungle_leaves'
      : this == Foundation.fantasy
      ? 'cherry_leaves'
      : 'oak_leaves';
  double get rainfall => this == Foundation.tropical
      ? 1.56
      : this == Foundation.desert
      ? .12
      : 1;
  bool get rivers =>
      this == Foundation.standard ||
      this == Foundation.tropical ||
      this == Foundation.continental;
  String get environment => this == Foundation.underworld ? 'NETHER' : 'NORMAL';
  String get fluid =>
      this == Foundation.underworld || this == Foundation.volcanic
      ? 'lava'
      : 'water';
  String get rock => switch (this) {
    Foundation.underworld => 'netherrack',
    Foundation.desert => 'sandstone',
    Foundation.volcanic => 'blackstone',
    Foundation.cavernous => 'deepslate',
    Foundation.fantasy => 'calcite',
    _ => 'stone',
  };
  String? get noise => switch (this) {
    Foundation.desert => 'Dunes',
    Foundation.volcanic || Foundation.frozen => 'Ridges',
    Foundation.continental => 'Continents',
    Foundation.fantasy => 'Eroded cliffs',
    _ => null,
  };
  String? get layers => switch (this) {
    Foundation.desert || Foundation.islands => 'Sandstone',
    Foundation.volcanic => 'Volcanic stone',
    Foundation.frozen => 'Glacial shelf',
    Foundation.tropical || Foundation.standard => 'Forest floor',
    Foundation.cavernous => 'Sedimentary rock',
    _ => null,
  };
  List<Json> strata(String visible, Map<String, String> states) {
    final head = Creation.palette(visible, states);
    if (layers == null) return [head];
    final stack = materialLayers(layers!);
    if (visible != surface ||
        states.isNotEmpty ||
        stack.first['palette'][0]['block'] != 'minecraft:$visible') {
      stack[0] = {...stack[0], ...head};
    }
    return stack;
  }

  List<Json> get decorations => switch (this) {
    Foundation.tropical => [
      {'chance': .15, ...Creation.palette('fern')},
      {'chance': .07, ...Creation.palette('jungle_sapling')},
    ],
    Foundation.fantasy => [
      {'chance': .09, ...Creation.palette('allium')},
    ],
    Foundation.standard => [
      {'chance': .19, ...Creation.palette('short_grass')},
    ],
    Foundation.underworld => [
      {'chance': .12, ...Creation.palette('crimson_roots')},
    ],
    Foundation.cavernous => [
      {'chance': .07, ...Creation.palette('red_mushroom')},
    ],
    _ => [],
  };
  Json get biomeFeatures => {
    if (this == Foundation.fantasy || this == Foundation.volcanic)
      'terrain3D': {
        'enabled': true,
        'amplitude': this == Foundation.fantasy ? 36 : 16,
        'horizontalScale': 72,
        'verticalScale': 19,
        'crackDepth': this == Foundation.fantasy ? 7 : 24,
        'crackWidth': 3,
        'minimumSlope': .075,
        'fluidClearance': 6,
      },
    if (this == Foundation.frozen) 'iceCrevasseChance': .07,
  };
}

extension StarterWorld on Creation {
  List<String> assigned(String region, int i, List<String> land) {
    final selected = assignments[region]?.where(land.contains).toList();
    if (selected != null && selected.isNotEmpty) return selected;
    return i == 0 ? land : [land[i % land.length]];
  }

  Json get floating => {
    'biome': 'starter',
    'footprintStyle': {'style': 'SIMPLEX', 'zoom': 1.65},
    'footprintThreshold': footprint,
    'altitudeStyle': {'style': 'SIMPLEX', 'zoom': 8},
    'minHeightAboveSurface': skyBottom,
    'maxHeightAboveSurface': skyTop,
    'bottomDepthMin': 7,
    'bottomDepthMax': 24,
    'maxTopHeight': 19,
    'topShapeMode': 'NOISE',
    'topShapeStyle': {'style': 'SIMPLEX', 'zoom': 1.6},
    'edgeTaperWidth': 9,
  };

  Json seaBiome(String generator) {
    final lava = fluid == 'lava', cold = base == Foundation.frozen;
    final target = lava
        ? 'nether_wastes'
        : cold
        ? 'frozen_ocean'
        : base == Foundation.tropical
        ? 'warm_ocean'
        : 'deep_ocean';
    return {
      'name': lava ? 'Lava basin' : 'Ocean',
      'color': lava ? '#CD522B' : '#385D9E',
      'derivative': 'minecraft:$target',
      'vanillaDerivative': 'minecraft:$target',
      'generators': [
        {'generator': generator, 'min': -38, 'max': -5},
      ],
      'layers': lava
          ? materialLayers('Volcanic stone')
          : materialLayers('Reef bed'),
    };
  }

  Json shoreBiome(String generator) {
    final lava = fluid == 'lava', cold = base == Foundation.frozen;
    final target = lava
        ? 'basalt_deltas'
        : cold
        ? 'snowy_beach'
        : 'beach';
    return {
      'name': lava ? 'Basalt margin' : 'Shore',
      'color': lava ? '#815C58' : '#E4C88D',
      'derivative': 'minecraft:$target',
      'vanillaDerivative': 'minecraft:$target',
      'generators': [
        {'generator': generator, 'min': -1, 'max': 2},
      ],
      'layers': materialLayers(
        lava
            ? 'Volcanic stone'
            : cold
            ? 'Glacial shelf'
            : 'Sandstone',
      ),
    };
  }
}
