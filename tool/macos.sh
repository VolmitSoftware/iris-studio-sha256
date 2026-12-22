#!/usr/bin/env bash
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
cd desktop
flutter pub get --offline --enforce-lockfile
../tool/mcp.sh

# Flutter 3.47.9's AOT compiler drops private window FFI structs still
# referenced by the macOS snapshot. Override just the affected file for
# this build and link unchanged sources directly to the local SDK.
if flutter --version | grep -q 'Flutter 3.47.9 '; then
  overlay=$(mktemp -d "$PWD/../build/flutter.XXXXXX")
  cp .dart_tool/package_config.json "$overlay/normal.config"
  trap 'mv "$overlay/normal.config" .dart_tool/package_config.json && rm -rf "$overlay"' EXIT
  python3 - "$overlay" <<'PY'
from pathlib import Path
from urllib.parse import unquote, urlparse
import json, sys, re
config = Path('.dart_tool/package_config.json')
data = json.loads(config.read_text())
item = next(i for i in data['packages'] if i['name']=='flutter')
source = Path(unquote(urlparse(item['rootUri']).path))
target = Path(sys.argv[1]).resolve()
(target/'pubspec.yaml').symlink_to(source/'pubspec.yaml')
changed = Path('lib/src/widgets/_window_macos.dart')
for parent in reversed(list(changed.parents)[:-1]):
    (target/parent).mkdir()
    for f in (source/parent).iterdir():
        if f != source/changed and f not in (source/changed).parents:
            (target/parent/f.name).symlink_to(f)
text, count = re.subn(r'(?m)^final class _\w+ extends Struct',r"@pragma('vm:entry-point')\n\g<0>",(source/changed).read_text())
if not count:
    raise SystemExit('Expected macOS window structs in the Flutter SDK')
(target/changed).write_text(text)
item['rootUri'] = target.as_uri()
config.write_text(json.dumps(data))
PY
fi
flutter build macos --release --no-pub
output=$(mktemp -d "$PWD/../build/package.XXXXXX")
app="$output/Iris Studio.app"
ditto build/macos/Build/Products/Release/iris_studio_desktop.app "$app"
ditto "$engine" "$app/Contents/Resources/engine"
install -m 755 ../build/iris-studio-mcp "$app/Contents/MacOS/iris-studio-mcp"
codesign --force --sign - "$app/Contents/MacOS/iris-studio-mcp"
codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --strict "$app"
echo "$app" > ../build/app-path
echo "$app"
