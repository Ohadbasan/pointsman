#!/bin/bash
# Builds Probe.app (sandboxed, ad-hoc signed) into ../../build/. See docs/EXPERIMENTS.md §7e.
# Usage: open -n build/Probe.app --args <method> <browser.app> <url> <profile dir>
# Methods: openapp, openapp-new, openurls, openurls-new, ws-legacy, ls-openurlspec, unixtask, write-scripts.
# unixtask needs ~/Library/Application Scripts/dev.pointsman.sbxprobe2/open.sh containing: exec /usr/bin/open "$@"
# trace.sh <seconds> prints each new browser process and its argv (needs bash 4+; edit its grep for the browser path).
set -euo pipefail; cd "$(dirname "$0")"
app=../../build/Probe.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"; swiftc -O main.swift -o "$app/Contents/MacOS/Probe"
codesign -s - -f --entitlements sandbox.entitlements "$app"; echo "built $app"
