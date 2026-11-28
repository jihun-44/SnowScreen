#!/bin/sh
# Assembles build/SnowScreen.swiftpm: the macOS simulation and renderer plus the iPad screen.
set -eu
cd "$(dirname "$0")/.."
out=ipad/build/SnowScreen.swiftpm
rm -rf "$out"
mkdir -p "$out"
cp ipad/Package.swift.template "$out/Package.swift"
cp ipad/App/*.swift Sources/SnowCore/*.swift Sources/SnowRender/*.swift "$out/"
# one module on the iPad, so the cross-module imports go
for file in "$out"/*.swift; do
    sed '/^import SnowCore$/d' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
done
echo "$out"
