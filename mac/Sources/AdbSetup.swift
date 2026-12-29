import Security
import SwiftUI

/// Fetches adb from Google when this Mac does not have it. Used on the main thread.
final class AdbSetup: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let source = URL(string: "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip")!
    static let terms = URL(string: "https://developer.android.com/studio/terms")!
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LLDX")

    @Published private(set) var busy = false
    @Published private(set) var progress: Double?
    @Published private(set) var message = ""
    var onReady: (() -> Void)?

    private let source: URL, folder: URL
    private var finished = false

    init(source: URL = AdbSetup.source, folder: URL = AdbSetup.folder) { self.source = source; self.folder = folder }

    func start() {
        guard !busy else { return }
        busy = true; finished = false; progress = 0
        message = "Downloading from Google…"
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        let s = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        s.downloadTask(with: source).resume()
        s.finishTasksAndInvalidate()
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten n: Int64, totalBytesExpectedToWrite all: Int64) {
        guard all > 0 else { return }
        DispatchQueue.main.async { if self.busy { self.progress = Double(n) / Double(all) } }
    }

    /// The file only exists until this returns, so everything is done here, off the main thread.
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo file: URL) {
        if let h = t.response as? HTTPURLResponse, h.statusCode != 200 { return end("Google's server answered with error \(h.statusCode). Try again later.") }
        DispatchQueue.main.async { self.progress = nil; self.message = "Checking and installing…" }
        end(unpack(file))
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        if let e { end("Could not download: \(e.localizedDescription)") }
    }

    private func end(_ problem: String?) {
        DispatchQueue.main.async { [self] in
            guard !finished else { return }
            finished = true; busy = false; progress = nil
            message = problem ?? "Ready."
            if problem == nil { onReady?() }
        }
    }

    /// Returns what went wrong, or nil.
    private func unpack(_ zip: URL) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let temp = folder.appendingPathComponent("new-" + UUID().uuidString)
            defer { try? fm.removeItem(at: temp) }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-x", "-k", zip.path, temp.path]
            p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            let tools = temp.appendingPathComponent("platform-tools"), adb = tools.appendingPathComponent("adb")
            guard p.terminationStatus == 0, fm.fileExists(atPath: adb.path) else { return "The download was damaged. Try again." }
            guard Self.isFromGoogle(adb) else { return "The download was not signed by Google, so it was not used." }
            let final = folder.appendingPathComponent("platform-tools")
            try? fm.removeItem(at: final)
            try fm.moveItem(at: tools, to: final)
            return nil
        } catch { return "Could not install: \(error.localizedDescription)" }
    }

    /// Intact, and signed with Google's Apple developer identity.
    static func isFromGoogle(_ file: URL) -> Bool {
        var code: SecStaticCode?, rule: SecRequirement?
        let text = "identifier adb and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = EQHXZ8M8AV"
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), rule) == errSecSuccess
    }
}

struct SetupView: View {
    @ObservedObject var setup: AdbSetup

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "cable.connector").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("One more thing to set up").font(.title2.bold())
            Text("LLDX uses adb, a free tool from Google, to reach your Android device over the cable. LLDX can download it for you (about 17 MB).")
                .fixedSize(horizontal: false, vertical: true)
            Button("Agree and Set Up") { setup.start() }
                .controlSize(.large).keyboardShortcut(.defaultAction).disabled(setup.busy)
            HStack(spacing: 4) {
                Text("By continuing you accept")
                Link("Google's terms", destination: AdbSetup.terms)
            }.font(.callout).foregroundStyle(.secondary)
            if setup.busy { ProgressView(value: setup.progress).frame(width: 220) }
            if !setup.message.isEmpty {
                Text(setup.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center).padding(28).frame(width: 380)
    }
}
