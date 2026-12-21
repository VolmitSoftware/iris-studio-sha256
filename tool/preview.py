"""Prepare a file-only, auto-refreshing workbench separate from public Hosting."""
from hashlib import sha256
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory

# Repeat the Hosting allowlist and credential checks before exposing a build.
build = runpy.run_path(str(Path(__file__).with_name("hosting.py")))
stage = build["stage"]
target = stage.parent / "preview"
if target.is_symlink():
    raise SystemExit("Cannot write a linked development folder")
target.mkdir(exist_ok=True)
version = sha256()
with TemporaryDirectory(dir=stage.parent) as scratch:
    for name in build["assets"]:
        data = (stage / name).read_bytes()
        version.update(data)
        if name == "index.html":
            continue
        dest = target / name
        if dest.resolve() != dest:
            raise SystemExit(f"Linked development asset: {name}")
        dest.parent.mkdir(parents=True, exist_ok=True)
        source = Path(scratch) / 'asset'
        source.write_bytes(data)
        source.replace(dest)
    script = Path(__file__).with_name("refresh.js").read_text()
    version.update(script.encode())
    digest = version.hexdigest()
    html = (stage / 'index.html').read_text().replace('<html lang="en">', '<html lang="en" data-studio-preview>')
    html = html.replace('</head>', '<script>\n' + script.replace('BUILD_ID', digest) + '\n</script>\n</head>')
    html = html.replace('src="main.js"', f'src="main.js?v={digest}"').replace('src="assets.js"', f'src="assets.js?v={digest}"')
    for name, text in [('index.html', html), ('current.js', f"window.irisBuild='{digest}';\n")]:
        source = Path(scratch) / name
        source.write_text(text)
        source.replace(target / name)
print((target / 'index.html').as_uri())
