"""Resolve the Studio UI dependencies from the same Gradle cache as Iris."""
import hashlib
import os
from pathlib import Path
import shutil

cache = Path(os.environ.get("GRADLE_USER_HOME", Path.home() / ".gradle")) / "caches/modules-2/files-2.1"
lib = Path(Path("build/engine-path").read_text().strip()) / "lib"
for group, name, version, checksum in [
    ("com.formdev", "flatlaf", "3.8", "8d8489dee6b9512a669be7670fd2d010f6a7dcfb23b622329ce3c61f8529e76b"),
    ("com.formdev", "flatlaf-extras", "3.8", "37b86588d190bfcc669b4bf2f038aaf17eb6a31bcb2eb6303ac6637604db5b03"),
    ("com.github.weisj", "jsvg", "2.2.0", "abc17a201f9cba7f690f1f68e9c0e9dacf225a8727922226b2b480c0d11c99e9"),
]:
    jar = f"{name}-{version}.jar"
    for source in [lib / jar, *(cache / group / name / version).glob(f"*/{jar}")]:
        if source.is_file() and hashlib.sha256(source.read_bytes()).hexdigest() == checksum:
            if source.parent != lib:
                shutil.copyfile(source, lib / jar)
            break
    else:
        raise SystemExit(f"Build Iris core first. Missing verified {jar} in {cache}")
