#!/bin/zsh
# Makes the download for a GitHub release: build/LLDX-VERSION.dmg
# Its window explains how to open LLDX, because LLDX itself can't while macOS is blocking it. Finder arranges the
# window, so macOS may ask once to let this control Finder.
set -e
cd "${0:A:h}"
VARIANT=release ./build.sh
OUT="build/LLDX-$(cat VERSION).dmg"; NAME="LLDX $(cat VERSION)"; STAGE=$(mktemp -d); VOL=
[[ ! -e "/Volumes/$NAME" ]] || { echo "eject \"$NAME\" first: Finder finds disks by name"; exit 1; }
trap '[[ -z $VOL ]] || hdiutil detach -quiet -force "$VOL"; rm -rf "$STAGE"' EXIT # No second copy of the app may stay
F="$STAGE/files"; mkdir -p "$F/.background"
mv build/LLDX.next "$F/LLDX.app"
ln -s /Applications "$F/Applications"
swift dmg/background.swift "$F/.background/window.tiff"
sips -Z 192 -s format png ../docs/images/icon.png --out "$STAGE/icon.png" >/dev/null
python3 - "$STAGE/icon.png" ../docs/images/open-anyway.png "$F/How to open LLDX.html" <<'P'
import base64, sys
s = open("dmg/guide.html").read()
for name, path in (("{{ICON}}", sys.argv[1]), ("{{SHOT}}", sys.argv[2])):
    s = s.replace(name, "data:image/png;base64," + base64.b64encode(open(path, "rb").read()).decode())
open(sys.argv[3], "w").write(s)
P
hdiutil create -quiet -volname "$NAME" -srcfolder "$F" -fs HFS+ -format UDRW "$STAGE/rw.dmg"
VOL=$(hdiutil attach -noautoopen -readwrite "$STAGE/rw.dmg" | grep -o '/Volumes/.*')
osascript - "$NAME" <<'A'
on run argv
  with timeout of 60 seconds
    tell application "Finder"
      tell disk (item 1 of argv)
        open
        delay 1
        set w to container window
        set current view of w to icon view
        set toolbar visible of w to false
        set statusbar visible of w to false
        set bounds of w to {200, 120, 860, 648}
        set o to icon view options of w
        set arrangement of o to not arranged
        set icon size of o to 104
        set text size of o to 13
        set background picture of o to file ".background:window.tiff"
        set position of item "LLDX.app" to {180, 135}
        set position of item "Applications" to {480, 135}
        set position of item "How to open LLDX.html" to {550, 355}
        update without registering applications
        delay 2
        close
      end tell
    end tell
  end timeout
end run
A
for i in {1..20}; do [[ -s "$VOL/.DS_Store" ]] && break; sleep 0.5; done; [[ -s "$VOL/.DS_Store" ]]
sync; hdiutil detach -quiet "$VOL"; VOL=
rm -f "$OUT"; hdiutil convert -quiet "$STAGE/rw.dmg" -format UDZO -o "$OUT"
shasum -a 256 "$OUT"
