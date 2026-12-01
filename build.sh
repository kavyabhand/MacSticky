#!/bin/bash
# Builds MacSticky.app, installs it into /Applications and launches it.
#   ./build.sh          build + install + run
#   ./build.sh --no-run build only (into ./build)
set -euo pipefail
cd "$(dirname "$0")"

APP="build/MacSticky.app"
SWIFT_FLAGS=(-swift-version 5 -target "$(uname -m)-apple-macosx14.0" -O)

# Work around a stale duplicate module map shipped by some Command Line Tools installs.
STALE=/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap
if [ -f "$STALE" ] && [ -f /Library/Developer/CommandLineTools/usr/include/swift/bridging.modulemap ]; then
  mkdir -p tools
  : > tools/empty.modulemap
  cat > tools/vfs.yaml <<EOF
{ "version": 0, "case-sensitive": "false", "roots": [
  { "type": "directory", "name": "/Library/Developer/CommandLineTools/usr/include/swift",
    "contents": [ { "type": "file", "name": "module.modulemap", "external-contents": "$PWD/tools/empty.modulemap" } ] } ] }
EOF
  SWIFT_FLAGS+=(-vfsoverlay tools/vfs.yaml)
fi

echo "▸ Compiling…"
mkdir -p build
swiftc "${SWIFT_FLAGS[@]}" MacSticky/*.swift -o build/MacSticky
strip -x build/MacSticky

echo "▸ Packaging $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/MacSticky "$APP/Contents/MacOS/MacSticky"

if [ ! -f build/AppIcon.icns ]; then
  echo "▸ Drawing icon…"
  rm -rf build/AppIcon.iconset
  swiftc "${SWIFT_FLAGS[@]}" scripts/make_icon.swift -o build/make_icon
  build/make_icon build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>MacSticky</string>
  <key>CFBundleDisplayName</key><string>MacSticky</string>
  <key>CFBundleIdentifier</key><string>app.macsticky.MacSticky</string>
  <key>CFBundleExecutable</key><string>MacSticky</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "✓ Built $APP"

if [ "${1:-}" != "--no-run" ]; then
  # Quit gracefully so any note being typed gets saved.
  if pgrep -x MacSticky >/dev/null; then
    osascript -e 'tell application id "app.macsticky.MacSticky" to quit' >/dev/null 2>&1 || pkill -x MacSticky || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x MacSticky >/dev/null || break; sleep 0.3; done
    pkill -x MacSticky 2>/dev/null || true
  fi
  rm -rf /Applications/MacSticky.app
  cp -R "$APP" /Applications/MacSticky.app
  open /Applications/MacSticky.app
  echo "✓ MacSticky is running — look for the tabs on the edge of your screen and the note icon in the menu bar."
fi
