"""Keep one verified standalone application for local macOS builds."""
import ctypes
import os
from pathlib import Path
import plistlib
from subprocess import run
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
build = root / 'build'
desktop = root / 'desktop'
source = desktop / 'build/macos/Build/Products/Release/iris_studio_desktop.app'
engine = Path((build / 'engine-path').read_text().strip())
pointer = build / 'app-path'
output = build / 'package'
app = output / 'Iris Studio.app'


def publish_local(staged):
    if app.is_symlink() or (app.exists() and (
            not pointer.is_file() or pointer.read_text().strip() != str(app) or
            plistlib.loads((app / 'Contents/Info.plist').read_bytes()).get('CFBundleIdentifier')
            != 'com.volmitsoftware.irisStudioDesktop')):
        raise SystemExit(f'Unrecognized app at {app}')
    if not app.exists():
        staged.rename(app)
        return
    # macOS RENAME_SWAP exchanges non-empty bundles atomically. On failure
    # the last successful build stays in place. The old app goes into staging.
    swap = ctypes.CDLL(None, use_errno=True).renamex_np
    swap.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    swap.restype = ctypes.c_int
    if swap(os.fsencode(staged), os.fsencode(app), 0x2):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(app))


if output.is_symlink() or pointer.is_symlink():
    raise SystemExit('Unexpected link in the package output path')
output.mkdir(exist_ok=True)
with TemporaryDirectory(dir=output) as scratch:
    staged = Path(scratch) / app.name
    # The sandbox needs its own signed runtime. APFS clones share storage
    # with the source until a file changes, without linking back to the repo.
    run(['/bin/cp', '-cRp', source, staged], check=True)
    resources = staged / 'Contents/Resources/engine'
    resources.mkdir()
    for part in ('lib', 'native', 'runtime'):
        run(['/bin/cp', '-cRp', engine / part, resources / part], check=True)
    adapter = staged / 'Contents/MacOS/iris-studio-mcp'
    run(['install', '-m', '755', build / adapter.name, adapter], check=True)
    run(['codesign', '--force', '--sign', '-', adapter], check=True)
    run(['codesign', '--force', '--sign', '-', '--entitlements',
         desktop / 'macos/Runner/Release.entitlements', staged], check=True)
    run(['codesign', '--verify', '--strict', staged], check=True)
    publish_local(staged)
    record = Path(scratch) / 'app-path'
    record.write_text(f'{app}\n')
    record.replace(pointer)
print(app)
