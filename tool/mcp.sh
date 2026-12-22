#!/usr/bin/env bash
# The stdio adapter runs outside Flutter and has no runtime dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
out=build/iris-studio-mcp
case $(uname -s) in MINGW*|MSYS*) out=$out.exe ;; esac
if [[ ! -x "$out" || tool/iris_studio_mcp.dart -nt "$out" ]]; then
  dart compile exe tool/iris_studio_mcp.dart -o "$out.$$"
  mv "$out.$$" "$out"
fi
