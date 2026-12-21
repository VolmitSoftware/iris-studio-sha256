#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../web"
# Preserve the URL that Arcane's Jaspr adapter emits for its local glyph font.
python3 - <<'PY'
from pathlib import Path
from urllib.parse import urljoin, urlparse, unquote
import shutil, json
config = Path('.dart_tool/package_config.json').resolve()
pkg = next(p for p in json.loads(config.read_text())['packages'] if p['name']=='arcane_ui_jaspr')
root = Path(unquote(urlparse(urljoin(config.as_uri(),pkg['rootUri'])).path))
shutil.copytree(root/'lib/fonts',Path('build/packages/arcane_ui_jaspr/fonts'),dirs_exist_ok=True)
shutil.copytree('../app/lib/assets/icons','build/packages/iris_studio/icons',dirs_exist_ok=True)
PY
