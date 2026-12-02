#!/bin/bash
# Builds RelayProbe.app (sandboxed + network.server, ad-hoc signed) into ../../build/
set -euo pipefail; cd "$(dirname "$0")"
app=../../build/RelayProbe.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"; swiftc -O main.swift -o "$app/Contents/MacOS/RelayProbe"
codesign -s - -f --entitlements relay.entitlements "$app"; echo "built $app"
