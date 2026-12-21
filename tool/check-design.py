"""Validate the authored resources exported by tool/design.cjs."""
import json
import os
from pathlib import Path
from zipfile import ZipFile

with ZipFile(Path(__file__).resolve().parent.parent / 'build/tools.zip') as archive:
    def read(name):
        return json.loads(archive.read('river-fields/' + name + '.json'))

    biome = read('biomes/starter')
    surface = biome['layers'][0]
    assert surface['maxHeight'] == 3
    assert surface['palette'][0] == {'block': 'minecraft:grass_block', 'weight': 11}
    assert surface['palette'][-1] == {'block': 'minecraft:oak_log', 'data': {'axis': 'x'}}
    assert biome['seaLayers'][0]['palette'][0]['block'] == 'minecraft:sand'
    if model := os.environ.get('IRIS_MODEL'):
        assert archive.read('river-fields/objects/crystal.iob') == Path(model).read_bytes()
        assert biome['objects'][0] == {
            'place': ['crystal'], 'chance': 0.32, 'density': 2, 'mode': 'MAX_HEIGHT',
        }

    recipe = read('procedural/trees/larch')
    assert (recipe['seed'], recipe['variants']) == (922, 4)
    assert recipe['materials'][0] == {'role': 'bark', 'block': 'minecraft:spruce_log'}
    assert recipe['materials'][1]['rules'][0]['face'] == 'UP'
    trunk = recipe['parts'][0]
    assert recipe['rootRole'] == trunk['role'] == 'bark'
    assert trunk['stem']['length'] == [11, 15]  # locked through mutation
    assert len(trunk['stem']['taper']) == 4
    a, b = trunk['children'][-2:]
    assert a['role'] == b['role'] == 'crown'
    assert a['offset']['x'] > 0 > b['offset']['x']
    assert any(p['place'] == ['procedural/trees/larch#2'] for p in biome['objects'])
    band = biome['generators'][0]
    assert band == {'generator': 'flat', 'min': 4, 'max': 54}
    generator = read('generators/flat')
    assert generator['multiplicitive'] and generator['zoom'] == 1.31
    first, second = generator['composite']
    fracture, = first['fracture']
    assert fracture['style']['style'] == 'PERLIN'
    assert (fracture['octaves'], fracture['opacity']) == (3, 0.68)
    assert second['style']['expression'] == 'island'
    assert read('expressions/island')['variables'] == [{'name': 'radius', 'staticValue': 240}]
    mapped = read('image-maps/coast')
    assert mapped['blocksPerPixel'] == 4 and mapped['rotation'] == 'DEG_90'
    assert mapped['minimumHeight'] == 67 and mapped['maximumHeight'] == 124
    assert archive.read('river-fields/images/coast.png')[24:26] == bytes([16, 0])
    bindings = read('dimensions/river-fields')['imageMaps']
    assert bindings[0]['application'] == 'TERRAIN_HEIGHT'
    if 'river-fields/images/shore.png' in archive.namelist():
        folder = Path(__file__).resolve().parent.parent / 'build'
        assert archive.read('river-fields/images/shore.png') == (folder / 'wide.png').read_bytes()
        assert archive.read('river-fields/images/ground.png') == (folder / 'color.png').read_bytes()
        assert bindings[0]['masks'] == [{'map': 'inlet', 'operation': 'SUBTRACT', 'falloff': .24}]
        assert bindings[1] == {'key': 'inlet', 'map': 'shore', 'application': 'MASK'}
        assert bindings[2]['application'] == 'SURFACE_BLOCK'
        assert read('image-maps/ground')['colors'] == {'#3FA24B': 'minecraft:moss_block', '#1859C2': 'minecraft:blue_terracotta'}
    pools = read('caves/pools')
    assert pools['fluidLevel'] == 12 and pools['fluid'] == 'WATER'
    assert pools['cavern']['size'] == 72
    assert pools['cavern']['pillars'] == {'spacing': 19, 'thickness': {'min': 3, 'max': 7}, 'flare': 4}
    dimension = read('dimensions/river-fields')
    assert dimension['caves'] == ['pools'] and dimension['caveMode'] == 'ADD'
    assert dimension['carvingEnabled'] is True
    water = dimension['hydrology']
    assert water['enabled'] and water['density'] == .63
    stream, river, major = water['tiers']
    assert stream['minCatchment'] == 1260 and stream['halfWidth'] == [.7, 3.5]
    assert stream['bankStyle'] == 'TERRACED'
    assert stream['decorators'][0]['chance'] == .24
    assert stream['decorators'][0]['palette'] == [{'block': 'minecraft:sugar_cane'}]
    assert river['name'] == 'river'
    assert major['delta'] == {'channels': 4, 'length': 90, 'spreadDegrees': 47}
    assert water['ponds']['materials']['bed']['palette'] == [{'block': 'minecraft:clay'}]
    assert water['ponds']['seeded']['density'] == 7.5
    assert water['ponds']['natural']['maxArea'] == water['lakes']['minArea'] == 49000
    assert water['fluids'][1]['seam'] == 'crust'
    pool = water['underground']['cavePools']
    assert pool['deepFluid'] == 'lava' and pool['deepFluidMaxY'] == -40
    assert pool['streamChance'] == .7
    policy = read('regions/starter')['hydrologyPolicy']
    assert policy['rainfall'] == 1.85 and policy['shoreBiomes'] == ['starter']
    assert biome['hydrologyPolicy'] == {'wetness': {'min': .45}, 'decorators': []}
    settlement = read('structures/hearth')
    assert settlement['startPool'] == 'hearth/start' and settlement['maxDepth'] == 5
    assert settlement['themeSets'] == [{'key': 'summer', 'weight': 1}]
    assert dimension['structures'][0]['spacing'] == 42
    paths = read('jigsaw-pools/hearth/paths')
    assert paths['fallback'] == 'hearth/caps'
    assert paths['pieces'][1] == {'piece': 'hearth/bend', 'weight': 7, 'chance': .67}
    assert paths['pieces'][4] == {'empty': True, 'weight': 2, 'chance': 1}
    corner = read('jigsaw-pieces/hearth/bend')
    assert corner['displayName'] == 'Garden turn' and corner['rules']['maximumPlacements'] == 4
    assert corner['connectors'][1]['selectionPriority'] == 5
    assert corner['connectors'][1]['position'] == {'x': 6, 'y': 3, 'z': 3}
    assert archive.read('river-fields/objects/hearth/bend.iob')[14:26] == b'Iris V2 IOB;'
    print('Verified structure kit, theme, placement, weighted members, empty end, connectors and model.')
    print('Verified water features, materials, shore biomes, explicit empty plants and inherited policy.')
    print('Verified water level, variable pillars and cave assignment.')
    print('Verified PNG data, height encoding, transform and dimension bindings.')
    print('Verified layered noise, fracture controls, terrain band and expression.')
    print('Verified palette weights, states, object placement, curves, locks, roles and variants.')
