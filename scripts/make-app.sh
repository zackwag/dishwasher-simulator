#!/bin/sh
# Builds "Dishwasher Simulator.app" in the repo root, signed for this Mac only.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app="Dishwasher Simulator.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Sources/DishwasherSimulator/Resources/* "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/DishwasherSimulator" "$app/Contents/MacOS/"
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
  <key>CFBundleShortVersionString</key><string>0.2.0</string> <!-- x-release-please-version -->
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
