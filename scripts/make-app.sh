#!/bin/sh
# Builds build/SnowScreen.app (ad-hoc signed, for this Mac only).
set -eu
cd "$(dirname "$0")/.."
swift build -c release
bin="$(swift build -c release --show-bin-path)/SnowScreen"
app=build/SnowScreen.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/SnowScreen"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.snowscreen</string>
  <key>CFBundleName</key><string>SnowScreen</string>
  <key>CFBundleExecutable</key><string>SnowScreen</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign -s - --force "$app"
echo "$app"
