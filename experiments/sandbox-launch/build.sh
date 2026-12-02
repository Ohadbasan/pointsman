#!/bin/bash
# Builds SandboxProbe.app (sandboxed, ad-hoc signed) into ../../build/
set -euo pipefail; cd "$(dirname "$0")"
app=../../build/SandboxProbe.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"; swiftc -O main.swift -o "$app/Contents/MacOS/SandboxProbe"
codesign -s - -f --entitlements sandbox.entitlements "$app"; echo "built $app"
