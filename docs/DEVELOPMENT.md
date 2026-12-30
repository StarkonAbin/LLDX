# Development notes

How the project is built and why some parts work the way they do. For what LLDX is, see the [README](../README.md).

- `mac/`: menu bar app (Swift). `./build.sh` builds both apps into `mac/build/`; `./test.sh` runs the self-tests.
- `android/`: receiver app (Java). It is bundled inside the Mac app, which installs it on the device.

How it works: the Mac app captures a display with ScreenCaptureKit, encodes it in hardware (HEVC or H.264),
and sends it through `adb reverse` to the Android app, which decodes straight to the screen.
Extend mode creates a monitor with CGVirtualDisplay, an undocumented macOS feature, so a macOS update could
break it and it would not be accepted on the Mac App Store.

Needs: Apple silicon Mac with macOS 13 or later, `adb`, USB debugging on the device.
`./install.sh` switches to the latest build. `./package.sh` makes the download for a GitHub release. The App Version page in the app looks at the latest release: its tag must be `vA.B.C`, its file `LLDX-A.B.C.dmg`, and the app inside must be signed with the same certificate as the installed copy, or the update is refused.


See `../CHANGELOG.md` for what each version added. Versions are A.B.C, raised once per request with `mac/version.sh`: A (`major`) only when the owner says so, B (`feature`)
for each new feature request, C (`fix`) for each fix or revision of something that exists. Raising one resets those after
it. The receiver takes the same version whenever its code changes.

Icons come from `assets/icon.jpg` (in `mac/`: `swift tools/icons.swift && iconutil -c icns build/AppIcon.iconset -o ../assets/AppIcon.icns`). The app was first called Cable Display;
its bundle ID, Android package and certificate keep that name so permissions and updates carry over.
Builds are signed with "Cable Display Local Signing", a self-signed certificate in the login keychain, so macOS
keeps the Screen Recording permission between versions. It only identifies the app on this Mac: sharing the app
with other people needs an Apple Developer ID certificate.

Refresh rates: while streaming, `PanelRate.swift` raises the device's `peak_refresh_rate` over adb when it is below the
chosen rate; a watcher on the device restores it when the connection ends. If the panel still refuses, the receiver steps
down to the next rate. `tools/panel.sh NAME` measures what the screen really shows.

Aspect ratio: tapping the Android screen opens the choices (`Aspect.java`, `CropView.java`). The receiver reports the chosen
area as its screen size, and the Mac rebuilds the extra display in that shape (`Modes.carry`).
