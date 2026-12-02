#!/bin/bash
# Builds GrantedSocketProbe.app (same entitlements as a typical App Store link router) into ../../build/
set -euo pipefail; cd "$(dirname "$0")"
app=../../build/GrantedSocketProbe.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"; swiftc -O main.swift -o "$app/Contents/MacOS/GrantedSocketProbe"
codesign -s - -f --entitlements probe.entitlements "$app" 2>/dev/null; echo "built $app"
