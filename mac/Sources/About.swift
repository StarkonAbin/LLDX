import SwiftUI

/// The About window: about LLDX, putting the app on a device, and updating LLDX.
struct AboutWindow: View {
    @ObservedObject var installer: Installer
    @ObservedObject var updater: Updater

    var body: some View {
        TabView {
            About().tabItem { Text("About") }
            AndroidApp(installer: installer).tabItem { Text("Android App") }
            VersionTab(updater: updater).tabItem { Text("Version") }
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

struct VersionTab: View {
    @ObservedObject var updater: Updater

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Version \(About.version)").foregroundStyle(.secondary)
            Button("Check Latest Version") { updater.check() }.controlSize(.large).disabled(updater.busy)
            if !updater.message.isEmpty { Text(updater.message).fixedSize(horizontal: false, vertical: true) }
            if updater.busy { ProgressView().controlSize(.small) }
            else if updater.canUpdate {
                Button("Update") { updater.update() }.controlSize(.large).buttonStyle(.borderedProminent)
                Text("LLDX will close and reopen by itself.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center).padding(.horizontal, 20)
    }
}
