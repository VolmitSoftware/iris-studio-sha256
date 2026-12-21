"""Extract identifiers and state domains only, from local Minecraft data reports.

Run net.minecraft.data.Main --reports offline first. This command never starts
a Minecraft world or copies Minecraft code, resources or textures into Studio.
"""
import json
from pathlib import Path
from sys import argv
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

reports = Path(argv[1])
blocks = json.loads((reports / "blocks.json").read_text())
registries = json.loads((reports / "registries.json").read_text())
index = {"version": argv[3], "blocks": {
    name.removeprefix("minecraft:"): block.get("properties", {})
    for name, block in sorted(blocks.items())
}}
for name in ("entity_type", "mob_effect", "item", "attribute", "particle_type", "sound_event"):
    index[name] = sorted(registries["minecraft:" + name]["entries"])
with ZipFile(argv[2]) as data:
    for name in ("worldgen/biome", "worldgen/structure", "worldgen/structure_set",
                 "worldgen/template_pool", "enchantment", "loot_table", "tags/block"):
        prefix = "data/minecraft/" + name + "/"
        index[name] = sorted("minecraft:" + path[len(prefix):-5] for path in data.namelist()
                             if path.startswith(prefix) and path.endswith(".json"))
        if not index[name]:
            raise ValueError("Missing registry " + name)
with ZipFile("app/lib/assets/registry.zip", "w") as dest:
    dest.writestr(ZipInfo("registry.json"), json.dumps(index, separators=(",", ":")), ZIP_DEFLATED)
print({name: len(values) for name, values in index.items() if name != "version"})
