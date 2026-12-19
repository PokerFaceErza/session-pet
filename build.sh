#!/bin/bash
# Builds "Session Pet.app" into ./build with the Swift compiler from the Xcode
# Command Line Tools. No Xcode project, no dependencies.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Session Pet.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun swiftc -O -swift-version 5 \
  -framework AppKit -framework Carbon \
  -target "$(uname -m)-apple-macos13.0" \
  Sources/main.swift -o "$APP/Contents/MacOS/SessionPet"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>        <string>local.sessionpet</string>
  <key>CFBundleName</key>              <string>Session Pet</string>
  <key>CFBundleDisplayName</key>       <string>Session Pet</string>
  <key>CFBundleExecutable</key>        <string>SessionPet</string>
  <key>CFBundlePackageType</key>       <string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundleVersion</key>           <string>1</string>
  <key>LSMinimumSystemVersion</key>    <string>13.0</string>
  <key>LSUIElement</key>               <true/>
  <key>NSHighResolutionCapable</key>   <true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Bir karta tıkladığında o Claude oturumunun Terminal sekmesini öne getirmek için.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "built $APP"
