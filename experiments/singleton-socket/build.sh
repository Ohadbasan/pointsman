#!/bin/bash
# Builds SocketProbe-<variant>.app for each *.entitlements (all sandboxed) into ../../build/
set -euo pipefail; cd "$(dirname "$0")"
swiftc -O main.swift -o /tmp/SocketProbe.$$
for e in *.entitlements; do v="${e%.entitlements}"; app="../../build/SocketProbe-$v.app"
  rm -rf "$app"; mkdir -p "$app/Contents/MacOS"; cp /tmp/SocketProbe.$$ "$app/Contents/MacOS/SocketProbe"
  cat > "$app/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.pointsman.socketprobe.$v</string><key>CFBundleExecutable</key><string>SocketProbe</string>
<key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>
PL
  codesign -s - -f --entitlements "$e" "$app" 2>/dev/null; echo "built $app"; done
rm -f /tmp/SocketProbe.$$
