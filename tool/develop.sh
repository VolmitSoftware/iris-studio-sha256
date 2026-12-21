#!/usr/bin/env bash
# Run the native editor with Flutter's debugger. Do not start an HTTP site.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
if [[ ! -f build/engine-path ]]; then tool/engine.sh; fi
engine=$(cat build/engine-path)
tool/mac-libraries.sh "$engine"
# Give debug builds their own copy of the bundled runtime inside the sandbox.
cache="$HOME/Library/Containers/com.volmitsoftware.irisStudioDesktop/Data/Library/Caches"
mkdir -p "$cache"
live=$(mktemp -d "$cache/iris-studio-dev.XXXXXX")
ditto "$engine" "$live/engine"
printf '%s\n' "$live/engine" > build/live-engine
export IRIS_STUDIO_ENGINE="$live/engine"
cd desktop
flutter pub get --offline --enforce-lockfile
exec flutter run -d macos --debug --hot --no-pub --no-devtools --no-dds --pid-file="../build/live.pid"
