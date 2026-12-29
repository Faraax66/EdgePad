#!/bin/bash
# Usage: ./build.sh          build only
#        ./build.sh install  build, copy to /Applications and open
set -euo pipefail
cd "$(dirname "$0")"

APP=build/EdgePad.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos15.0" \
  Sources/*.swift -o "$APP/Contents/MacOS/EdgePad"

# A fixed certificate keeps permissions across rebuilds.
if security find-identity -p codesigning | grep -q "EdgePad Dev"; then
  codesign --force --sign "EdgePad Dev" "$APP"
else
  echo "Note: no 'EdgePad Dev' certificate, signing ad-hoc (permissions reset after rebuilds)."
  codesign --force --sign - "$APP"
fi
echo "Built $APP"

if [ "${1:-}" = "install" ]; then
  pkill -x EdgePad || true
  rm -rf /Applications/EdgePad.app
  cp -R "$APP" /Applications/
  open /Applications/EdgePad.app
fi
