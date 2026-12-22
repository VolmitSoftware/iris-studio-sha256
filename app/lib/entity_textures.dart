/// Block entities use separate texture sheets. Only request those used by
/// the static block preview, never a player's profile or a custom skin.
const entityPrefix = 'assets/minecraft/textures/entity/';

const dyeColors = <String, int>{
  'white': 0xf9fffe,
  'orange': 0xf9801d,
  'magenta': 0xc74ebd,
  'light_blue': 0x3ab3da,
  'yellow': 0xfed83d,
  'lime': 0x80c71f,
  'pink': 0xf38baa,
  'gray': 0x474f52,
  'light_gray': 0x9d9d97,
  'cyan': 0x169c9c,
  'purple': 0x8932b8,
  'blue': 0x3c44aa,
  'brown': 0x835432,
  'green': 0x5e7c16,
  'red': 0xb02e26,
  'black': 0x1d1d21,
};

const chestSheets = {
  'chest': 'normal',
  'trapped_chest': 'trapped',
  'ender_chest': 'ender',
  'copper_chest': 'copper',
  'exposed_copper_chest': 'copper_exposed',
  'weathered_copper_chest': 'copper_weathered',
  'oxidized_copper_chest': 'copper_oxidized',
};

const headSheets = {
  'skeleton_skull': 'skeleton/skeleton',
  'wither_skeleton_skull': 'skeleton/wither_skeleton',
  'zombie_head': 'zombie/zombie',
  'creeper_head': 'creeper/creeper',
  'player_head': 'player/wide/steve',
  'piglin_head': 'piglin/piglin',
  'dragon_head': 'enderdragon/dragon',
};

const statueSheets = {
  'copper_golem_statue': 'copper_golem/copper_golem',
  'exposed_copper_golem_statue': 'copper_golem/copper_golem_exposed',
  'weathered_copper_golem_statue': 'copper_golem/copper_golem_weathered',
  'oxidized_copper_golem_statue': 'copper_golem/copper_golem_oxidized',
};

final entitySheets = <String>{
  for (final name in chestSheets.values) ...[
    'chest/$name',
    if (name != 'ender') ...['chest/${name}_left', 'chest/${name}_right'],
  ],
  'shulker/shulker',
  for (final dye in dyeColors.keys) 'shulker/shulker_$dye',
  'conduit/base',
  'end_portal/end_portal',
  'banner/banner_base',
  'decorated_pot/decorated_pot_side',
  'decorated_pot/decorated_pot_base',
  ...headSheets.values,
  ...statueSheets.values,
};

final entityFiles = {
  for (final sheet in entitySheets) '$entityPrefix$sheet.png',
};

const wideEntityFiles = {
  '${entityPrefix}conduit/base.png',
  '${entityPrefix}skeleton/skeleton.png',
  '${entityPrefix}skeleton/wither_skeleton.png',
  '${entityPrefix}creeper/creeper.png',
};
