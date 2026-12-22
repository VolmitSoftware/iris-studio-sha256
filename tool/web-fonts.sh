#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../web"
# Preserve the URL that Arcane's Jaspr adapter emits for its local glyph font.
python3 - <<'PY'
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
import shutil, json, base64
config = Path('.dart_tool/package_config.json').resolve()
pkg = next(p for p in json.loads(config.read_text())['packages'] if p['name']=='arcane_ui_jaspr')
root = Path(unquote(urlparse(urljoin(config.as_uri(),pkg['rootUri'])).path))
shutil.copytree(root/'lib/fonts',Path('build/packages/arcane_ui_jaspr/fonts'),dirs_exist_ok=True)
shutil.copytree('../app/lib/assets/icons','build/packages/iris_studio/icons',dirs_exist_ok=True)
regions = Path('build/packages/iris_studio/regions')
regions.mkdir(exist_ok=True)
for file in Path('../app/lib/assets/regions').glob('*.gz'):
    (regions / (file.stem + '.js')).write_bytes(
        b'document.currentScript.receive("' + base64.b64encode(file.read_bytes()) + b'");')
PY
cat ../tool/regions.js >> build/assets.js
cat web/region_window.js >> build/assets.js
