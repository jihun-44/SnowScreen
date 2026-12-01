#!/bin/sh
# Usage: scripts/release.sh 0.2.0
# Tests, builds and signs a release into dist/<version>/. Publishes nothing: it prints the command that would.
# The signing key is the "local.snowscreen" one in this Mac's keychain; without it installed apps refuse updates.
set -eu
cd "$(dirname "$0")/.."
version="${1:?usage: scripts/release.sh <version>}"
echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "version must look like 0.2.0"; exit 1; }
echo "$version" > VERSION
./scripts/test.sh
./scripts/make-app.sh
if grep -rq "$HOME" build/SnowScreen.app; then echo "the app still contains paths from this Mac"; exit 1; fi
out="dist/$version"
rm -rf "$out"
mkdir -p "$out"
zip="SnowScreen-$version.zip"
ditto -c -k --norsrc --keepParent build/SnowScreen.app "$out/$zip"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account local.snowscreen \
  --download-url-prefix "https://github.com/jihun-44/SnowScreen/releases/download/v$version/" \
  -o "$out/appcast.xml" "$out"
grep -q 'sparkle:edSignature' "$out/appcast.xml" || { echo "appcast is not signed"; exit 1; }
(cd "$out" && shasum -a 256 "$zip" > "$zip.sha256")
echo
echo "Ready. Commit and push VERSION first, then publish:"
echo "gh release create v$version $out/$zip $out/$zip.sha256 $out/appcast.xml --title \"SnowScreen $version\" --notes-file <notes>"
