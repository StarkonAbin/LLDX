import SwiftUI

/// The How to Connect page: from a new device to a picture on it.
struct ConnectPage: View {
    private static let steps = [
        ("Turn on Developer options", "On your Android device, open Settings and find Build number, usually in About phone or About tablet. Tap it seven times."),
        ("Turn on USB debugging", "Still in Settings, open Developer options, often found under System, and switch on USB debugging."),
        ("Plug in the cable", "Connect the device to your Mac with a USB cable that carries data. Unlock the device and tap Allow when it asks about USB debugging."),
        ("Install the Android app", "Your Mac offers to install LLDX on the device. Click Install. You can also do this on the Android App page."),
        ("Choose Mirror or Extend", "Mirror shows the same picture as your Mac. Extend gives you an extra screen. The first time, macOS asks you to allow Screen Recording. Allow it, then reopen LLDX."),
    ]
    private static let help = [
        ("cable.connector", "Try another cable or USB port. Some cables only charge."),
        ("lock.open", "Unlock the device and look for the USB debugging question."),
        ("xmark.app", "Quit other apps that connect to Android devices, such as a phone maker's PC suite."),
    ]

    var body: some View {
        Header(page: .connect, text: "Set up an Android phone or tablet as a screen for your Mac. You only need to do steps 1 to 4 once for each device.")
        Section {
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(i + 1)").font(.callout.bold()).foregroundStyle(.white).frame(width: 24, height: 24)
                        .background(Page.connect.color.gradient, in: Circle()).iconShadow(24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.0).font(.headline)
                        Text(s.1).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(.vertical, 3).accessibilityElement(children: .combine)
            }
        }
        Section("Device not showing up?") {
            ForEach(Self.help, id: \.1) { symbol, text in
                HStack(spacing: 12) {
                    Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 24).iconShadow(16)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
