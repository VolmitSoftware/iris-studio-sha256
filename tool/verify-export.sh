#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
engine=$(cat build/engine-path)
work=$(mktemp -d "$PWD/build/check.XXXXXX")
trap 'rm -rf "$work"' EXIT
# Accept a fresh output from tool/browser.cjs without replacing the baseline.
unzip -q "${1:-build/browser.zip}" -d "$work"
cd "$work"
python3 - <<'PY'
from pathlib import Path
import json
root = Path("test-valley")
def read(name):
    return json.loads((root / (name + ".json")).read_text())
dimension = read("dimensions/test-valley")
assert dimension["name"] == "Renamed" and dimension["fullbright"]
stair = read("biomes/dune")["layers"][0]["palette"][0]
assert stair["block"] == "minecraft:oak_stairs"
assert stair["data"] == {"facing":"east", "waterlogged":"false"}
assert dimension["fluidHeight"] == 66 and dimension["hydrology"]["enabled"]
assert read("regions/uplands")["hydrologyPolicy"]["rainfall"] == 1.45
if dimension.get("continentZoom") == 1.25:
    assert read("biomes/starter")["generators"][0]["min"] == -5
    assert read("biomes/starter")["name"] == "Starter Plains"
    assert read("structures/landmark")["startPool"] == "landmark"
assert "uplands" in dimension["regions"] and "halls" in dimension["caves"]
assert read("biomes/starter")["generators"][0]["max"] == 48
assert read("generators/terrain/dune")["seed"] != read("generators/terrain")["seed"]
assert read("spawners/night")["spawns"][0]["entity"] == "stalker"
assert read("entities/stalker")["loot"]["tables"] == ["drops"]
if (root/"objects/landmark.iob").exists():
    assert read("structures/landmark")["startPool"] == "landmark"
    assert read("jigsaw-pieces/landmark")["object"] == "landmark"
assert read("biomes/starter")["layers"][0]["palette"][0]["data"]["axis"] == "x"
assert "dune" in read("regions/starter")["landBiomes"]
assert read("biomes/dune")["objects"][0]["place"] == ["procedural/trees/ridge"]
PY
"$engine/runtime/bin/java" --add-modules jdk.incubator.vector -cp "$engine/lib/*" \
  art.arcane.iris.probe.GenerationProbe "$work/test-valley" test-valley 1 1 0 0 false false 1337
