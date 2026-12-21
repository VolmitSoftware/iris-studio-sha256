#!/usr/bin/env bash
# A sandboxed app can execute the JRE from its signed bundle, but macOS
# can deny launching the same binary from a writable cache directory.
set -euo pipefail
[[ ${CONFIGURATION:-} == Debug ]] || exit 0
cd "$(dirname "$0")/.."
[[ -f build/engine-path ]] || exit 0
engine=$(cat build/engine-path)
[[ -x "$engine/runtime/bin/java" && -f "$engine/lib/studio-objects.jar" ]] || {
  echo 'error: Run tool/engine.sh to rebuild the local Iris runtime.' >&2
  exit 1
}
dest="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/engine"
[[ "$dest" == */Debug/*.app/Contents/Resources/engine && ! -L "$dest" ]] || exit 1
mkdir -p "$dest"
# Limit the copy to the runtime folders produced by the engine tools.
for part in lib native runtime; do
  /usr/bin/rsync -a --delete "$engine/$part/" "$dest/$part/"
done
