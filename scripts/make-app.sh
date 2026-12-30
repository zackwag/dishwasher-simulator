#!/bin/sh
# Builds "Dishwasher Simulator.app" in the repo root, signed for this Mac only
# unless SIGN_IDENTITY names a certificate.
set -eu
cd "$(dirname "$0")/.."
build="swift build -c release --arch arm64 --arch x86_64"
$build
app="Dishwasher Simulator.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Sources/DishwasherSimulator/Resources/* "$app/Contents/Resources/"
cp "$($build --show-bin-path)/DishwasherSimulator" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>DishwasherSimulator</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>io.github.zackwag.dishwasher-simulator</string>
  <key>CFBundleName</key><string>Dishwasher Simulator</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.10.1</string> <!-- x-release-please-version -->
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
if [ -n "${SIGN_IDENTITY:-}" ]; then
  # Notarization needs both the hardened runtime and a timestamp.
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$app"
else
  codesign --force --sign - "$app"
fi
echo "Built $app"
