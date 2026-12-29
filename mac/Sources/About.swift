import SwiftUI

/// The About window, with one tab about LLDX and one for putting the app on a device.
struct AboutWindow: View {
    @ObservedObject var installer: Installer

    var body: some View {
        TabView {
            About().tabItem { Text("About") }
            AndroidApp(installer: installer).tabItem { Text("Android App") }
        }
        .padding(16).frame(width: 360, height: 335)
    }
}

struct About: View {
    /// Set by build.sh from the VERSION file.
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    static let page = URL(string: "https://github.com/StarkonAbin/LLDX")!

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("LLDX").font(.title.bold())
            Text("Low Latency Display Extension")
            Text("Version \(About.version)").foregroundStyle(.secondary).textSelection(.enabled)
            Text("Vibecoded by Starkon").padding(.top, 8)
            Button("Official Github") { NSWorkspace.shared.open(About.page) }
        }
    }
}

struct AndroidApp: View {
    @ObservedObject var installer: Installer

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "apps.iphone.badge.plus").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("App not installed on your Android?\nPress to push an install to your device.")
            if installer.devices.count > 1 {
                Picker("Device", selection: $installer.chosen) {
                    ForEach(installer.devices) { Text($0.name).tag($0.id) }
                }.disabled(installer.busy).frame(width: 260)
            }
            Button("Install App on Device") { installer.install() }
                .controlSize(.large).buttonStyle(.borderedProminent)
                .disabled(installer.busy || installer.devices.isEmpty)
            Text(installer.hint).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center).padding(.horizontal, 20)
    }
}
