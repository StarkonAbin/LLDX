<p align="center"><img src="docs/images/icon.png" width="170" alt="LLDX icon"></p>

<h1 align="center">LLDX</h1>
<p align="center"><b>Low Latency Display Extension</b><br>Use your Android tablet or phone as a second screen for your Mac, over a USB cable.</p>

<p align="center"><img src="docs/images/mac-and-tablet.png" width="900" alt="A MacBook showing LLDX Settings, connected by a USB cable to an Android tablet that shows a second screen at 165 Hz"></p>

## What is LLDX?

LLDX (Low Latency Display Extension) is similar to Apple Sidecar, but for **Android tablets and phones**, through a **wired connection**. Plug your device into your Mac, choose Mirror or Extend, and it becomes a display.

It has two parts: a menu bar app for the Mac, and a small receiver app for Android, which the Mac app installs for you.

LLDX shows your Mac's picture only. It does not send sound, and touching the device does not control the Mac.

## All LLDX functions

<p align="center"><img src="docs/images/settings.png" width="900" alt="The LLDX Settings window on its Display page, with a connected tablet and its aspect ratio, resolution, refresh rate and larger text settings"></p>

### On the Mac

- **Mirror:** show the same picture as your Mac's screen.
- **Extend:** use the device as an extra display with its own space for windows.
- **Asks when you plug in:** LLDX finds the device, opens the receiver, and asks how you want to use it. It remembers your last settings for each device.
- **One Settings window,** laid out like the Mac's System Settings: Display, How to Connect, Android App, App Version and About. Open it with **Display Preferences** or **About LLDX** in the menu.
- **Display settings for each device,** which you can change even when it isn't connected. LLDX remembers a device after its first connection. **New Devices** sets what a device starts with.
  - **Aspect ratio:** Native, 21:9, 18:9, 16:9, 16:10, 5:4 or 4:3.
  - **Resolution:** the device's own resolution and smaller sizes. Only sizes the device can play are offered.
  - **Refresh rate:** 30, 60, 90, 120, 144, 165 or 185 Hz, depending on the device, the resolution and the Mac.
  - **Larger text (Retina):** sharper, larger text when extending.
- **Live performance** in the menu bar menu while streaming.
- **Installs and updates the Android app** over the cable, after asking you. You can also press **Install App on Device** in **Settings > Android App**. If the device has several profiles, such as Work, it goes to the one you are using.
- **Sets up `adb` for you:** if your Mac doesn't have Google's tool for connecting to Android devices, LLDX offers to download it from Google. No Terminal needed.
- **Updates itself when you ask:** press **Check for Updates** in **Settings > App Version**. If there is a newer version, **Update** installs it and reopens LLDX.
- **Official Github** button in **Settings > About**, which opens this page.
- **High refresh rate:** if the device's refresh rate limit is lower than the rate you chose, LLDX raises it while streaming and puts it back afterwards.

### On the Android device

- **Aspect ratio button:** the same ratios as on the Mac, plus **Custom**. Drag the corners to fit the picture to your screen, with the aspect ratio and resolution shown as you drag. This is useful for phones with rounded corners.
- **Performance button:** shows a small green fps counter at the top left. It reads 0 when nothing on the screen is moving, because unchanged pictures are not sent again.
- **Out of the way:** the buttons fade when not in use. Tap the screen to bring them back.

## How does LLDX work?

1. **Capture:** the Mac app captures the screen with Apple's ScreenCaptureKit. For Extend, it first creates a virtual display, which macOS treats like a real monitor.
2. **Compress:** the Mac's video hardware compresses each picture (HEVC, or H.264 for devices without HEVC).
3. **Send:** the video travels over the USB cable using `adb`, Google's tool for connecting to Android devices.
4. **Show:** the device's video hardware decodes it straight to the screen, then tells the Mac it is done. If the device falls behind, LLDX skips pictures instead of letting a delay build up.

## Tested devices

| Device | Resolution | Refresh rate |
|---|---|---|
| Lenovo Legion Tab Gen 3 (2025) | 2560 × 1600 | 165 Hz |
| iQOO 15 | 3168 × 1440 | 120 Hz |
| iQOO 15R | 2750 × 1260 | 120 Hz |
| Samsung Galaxy Tab A9+ 5G | 1728 × 1080 | 90 Hz |

These are the settings LLDX has been used with, on an Apple M1 Mac. Other Android devices should work too, but have not been tried.

## Is it safe?

**What LLDX does to protect you**

- **Your screen stays between your Mac and your device.** The video goes through the cable, not over Wi-Fi or the internet. LLDX has no account, ads, analytics or server. It goes online only when you ask: to download `adb` from Google during setup, and to look for or install a new version from GitHub. It checks who signed each download before using it.
- **Only accepts local connections.** The Mac app listens only on the Mac itself, and a connection must present a pairing token, so other programs can't simply connect and watch.
- **Doesn't record.** Pictures are streamed, not saved.
- **The code is all here,** so you can read it or build it yourself.

**What you should know before using it**

- **The Mac app needs the Screen Recording permission,** because showing your screen elsewhere requires capturing it.
- **The Android app asks for network access.** It uses it only to reach the USB connection, at the device's own local address.
- **It needs USB debugging.** This is a powerful setting: a computer you approve can install apps and read data on the device. Only approve computers you trust, and turn it off when you don't need it.
- **It uses an undocumented macOS feature** to create the extra display. A macOS update could break Extend.
- **It has not had an independent security review,** and it is not signed with an Apple Developer ID or available in an app store. Treat it as a hobby project.

## Getting started

**[Download LLDX for Mac](https://github.com/StarkonAbin/LLDX/releases/latest)** (the Android app is included)

You need an Apple silicon Mac with macOS 13 or later, an Android 8.0 or later tablet or phone, and a USB cable that carries data. The first setup may need an internet connection, to download `adb`.

**On the Mac**

1. Open the downloaded file and drag **LLDX** to **Applications**.
2. Open LLDX. macOS will block it the first time, because LLDX is not registered with Apple. If you are happy to trust it, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. The download window also has a guide, **How to open LLDX**, with a button that takes you to the right setting.

   <img src="docs/images/open-anyway.png" width="480" alt="Privacy &amp; Security settings: LLDX was blocked to protect your Mac, with an Open Anyway button">

3. If LLDX offers to set up `adb`, Google's tool for connecting to Android devices, click **Agree and Set Up**. It downloads about 17 MB from Google. This only appears if your Mac doesn't have `adb` yet.
4. Allow LLDX under **Privacy & Security > Screen Recording**, then reopen it. It appears in the menu bar.

**On the Android device**

1. Turn on **Developer options**: in Settings, find the **Build number** and tap it seven times.
2. In Developer options, turn on **USB debugging**.
3. Plug in the cable and accept the prompt.

The Mac then offers to install the Android app. If it doesn't, click the LLDX icon in the menu bar, open **Settings > Android App** and press **Install App on Device**. After that, choose **Mirror** or **Extend**.

### Build it yourself

You also need Apple's Command Line Tools, JDK 17, the Android SDK (API 34) and Gradle 8.9. Run `gradle assembleDebug` once in `android/` to download its dependencies, then run `./build.sh` and `./install.sh` in `mac/`.

More detail is in the [development notes](docs/DEVELOPMENT.md), and each version's changes are in the [changelog](CHANGELOG.md).

## How was it created?

LLDX was vibecoded by **Starkon** using **Claude**: the ideas, direction and testing on real devices came from Starkon, and the code was written by Claude. The icon was generated with **Gemini**.

LLDX is an independent project and is not affiliated with Apple, Google, Lenovo or Samsung.
