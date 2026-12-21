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
    print('Verified layered noise, fracture controls, terrain band and expression.')
    print('Verified palette weights, states, object placement, curves, locks, roles and variants.')
