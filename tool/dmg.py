"""Package the verified Mac app as a local drag-to-Applications disk image."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
import argparse
import platform
import plistlib

root = Path(__file__).resolve().parents[1]
build = root / "build"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--app", type=Path, help="Path written to build/app-path by tool/macos.sh")
args = parser.parse_args()
if platform.system() != "Darwin":
    parser.error("Creating a macOS disk image requires macOS.")
app = args.app or Path((build / "app-path").read_text().strip())
app = app.resolve(strict=True)
info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
if info.get("CFBundleIdentifier") != "com.volmitsoftware.irisStudioDesktop":
    parser.error("Select the Iris Studio app built by tool/macos.sh.")
engine = app / "Contents/Resources/engine"
for required in ["runtime/bin/java", "lib/studio-objects.jar"]:
    if not (engine / required).is_file():
        parser.error(f"Missing engine component {required}")
for item in app.rglob("*"):
    name = item.name.lower()
    if (name.endswith(".pair") or "service-account" in name or "firebase-adminsdk" in name
            or name.startswith("minecraft-client-") or name in {"minecraft-blocks.zip", "resource-pack.zip", ".cache"}):
        parser.error("Private file detected in the application bundle.")
run(["codesign", "--verify", "--strict", app], check=True)
build.mkdir(exist_ok=True)
output = build / "iris-studio-macos.dmg"
with TemporaryDirectory(dir=build) as scratch:
    stage = Path(scratch) / "Iris Studio"
    stage.mkdir()
    # The disk image needs a self-contained bundle. Use a copy-on-write
    # clone on APFS so staging does not duplicate the Java runtime.
    run(["/bin/cp", "-cRp", app, stage / "Iris Studio.app"], check=True)
    run(["codesign", "--verify", "--strict", stage / "Iris Studio.app"], check=True)
    (stage / "Applications").symlink_to("/Applications", target_is_directory=True)
    image = Path(scratch) / output.name
    run(["hdiutil", "create", "-volname", "Iris Studio", "-srcfolder", stage,
         "-format", "UDZO", "-fs", "HFS+", image], check=True)
    run(["hdiutil", "verify", "-quiet", image], check=True)
    image.replace(output)
print(output)
