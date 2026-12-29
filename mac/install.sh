#!/bin/zsh
# Closes LLDX if it is open, replaces it with the latest build and opens it.
set -e
cd "${0:A:h}"
NEXT="build/LLDX.next"; APP="dist/LLDX.app"
if [[ -d $NEXT ]]; then
  codesign -v "$NEXT"
  if P=$(pgrep -x 'LLDX|CableDisplay'); then
    pkill -P $P -x adb || true
    kill $P
    for i in {1..50}; do pgrep -x 'LLDX|CableDisplay' >/dev/null || break; sleep 0.1; done
  fi
  mkdir -p dist; rm -rf "$APP" "dist/Cable Display.app" # the app's former name
  mv "$NEXT" "$APP"
fi
open "$APP"
echo "Opened LLDX $(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
