#!/usr/bin/env bash
# Run the native editor with Flutter's debugger. Do not start an HTTP site.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
if [[ ! -f build/engine-path ]]; then tool/engine.sh; fi
engine=$(cat build/engine-path)
tool/mac-libraries.sh "$engine"
# Xcode embeds the engine before signing the debug bundle.
unset IRIS_STUDIO_ENGINE
cd desktop
flutter pub get --offline --enforce-lockfile
exec flutter run -d macos --debug --hot --no-pub --no-devtools --no-dds --pid-file="../build/live.pid"
