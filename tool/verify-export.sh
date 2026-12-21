#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
engine=$(cat build/engine-path)
work=$(mktemp -d "$PWD/build/check.XXXXXX")
# Only the export created by the repository's browser check is used here.
unzip -q build/browser.zip -d "$work"
cd "$work"
python3 - <<'PY'
from pathlib import Path
import json
root = Path("test-valley")
def read(name):
    return json.loads((root / (name + ".json")).read_text())
assert read("dimensions/test-valley")["name"] == "Renamed"
assert read("biomes/starter")["layers"][0]["palette"][0]["data"]["axis"] == "x"
assert "dune" in read("regions/starter")["landBiomes"]
assert read("biomes/dune")["objects"][0]["place"] == ["procedural/trees/ridge"]
PY
"$engine/runtime/bin/java" --add-modules jdk.incubator.vector -cp "$engine/lib/*" \
  art.arcane.iris.probe.GenerationProbe "$work/test-valley" test-valley 1 1 0 0 false false 1337
