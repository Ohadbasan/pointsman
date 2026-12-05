#!/usr/bin/env bash
# Builds a universal Pointsman.app, zips it to build/Pointsman-<version>.zip and prints its sha256.
# Publish: gh release create v<version> build/Pointsman-<version>.zip, then update the cask in
# github.com/Ohadbasan/homebrew-pointsman (version + sha256).
set -euo pipefail
cd "$(dirname "$0")/.."
UNIVERSAL=1 ./scripts/build-app.sh >/dev/null
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" build/Pointsman.app/Contents/Info.plist)
zip="build/Pointsman-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent build/Pointsman.app "$zip"
lipo -archs build/Pointsman.app/Contents/MacOS/Pointsman
echo "$zip"
shasum -a 256 "$zip"
