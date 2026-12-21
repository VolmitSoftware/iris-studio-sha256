"""Assert the content of the ZIP exported by the offline visual-editor test."""
from pathlib import Path
import json
from zipfile import ZipFile

with ZipFile(Path(__file__).resolve().parent.parent / 'build/properties.zip') as archive:
    def read(name):
        return json.loads(archive.read('hill-country/' + name + '.json'))

    dimension = read('dimensions/hill-country')
    assert dimension['hydrology']['climate']['enabled'] is True
    assert dimension['regions'] == [{'region': 'starter', 'weight': 5}, 'coast']
    assert dimension['customRules'] == [{'point': -2}, {'point': 5.75}]
    assert dimension['fluidHeight'] == 77
    coast = read('regions/coast')
    assert coast['color'] == '#0D84AE'
    assert coast['landBiomes'] == ['starter', {'biome': 'coastal/cliff', 'weight': 3}]
    assert 'hill-country/biomes/coastal/hill.json' not in archive.namelist()
    assert read('biomes/coastal/cliff')['layers'] == ['snippet/biome-palette/custom']
    assert read('snippet/biome-palette/custom') == {'palette': [{'block': 'minecraft:grass_block'}]}
    print('Checked weighted links, nested settings, custom arrays, block selection and snippet data.')
