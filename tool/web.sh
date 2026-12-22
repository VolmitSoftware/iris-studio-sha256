#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../web"
../tool/arcane.sh
mkdir -p build
dart compile js -O2 --no-source-maps web/main.dart -o build/main.js
cp web/index.html build/
{
  printf 'window.irisShapes="'
  base64 < ../app/lib/assets/shapes.zip | tr -d '\r\n'
  printf '";window.irisNoise="'
  base64 < ../app/lib/assets/noise.zip | tr -d '\r\n'
  printf '";window.irisRegistry="'
  base64 < ../app/lib/assets/registry.zip | tr -d '\r\n'
  printf '";window.irisLandscapes="'
  base64 < ../app/lib/assets/landscapes.zip | tr -d '\r\n'
  printf '";window.irisSamples="'
  base64 < ../app/lib/assets/samples.zip | tr -d '\r\n'
  printf '";window.irisSchemas="'
  base64 < ../app/lib/assets/schemas.zip | tr -d '\r\n'
  printf '";\n'
} >build/assets.js
../tool/web-fonts.sh
