#!/bin/zsh
# Closes LLDX if it is open, replaces the one in Applications with the latest build and opens it.
# Keep only that copy: with several, macOS can open an old one.
set -e
cd "${0:A:h}"
NEXT="build/LLDX.next"; APP="/Applications/LLDX.app"
if [[ -d $NEXT ]]; then
  codesign -v "$NEXT"
  if P=$(pgrep -x 'LLDX|CableDisplay'); then
    pkill -P $P -x adb || true
    kill $P
    for i in {1..50}; do pgrep -x 'LLDX|CableDisplay' >/dev/null || break; sleep 0.1; done
  fi
  rm -rf "$APP"
  mv "$NEXT" "$APP"
fi
open "$APP" 2>/dev/null || { sleep 2; open "$APP"; } # macOS can refuse for a moment after the swap
echo "Opened LLDX $(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
