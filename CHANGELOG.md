# LLDX changelog

A.B.C: A is set by the owner, B is a new feature, C is a fix or revision. Before 0.3.0 the last number rose with every build.

## 0.6.0
Everything new since 0.5.0, including the smaller 0.5.1 to 0.5.3 updates below.

**New**
- **No Homebrew or Terminal needed:** if your Mac doesn't have `adb`, LLDX offers to download it from Google, and checks Google's signature before using it.
- **Install App on Device:** a new Android App tab in About LLDX puts the app on your device if it is missing.
- **Official Github:** a button in About LLDX that opens this page.
- **Help with opening LLDX:** the download window shows what to do when macOS blocks LLDX, with a guide whose **Take Me There** button opens the right setting.
- **90 Hz at larger sizes** on tablets whose video chip is faster than it promises (Samsung SM-X216B).

**Fixed**
- Tablets whose screen is larger than their video chip can handle (Samsung SM-X216B) now work: only sizes that fit are offered.
- If the Android app was only in another profile, such as Work or Private space, the Mac waited forever instead of offering to install it.
- Installing the Android app while LLDX was streaming could get stuck.
- The Mac app keeps trying when its port is briefly taken, instead of never connecting.
- LLDX says so when the Android app can't be opened.

## 0.5.3
- The Mac app checks and installs the Android app for the profile in use. Before, a copy in another profile (Work, Private space) made it wait forever instead of offering to install.
- It says so when the Android app can't be opened.

## 0.5.2
- 90 Hz at larger sizes on tablets whose video chip is faster than it promises (Samsung SM-X216B).

## 0.5.1
- Works on tablets whose screen is larger than their video chip can handle (Samsung SM-X216B): only sizes that fit are offered.
- The Mac app keeps trying when its port is briefly taken, instead of never connecting.

## 0.5.0
- Android: a performance button next to the aspect ratio button turns a small green fps counter at the top left on and off.

## 0.4.3
- Android: the aspect ratio choices now sit behind a settings button at the top right, which fades away when not in use.

## 0.4.2
- The menu row that opens the display window is now "Display Preferences", with the aspect ratio icon.

## 0.4.1
- Aspect ratio moved from the menu to the Mirror or Extend window, above Resolution.

## 0.4.0
- Aspect Ratio menu in the Mac app (everything except Custom, which is set on the device).

## 0.3.0
- Aspect ratio selector in the Android app: Native, 21:9, 18:9, 16:9, 16:10, 5:4, 4:3, and Custom with draggable corners.
- Small display sizes no longer stop the stream when larger text is on.
- Built and tested as 0.2.12 to 0.2.15.

## 0.2.x
- Renamed from Cable Display to LLDX, with a new icon and an About page.
- 120, 144, 165 and 185 Hz on compatible devices; the device's refresh limit is raised while streaming.
- Icons in the menu.
