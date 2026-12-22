#!/usr/bin/env bash
# Builds and archives the Linux or Windows application with its engine.
set -euo pipefail
cd "$(dirname "$0")/.."
case $(uname -s) in
  Linux) platform=linux suffix='' ;;
  MINGW* | MSYS*) platform=windows suffix=.exe ;;
  *) echo "Use tool/macos.sh on macOS." >&2; exit 1 ;;
esac
[[ -f build/engine-path ]] || tool/engine.sh
engine=$(cat build/engine-path)
tool/arcane.sh
tool/mcp.sh
(cd desktop && flutter pub get --enforce-lockfile && flutter build "$platform" --release --no-pub)

app=build/package/iris-studio
rm -rf "$app"
mkdir -p "$app/engine"
if [[ $platform == linux ]]; then
  cp -R desktop/build/linux/*/release/bundle/. "$app/"
else
  cp -R desktop/build/windows/*/runner/Release/. "$app/"
fi
cp -R "$engine/lib" "$engine/runtime" "$app/engine/"
cp "build/iris-studio-mcp$suffix" "$app/"
if [[ $platform == linux ]]; then
  tar -czf build/iris-studio-linux.tar.gz -C build/package iris-studio
else
  python3 -c "import shutil; shutil.make_archive('build/iris-studio-windows', 'zip', 'build/package', 'iris-studio')"
fi
echo "$app/iris_studio_desktop$suffix" > build/app-path
