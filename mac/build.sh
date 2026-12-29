#!/bin/zsh
# Builds the Android receiver and "LLDX.app" (which contains it). VARIANT=release makes the version to share.
set -e
cd "${0:A:h}"
VARIANT=${VARIANT:-debug}
export JAVA_HOME=${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}
GRADLE=${GRADLE:-$(find ~/.gradle/wrapper/dists -type f -path '*/bin/gradle' | head -1)}
sum() { find "$@" -type f ! -name .DS_Store | LC_ALL=C sort | tr '\n' '\0' | xargs -0 shasum | shasum | cut -d' ' -f1 }
# The version is raised by hand, once per request, with ./version.sh. Rebuilding never changes it.
G=../android/app/build.gradle
NEW=$(sum Sources ../assets ../android/app/src); NEWA=$(sum ../android/app/src)
VN=$(cat VERSION)
# Android only accepts an update with a higher versionCode, and the Mac app compares it to offer one.
# A fresh copy of the code has no hash yet, and its number is already right.
if [[ -f .android-hash && $NEWA != "$(cat .android-hash)" ]]; then
  VC=$(sed -n 's/.*versionCode \([0-9]*\).*/\1/p' $G)
  sed -i '' "s/versionCode .*/versionCode $((VC + 1))/; s/versionName .*/versionName \"$VN\"/" $G
fi

# The two halves do not depend on each other, so build them at the same time.
(cd ../android && "$GRADLE" --offline -q assemble${(C)VARIANT}) & ANDROID=$!
# Build beside the installed app, under a name macOS will not open; ./install.sh swaps it in.
# Only one real copy may exist: with several, macOS can reopen an old one after a permission change.
APP="build/LLDX.next"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build
clang -c -fobjc-arc -mmacosx-version-min=13.0 Sources/VirtualDisplay.m -o build/VirtualDisplay.o
swiftc -O -swift-version 5 -target arm64-apple-macosx13.0 -import-objc-header Sources/VirtualDisplay.h \
  Sources/*.swift build/VirtualDisplay.o -o "$APP/Contents/MacOS/LLDX"
wait $ANDROID
cp ../android/app/build/outputs/apk/$VARIANT/app-$VARIANT.apk "$APP/Contents/Resources/receiver.apk"
cp ../assets/AppIcon.icns "$APP/Contents/Resources/"
VC=$(sed -n 's/.*versionCode \([0-9]*\).*/\1/p' ../android/app/build.gradle)
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.cabledisplay.mac</string>
<key>CFBundleName</key><string>LLDX</string>
<key>CFBundleExecutable</key><string>LLDX</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VN</string>
<key>CFBundleVersion</key><string>$VN</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>ReceiverVersion</key><string>$VC</string>
</dict></plist>
P
# The certificate keeps the app's first name: a different one would lose the permission.
# A fixed certificate makes macOS treat every build as the same app, so it keeps the Screen Recording
# permission. Without it, fall back to an ad-hoc signature (permission must be reset after each build).
CERT="Cable Display Local Signing"
HASH=$(security find-identity -p codesigning | awk -v n="\"$CERT\"" 'index($0, n) {print $2; exit}')
[[ -n $HASH ]] || echo "warning: \"$CERT\" not found; signing ad hoc"
codesign --force --sign "${HASH:--}" "$APP"
# Forgetting to raise the version would ship two different apps under one number.
[[ $NEW == "$(cat .version-hash 2>/dev/null)" || $VN != "$(cat .version-last 2>/dev/null)" ]] ||
  echo "note: code changed but the version is still $VN (fine while working on one request)"
echo $NEW > .version-hash; echo $VN > .version-last; echo $NEWA > .android-hash
echo "Built version $VN. Run ./install.sh to switch to it."
