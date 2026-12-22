#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The libraries are the same on every platform. IRIS_ENGINE_LIB reuses a set
# built elsewhere, so only the Java runtime is linked here.
libraries=${IRIS_ENGINE_LIB:-}
if [[ -z $libraries ]]; then
  iris=${IRIS_DIR:-../Iris}
  version=$(sed -n 's/^minecraftVersion=//p' "$iris/gradle.properties")
  if ! grep -Fq "static const String studioVersion = '$version';" app/lib/mojang_assets.dart; then
    echo "Update MojangAssets.studioVersion for Minecraft $version in app/lib/mojang_assets.dart." >&2
    exit 1
  fi
  "$iris/gradlew" -p "$iris" --offline :probe:installDist
  libraries=$iris/probe/build/install/probe/lib
fi
mkdir -p build
# Git Bash paths such as /d/a mean nothing to Dart, Python or Java.
root=$(pwd -W 2>/dev/null || pwd)
stage=$(mktemp -d "$root/build/engine.XXXXXX")
linker=${IRIS_JLINK:-$(command -v jlink)}
if [[ $(uname -s) == Darwin && -z ${IRIS_JLINK:-} ]]; then
  # Homebrew's font manager links to external libraries that are unavailable
  # inside the application sandbox. Prefer a self-contained Java 25 JDK.
  for candidate in "${GRADLE_USER_HOME:-$HOME/.gradle}"/jdks/eclipse_adoptium-25-*-os_x.*/*/Contents/Home/bin/jlink; do
    if [[ -x "$candidate" ]] && file "$candidate" | grep -q "$(uname -m)"; then
      linker=$candidate
      break
    fi
  done
fi
"$linker" --add-modules java.se,jdk.incubator.vector,jdk.management,jdk.unsupported,jdk.attach,jdk.jfr,jdk.crypto.ec,jdk.zipfs --strip-debug --no-header-files --no-man-pages --output "$stage/runtime"
cp -R "$libraries" "$stage/lib"
if [[ $(uname -s) == Darwin ]]; then
  if otool -L "$stage"/runtime/lib/*.dylib | grep -E '/opt/homebrew/|/usr/local/' >/dev/null; then
    echo "Use IRIS_JLINK with a self-contained Temurin 25 JDK." >&2
    exit 1
  fi
  # The Iris GPU backend uses EGL/GLX. On macOS use its Java2D renderer.
  rm -f "$stage"/lib/lwjgl*.jar
fi
echo "$stage" > build/engine-path
[[ -f "$stage/lib/studio-objects.jar" ]] || tool/objects.sh
