#!/usr/bin/env bash
# Builds Pointsman and installs it to /Applications, replacing (and restarting) a running copy.
# Safe to re-run. Does not change the default browser: macOS asks the user for that.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh >/dev/null
if pgrep -f '/Applications/Pointsman.app/Contents/MacOS/Pointsman' >/dev/null; then
  osascript -e 'tell application id "dev.pointsman.Pointsman" to quit' >/dev/null 2>&1 || true
  sleep 1
  pkill -f '/Applications/Pointsman.app/Contents/MacOS/Pointsman' || true
fi
rm -rf /Applications/Pointsman.app
cp -R build/Pointsman.app /Applications/
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Pointsman.app
open /Applications/Pointsman.app
echo "installed /Applications/Pointsman.app"
