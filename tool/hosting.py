"""Stage only the offline browser runtime. This tool never authenticates or deploys."""
import json
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
source = root / "web/build"
stage = root / "build/hosting"
assets = (
    "index.html",
    "main.js",
    "assets.js",
    "packages/arcane_ui_jaspr/fonts/lucide.woff2",
    "packages/arcane_ui_jaspr/fonts/LICENSE.txt",
    "packages/iris_studio/icons/LICENSE-APACHE-2.0.txt",
    "packages/iris_studio/icons/NOTICE.txt",
    *(f"packages/iris_studio/regions/{key}.js" for key in (
        "blank", "overworld", "desert", "frozen", "volcanic", "islands", "standard",
        "continental", "skylands", "cavernous", "tropical", "fantasy", "underworld",
    )),
)
if json.loads((root / "firebase.json").read_text())["hosting"]["public"] != "build/hosting":
    raise SystemExit("Unexpected Hosting public directory")
if stage.is_symlink() or stage.parent.is_symlink():
    raise SystemExit("Cannot stage into a linked build folder")
stage.parent.mkdir(exist_ok=True)
def checked_assets():
    for name in assets:
        file = source / name
        if file.resolve() != file or not file.is_file() or file.stat().st_size == 0:
            raise SystemExit(f"Missing, empty or linked web asset: {name}")
        data = file.read_bytes()
        if any(marker in data for marker in (b"-----BEGIN PRIVATE KEY", b'"private_key_id"', b'"client_email"')):
            raise SystemExit(f"Unexpected credential material in {name}")
        yield name, data


if __name__ == "__main__":
    with TemporaryDirectory(dir=stage.parent) as temp:
        output = Path(temp) / "hosting"
        for name, data in checked_assets():
            (output / name).parent.mkdir(parents=True, exist_ok=True)
            (output / name).write_bytes(data)
        if stage.exists():
            shutil.rmtree(stage)
        output.rename(stage)
    print(f"Staged {len(assets)} public assets in build/hosting")
