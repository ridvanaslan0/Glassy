#!/usr/bin/env bash
# Build the macOS app bundle: build/Glassy.app
# Needs the Xcode command line tools (clang, Cocoa, Carbon, CoreGraphics). No other dependencies.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Glassy.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

clang -O2 -Wall -Wextra -fobjc-arc -mmacosx-version-min=10.15 \
  -framework Cocoa -framework Carbon -framework CoreGraphics -framework ApplicationServices \
  src/glassy_macos.m -o "$APP/Contents/MacOS/Glassy" -lm

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Glassy</string>
  <key>CFBundleDisplayName</key><string>Glassy</string>
  <key>CFBundleIdentifier</key><string>com.glassy.app</string>
  <key>CFBundleExecutable</key><string>Glassy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.1.0</string>
  <key>CFBundleVersion</key><string>2.1.0</string>
  <key>LSMinimumSystemVersion</key><string>10.15</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# ad-hoc sign so macOS keeps the Screen Recording / Accessibility permissions between rebuilds
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP (run: open build/Glassy.app)"
