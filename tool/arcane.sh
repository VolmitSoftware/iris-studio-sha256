#!/usr/bin/env bash
# Places the Arcane UI adapters in build/arcane for both clients. A sibling
# TimeZone-LLC checkout wins. Other machines patch the published package.
# Run "tool/arcane.sh patch" after changing a sibling checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
version=0.1.0-beta.1
mkdir -p build/arcane

published() {
  rm -rf "build/arcane/$1-$version"
  dart pub unpack "$1:$version" --no-resolve --output build/arcane >/dev/null
}

for name in arcane_ui_jaspr arcane_ui_flutter; do
  checkout=../../TimeZone-LLC/$name
  target=build/arcane/$name
  if [[ ${1:-} == patch ]]; then
    published "$name"
    (cd "build/arcane/$name-$version" && git diff --no-index --no-prefix --no-color lib "$OLDPWD/$checkout/lib" || true) \
      | sed -E "s#^(diff --git lib/[^ ]+) .*/$name/(lib/.*)#\1 \2#; s#^\+\+\+ .*/$name/(lib/.*)#+++ \1#" > "tool/$name.patch"
    rm -rf "build/arcane/$name-$version"
  elif [[ -f $checkout/pubspec.yaml ]]; then
    # Pub resolves a linked package root and would record its path in the lockfile.
    [[ -L $target/lib ]] || rm -rf "$target"
    mkdir -p "$target"
    cp "$checkout/pubspec.yaml" "$checkout/LICENSE" "$target/"
    ln -sfn "$(cd "$checkout" && pwd)/lib" "$target/lib"
  else
    # Pub reads the package on every build, so only replace it after a change.
    stamp="$version $(git hash-object "tool/$name.patch")"
    if [[ $(cat "$target/.studio" 2>/dev/null) != "$stamp" ]]; then
      published "$name"
      patch -s -p0 -d "build/arcane/$name-$version" < "tool/$name.patch"
      echo "$stamp" > "build/arcane/$name-$version/.studio"
      rm -rf "$target"
      mv "build/arcane/$name-$version" "$target"
    fi
  fi
done
