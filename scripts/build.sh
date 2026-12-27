#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
v=$(cat VERSION)
[[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
if ! grep -Fqx "package let appVersion = \"$v\"" Sources/UpdateRadarCore/Version.swift; then
  echo "package let appVersion = \"$v\"" > Sources/UpdateRadarCore/Version.swift
fi
mkdir -p dist .build
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/PulseUpdate.app"
mkdir -p "$app/Contents/Helpers" "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/AppIcon.iconset"
args=(-c debug)
dest=dist/debug
if [ "${1:-debug}" = universal ]; then
  args=(-c release --arch arm64 --arch x86_64)
  dest=dist
fi
swift build "${args[@]}"
out=$(swift build "${args[@]}" --show-bin-path)
exe="$app/Contents/MacOS/PulseUpdate"
cp "$out/PulseUpdateGUI" "$exe"
cp "$out/pulseupdate" "$app/Contents/Helpers/pulseupdate"
if [ -f "$PWD/Resources/AppIcon.png" ]; then
  cp "$PWD/Resources/AppIcon.png" "$app/Contents/Resources/AppIcon.png"
  "$out/PulseUpdateGUI" --icons "$stage/AppIcon.iconset" "$PWD/Resources/AppIcon.png"
else
  "$out/PulseUpdateGUI" --icons "$stage/AppIcon.iconset"
fi
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PulseUpdate</string>
<key>CFBundleIdentifier</key><string>org.pulseupdate.mac</string>
<key>CFBundleName</key><string>PulseUpdate</string>
<key>CFBundleDisplayName</key><string>PulseUpdate</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>NSUserNotificationAlertStyle</key><string>alert</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$v</string>
<key>CFBundleVersion</key><string>$v</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
identity="${SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$identity" "$app/Contents/Helpers/pulseupdate"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
mkdir -p "$dest"
if [ -e "$dest/PulseUpdate.app" ]; then
  mv "$dest/PulseUpdate.app" "$stage/previous.app"
fi
mv "$app" "$dest/"
cp "$dest/PulseUpdate.app/Contents/Helpers/pulseupdate" "$dest/pulseupdate"
"$dest/pulseupdate" --version
echo "$dest/PulseUpdate.app"
