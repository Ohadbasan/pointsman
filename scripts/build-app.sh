#!/usr/bin/env bash
# Builds Pointsman.app (and the benchmark Sink.app) into ./build, ad-hoc signed.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
# UNIVERSAL=1 builds arm64 + x86_64 (release zips); default is this Mac's architecture.
ARCH=(); [ "${UNIVERSAL:-}" = 1 ] && ARCH=(--arch arm64 --arch x86_64)
swift build -c "$CONFIG" ${ARCH[@]+"${ARCH[@]}"} --product Pointsman
swift build -c "$CONFIG" ${ARCH[@]+"${ARCH[@]}"} --product Sink
swift build -c "$CONFIG" ${ARCH[@]+"${ARCH[@]}"} --product pmprobe
BIN="$(swift build -c "$CONFIG" ${ARCH[@]+"${ARCH[@]}"} --show-bin-path)"
mkdir -p build

bundle() { # name executable plist [entitlements]
  local app="build/$1.app"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS"
  cp "$BIN/$2" "$app/Contents/MacOS/$1"
  cp "$3" "$app/Contents/Info.plist"
  if grep -q CFBundleIconFile "$3"; then mkdir -p "$app/Contents/Resources"; cp Resources/AppIcon.icns "$app/Contents/Resources/"; fi
  # Ship the Chrome extension inside the app, so Homebrew installs can "Load unpacked" it without a clone.
  if [ "$1" = Pointsman ]; then cp -R Extensions/Chrome "$app/Contents/Resources/ChromeExtension"; fi
  codesign --force --sign - ${4:+--entitlements "$4"} "$app" >/dev/null
  # Make LaunchServices aware of the app's URL schemes without launching it.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
  echo "built $app"
}

bundle Pointsman Pointsman Resources/Pointsman-Info.plist
bundle Sink Sink Resources/Sink-Info.plist
# Verification build: same binary, separate identity (see .claude/skills/verify-pointsman).
bundle "Pointsman Verify" Pointsman Resources/Pointsman-Verify-Info.plist
cp "$BIN/pmprobe" build/pmprobe
echo "built build/pmprobe"
