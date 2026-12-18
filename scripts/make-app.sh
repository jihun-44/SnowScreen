#!/bin/sh
# Builds build/SnowScreen.app (ad-hoc signed). The version comes from the VERSION file.
# The other variables are for trying an update on this Mac without touching the real app.
set -eu
cd "$(dirname "$0")/.."
version="${VERSION:-$(cat VERSION)}"
out="${OUT:-build}"
bundle_id="${BUNDLE_ID:-local.snowscreen}"
feed="${FEED_URL:-https://github.com/jihun-44/SnowScreen/releases/latest/download/appcast.xml}"
swift build -c release
products="$(swift build -c release --show-bin-path)"
app="$out/SnowScreen.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
cp "$products/SnowScreen" "$app/Contents/MacOS/SnowScreen"
mkdir -p "$app/Contents/Resources" && cp -R Resources/art "$app/Contents/Resources/"
ditto "$products/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
# the debug map names object files by their full path, home folder included
strip -S "$app/Contents/MacOS/SnowScreen"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/SnowScreen"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleName</key><string>SnowScreen</string>
  <key>CFBundleExecutable</key><string>SnowScreen</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>ko</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>SUFeedURL</key><string>$feed</string>
  <key>SUPublicEDKey</key><string>yp4AJNSCzlzcn/OIDerukTT7fEZasff+1xXosmMWSHI=</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>SUScheduledCheckInterval</key><integer>86400</integer>
  <!-- nothing is installed without the user agreeing -->
  <key>SUAllowsAutomaticUpdates</key><${AUTOMATIC:-false}/>
  ${EXTRA_PLIST:-}
</dict></plist>
PLIST
codesign -s - --force --deep "$app"
echo "$app"
