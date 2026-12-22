#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
if [[ ! -f build/engine-path ]]; then tool/engine.sh; fi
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
# referenced by the macOS snapshot. Preserve them in a build-only package
# copy. Keep both the SDK and the normal dependency graph unchanged.
if flutter --version | grep -q 'Flutter 3.47.9 '; then
  cp .dart_tool/package_config.json ../build/normal.config
  trap 'cp ../build/normal.config .dart_tool/package_config.json' EXIT
  python3 - <<'PY'
from pathlib import Path
from urllib.parse import urlparse
import json, shutil, re
config = Path('.dart_tool/package_config.json')
data = json.loads(config.read_text())
item = next(i for i in data['packages'] if i['name']=='flutter')
source = Path(urlparse(item['rootUri']).path)
target = Path('../build/local_flutter').resolve()
shutil.copytree(source/'lib',target/'lib',dirs_exist_ok=True)
shutil.copyfile(source/'pubspec.yaml',target/'pubspec.yaml')
p = target/'lib/src/widgets/_window_macos.dart'
p.write_text(re.sub(r'(?m)^final class _\w+ extends Struct',r"@pragma('vm:entry-point')\n\g<0>",p.read_text()))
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
