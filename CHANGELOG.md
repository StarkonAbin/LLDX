# LLDX changelog

A.B.C: A is set by the owner, B is a new feature, C is a fix or revision. Before 0.3.0 the last number rose with every build.

## 0.10.0
- Settings has a How to Connect page: five steps for setting up a device, and what to try if it does not show up.
- Tablets are drawn upright in Settings, like phones.

## 0.9.3
- The device in Settings is dark gray with a soft shadow, and has more space below it.

## 0.9.2
- The device in Settings is a simple outline, like the one in LLDX's icon.

## 0.9.1
- The menu has Display Preferences and About LLDX, which open Settings at those pages, instead of a separate Settings item.
- Settings shows a picture of the device with its name, resolution and refresh rate above the pages, and has less empty space at the top.

## 0.9.0
- One Settings window, laid out like System Settings: Display, Android App, App Version and About. It replaces the separate Display Preferences and About windows. "Display Preferences" in the menu opens it at Display.
- Display settings can be changed while a device is unplugged. LLDX remembers each device after its first connection, and sends it a new aspect ratio when it is next used.
- "New Devices" sets what a device starts with the first time it is connected.
- "Check Latest Version" is now "Check for Updates".

## 0.8.4
Everything new since 0.7.0. Versions 0.8.0 to 0.8.3 were not published.

**New**
- **Update from inside LLDX:** the About window has a Version tab. "Check Latest Version" looks for a newer LLDX on GitHub, and "Update" installs it and reopens LLDX. A download is only used if it is signed by the same maker as the installed copy.
- **New icon** for the Mac and Android apps, showing a tablet beside the Mac.

**Improved**
- The window for choosing how to use a device is now titled Display Preferences. The device name and checkbox are centred, each setting has an icon, and the menus are the same size.

**Fixed**
- Display Preferences and About LLDX open beside each other instead of on top of each other.

## 0.7.0
- LLDX offers to download adb from Google when the Mac does not have it, so nobody needs Homebrew or Terminal. It checks Google's signature before using it.
- The About tab has an "Official Github" button that opens LLDX's page.
- The download window shows how to open LLDX when macOS blocks it, with a guide whose "Take Me There" button opens the right settings page.

## 0.6.0
- The About window has two tabs: About, and Android App with an "Install App on Device" button.
- Installing the Android app while LLDX is streaming no longer gets stuck.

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
