#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
engine=$(cat build/engine-path)
python3 tool/studio-libraries.py
classes=$(mktemp -d "$PWD/build/studio.XXXXXX")
trap 'rm -rf "$classes"' EXIT
javac -proc:none -cp "$engine/lib/*" -d "$classes" tool/Studio*.java
mkdir "$classes/volmit-atlas"
cp app/lib/assets/VolmitAtlas.zip "$classes/volmit-atlas/"
jar cf "$engine/lib/studio-objects.jar" -C "$classes" .
