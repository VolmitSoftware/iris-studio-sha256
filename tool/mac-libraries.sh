#!/usr/bin/env bash
set -euo pipefail
engine=$1
arch=$(uname -m)
if [[ "$arch" = arm64 ]]; then arch=aarch64; fi
mkdir -p "$engine/native"
laf="libflatlaf-macos-$(uname -m).dylib"
unzip -p "$engine"/lib/flatlaf-3.8.jar "com/formdev/flatlaf/natives/$laf" > "$engine/native/$laf"
unzip -p "$engine"/lib/lz4-java-*.jar "net/jpountz/util/darwin/$arch/liblz4-java.dylib" > "$engine/native/liblz4-java.dylib"
unzip -p "$engine"/lib/shared-*.jar "art/arcane/volmlib/native/macos-$arch/libvolmlib_noise.dylib" > "$engine/native/libvolmlib_noise.dylib"
for library in "$engine"/native/*.dylib; do
  codesign --force --sign - "$library"
done
