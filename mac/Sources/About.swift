import SwiftUI

enum About {
    /// Set by build.sh from the VERSION file.
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    static let page = URL(string: "https://github.com/StarkonAbin/LLDX")!
}

struct AboutPage: View {
    var body: some View {
        Section {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112).iconShadow(112)
                Text("LLDX").font(.title.bold())
                Text("Low Latency Display Extension")
                Text("Version \(About.version)").foregroundStyle(.secondary).textSelection(.enabled)
                Text("Vibecoded by Starkon").padding(.top, 8)
                Button("Official Github") { NSWorkspace.shared.open(About.page) }.controlSize(.large)
            }.frame(maxWidth: .infinity).padding(.vertical, 14)
        }
    }
}

struct AndroidPage: View {
    @ObservedObject var installer: Installer
    var body: some View {
        Header(page: .android, text: "App not installed on your Android?\nPress to push an install to your device.")
        Section {
            if installer.devices.count > 1 {
                MenuRow("Device", "ipad.landscape", installer.devices.map(\.id), $installer.chosen) { id in installer.devices.first { $0.id == id }?.name ?? id }
                    .disabled(installer.busy)
            }
            VStack(spacing: 10) {
                Button("Install App on Device") { installer.install() }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(installer.busy || installer.devices.isEmpty)
                if installer.busy { ProgressView().controlSize(.small) }
                if !installer.hint.isEmpty {
                    Text(installer.hint).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 6)
        }
    }
}

struct VersionPage: View {
    @ObservedObject var updater: Updater
    var body: some View {
        Header(page: .version, text: "LLDX \(About.version) is installed.")
        Section {
            VStack(spacing: 10) {
                Button("Check for Updates") { updater.check() }.controlSize(.large).disabled(updater.busy)
                if !updater.message.isEmpty { Text(updater.message).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
                if updater.busy { ProgressView().controlSize(.small) }
                else if updater.canUpdate {
                    Button("Update") { updater.update() }.controlSize(.large).buttonStyle(.borderedProminent)
                    Text("LLDX will close and reopen by itself.").font(.callout).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity).padding(.vertical, 6)
        }
    }
}
