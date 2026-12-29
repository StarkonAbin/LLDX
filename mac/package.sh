#!/bin/zsh
# Makes the download for a GitHub release: build/LLDX-VERSION.dmg
set -e
cd "${0:A:h}"
VARIANT=release ./build.sh
OUT="build/LLDX-$(cat VERSION).dmg"; STAGE=$(mktemp -d)
mv build/LLDX.next "$STAGE/LLDX.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
hdiutil create -quiet -volname LLDX -srcfolder "$STAGE" -format UDZO "$OUT"
rm -rf "$STAGE" # A second copy of the app must not stay on this Mac
shasum -a 256 "$OUT"
