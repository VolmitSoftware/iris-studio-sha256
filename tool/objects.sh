#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
engine=$(cat build/engine-path)
mkdir -p build/classes
javac -proc:none -cp "$engine/lib/*" -d build/classes tool/StudioObjects.java tool/StudioPreview.java tool/StudioPicks.java
jar cf "$engine/lib/studio-objects.jar" -C build/classes .
