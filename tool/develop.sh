#!/usr/bin/env bash
# Run the native editor with Flutter's debugger. Do not start an HTTP site.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
# The Java loop below rebuilds the bridge. Dart texture edits don't
# change the embedded JVM or require a fresh copy of its libraries.
if [[ ! -f build/engine-path || tool/engine.sh -nt build/engine-path ||
      ! -x "$(cat build/engine-path)/runtime/bin/java" ]]; then
  tool/engine.sh
fi
engine=$(cat build/engine-path)
for source in tool/Studio*.java; do
  if [[ "$source" -nt "$engine/lib/studio-objects.jar" ]]; then
    tool/objects.sh
    break
  fi
done
tool/mac-libraries.sh "$engine"
# Xcode embeds the engine before signing the debug bundle.
unset IRIS_STUDIO_ENGINE
tool/arcane.sh
cd desktop
flutter pub get --offline --enforce-lockfile
../tool/mcp.sh
exec flutter run -d macos --debug --hot --no-pub --no-devtools --no-dds --pid-file="../build/live.pid"
