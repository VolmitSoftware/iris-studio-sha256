"""Prepare a file-only, auto-refreshing workbench separate from public Hosting."""
import base64
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
from tempfile import TemporaryDirectory

# Repeat the Hosting allowlist and credential checks before exposing a build.
build = runpy.run_path(str(Path(__file__).with_name("hosting.py")))
stage = build["stage"]
target = stage.parent / "preview"
if target.is_symlink():
    raise SystemExit("Cannot write a linked development folder")
target.mkdir(exist_ok=True)
version = sha256()


def local_blocks():
    """Only the private file preview may consume the local Mojang cache."""
    root = build["root"]
    loader = root / "app/lib/mojang_assets.dart"
    if not loader.exists():
        return ""
    source = loader.read_text()
    match = re.search(r"studioVersion\s*=\s*'([\w-][\w.-]*)'", source)
    if not match:
        return ""
    release = match[1]
    directory = root / ".cache/mojang" / release
    blocks = directory / "files/assets/minecraft/textures/block"
    images = {}
    for path in sorted(blocks.glob("*.png")):
        if path.resolve() != path or not re.fullmatch(r"[a-z0-9_]+\.png", path.name):
            continue
        data = path.read_bytes()
        if data.startswith(b"\x89PNG\r\n\x1a\n") and data.endswith(b"IEND\xaeB`\x82"):
            images[path.name] = base64.b64encode(data).decode("ascii")
    if not {"grass_block_top.png", "stone.png", "water_still.png"} <= images.keys():
        return ""
    count = len(images)
    sheets = subprocess.run(
        ["dart", "tool/preview_entities.dart", str(directory)],
        cwd=root / "app", stdout=subprocess.PIPE, check=True,
    ).stdout
    if sheets:
        images.update(json.loads(sheets))
    cache = directory / "preview.js"
    if cache.resolve() != cache:
        raise SystemExit("Cannot use a linked preview cache")
    script = b"window.irisPreviewBlocks=" + json.dumps(images).encode() + b";\n"
    models = directory / "block-models.zlib"
    if models.resolve() == models and models.is_file():
        script += b'window.irisPreviewModels="' + base64.b64encode(models.read_bytes()) + b'";\n'
    version.update(script)
    with TemporaryDirectory(dir=cache.parent) as scratch:
        pending = Path(scratch) / 'preview.js'
        pending.write_bytes(script)
        pending.replace(cache)
    print(f"Local preview uses {count} cached Minecraft {release} block textures and {len(images) - count} entity sheets")
    return f'<script defer src="../../{cache.relative_to(root)}?v={sha256(script).hexdigest()}"></script>'


with TemporaryDirectory(dir=stage.parent) as scratch:
    for name, data in build["checked_assets"]():
        version.update(data)
        if name == "index.html":
            html = data.decode()
            continue
        dest = target / name
        if dest.parent.resolve() != dest.parent:
            raise SystemExit(f"Linked development directory: {name}")
        dest.parent.mkdir(parents=True, exist_ok=True)
        link = os.path.relpath(build["source"] / name, dest.parent)
        if dest.is_symlink() and os.readlink(dest) == link:
            continue
        source = Path(scratch) / 'asset'
        source.symlink_to(link)
        source.replace(dest)
    script = Path(__file__).with_name("refresh.js").read_text()
    version.update(script.encode())
    textures = local_blocks()
    digest = version.hexdigest()
    html = html.replace('<html lang="en">', '<html lang="en" data-studio-preview>')
    html = html.replace('<script defer src="main.js"', textures + '\n<script defer src="main.js"')
    html = html.replace('</head>', '<script>\n' + script.replace('BUILD_ID', digest) + '\n</script>\n</head>')
    html = html.replace('src="main.js"', f'src="main.js?v={digest}"').replace('src="assets.js"', f'src="assets.js?v={digest}"')
    for name, text in [('index.html', html), ('current.js', f"window.irisBuild='{digest}';\n")]:
        source = Path(scratch) / name
        source.write_text(text)
        source.replace(target / name)
print((target / 'index.html').as_uri())
