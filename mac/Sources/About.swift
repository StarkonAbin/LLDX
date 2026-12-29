import SwiftUI

struct About: View {
    /// Set by build.sh, which raises it whenever the code has changed.
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("LLDX").font(.title.bold())
            Text("Low Latency Display Extension")
            Text("Version \(About.version)").foregroundStyle(.secondary).textSelection(.enabled)
            Text("Vibecoded by Starkon").padding(.top, 8)
        }
        .padding(28).frame(width: 280)
    }
}
