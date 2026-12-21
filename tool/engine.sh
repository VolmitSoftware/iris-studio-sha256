#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
iris=${IRIS_DIR:-../Iris}
"$iris/gradlew" -p "$iris" --offline :probe:installDist
mkdir -p build
stage=$(mktemp -d "$PWD/build/engine.XXXXXX")
jlink --add-modules java.se,jdk.incubator.vector,jdk.management,jdk.unsupported,jdk.attach,jdk.jfr,jdk.crypto.ec,jdk.zipfs --strip-debug --no-header-files --no-man-pages --output "$stage/runtime"
cp -R "$iris/probe/build/install/probe/lib" "$stage/lib"
echo "$stage" > build/engine-path
tool/objects.sh
