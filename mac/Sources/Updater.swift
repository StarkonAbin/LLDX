import AppKit
import CryptoKit
import Security

/// Finds the latest LLDX on GitHub and puts it in place of this one. Used on the main thread.
final class Updater: ObservableObject {
    struct Failure: LocalizedError { let errorDescription: String? }
    private struct Release: Decodable {
        struct Asset: Decodable { let name: String, digest: String?, browser_download_url: URL }
        let tag_name: String, assets: [Asset]
        var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }
    }

    static let latest = URL(string: "https://api.github.com/repos/StarkonAbin/LLDX/releases/latest")!

    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var canUpdate = false
    /// The new version is in place: open it.
    var onInstalled: (() -> Void)?

    private let app: URL, version: String, source: URL
    private var found: Release?

    init(app: URL = Bundle.main.bundleURL, version: String = About.version, source: URL = Updater.latest) {
        self.app = app; self.version = version; self.source = source
    }

    func check(then: (() -> Void)? = nil) {
        guard !busy else { return }
        busy = true; canUpdate = false; found = nil
        message = "Checking…"
        Task { @MainActor in
            do {
                let r = try await Self.fetch(source)
                if r.version.compare(version, options: .numeric) == .orderedDescending {
                    found = r; canUpdate = true
                    message = "There's a new update for LLDX, version \(r.version)"
                } else { message = "You have the latest version \(version) installed" }
            } catch { message = "Could not check for updates. \(error.localizedDescription)" }
            busy = false
            then?()
        }
    }

    func update() {
        guard !busy, let r = found else { return }
        busy = true
        message = "Updating to version \(r.version)…"
        Task { @MainActor in
            do {
                try await Self.install(r, over: app)
                canUpdate = false
                message = "Updated to version \(r.version). Reopening LLDX…"
                busy = false
                onInstalled?()
            } catch {
                message = "Could not update. \(error.localizedDescription)"
                busy = false
            }
        }
    }

    /// Opens the app again once this one has closed.
    static func reopen(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\" || { sleep 2; open \"$2\"; }",
                       "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    // MARK: Off the main thread

    private static func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }

    private static func accept(_ r: URLResponse) throws {
        if let h = r as? HTTPURLResponse, h.statusCode != 200 {
            throw Failure(errorDescription: "GitHub answered with error \(h.statusCode). Try again later.")
        }
    }

    private static func fetch(_ url: URL) async throws -> Release {
        let (data, response) = try await session().data(from: url)
        try accept(response)
        guard let r = try? JSONDecoder().decode(Release.self, from: data),
              r.version.range(of: #"^\d+(\.\d+)*$"#, options: .regularExpression) != nil else {
            throw Failure(errorDescription: "GitHub's answer could not be read.")
        }
        return r
    }

    private static func install(_ r: Release, over app: URL) async throws {
        let fm = FileManager.default
        guard !app.path.contains("/AppTranslocation/"), fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Failure(errorDescription: "Move LLDX to Applications and open it from there first.")
        }
        guard let asset = r.assets.first(where: { $0.name == "LLDX-\(r.version).dmg" }) else {
            throw Failure(errorDescription: "Version \(r.version) has no download yet. Try again later.")
        }
        let (dmg, response) = try await session().download(from: asset.browser_download_url)
        defer { try? fm.removeItem(at: dmg) }
        try accept(response)
        if let d = asset.digest, d.hasPrefix("sha256:") {
            let sum = SHA256.hash(data: try Data(contentsOf: dmg)).map { String(format: "%02x", $0) }.joined()
            guard d == "sha256:" + sum else { throw Failure(errorDescription: "The download was damaged. Try again.") }
        }
        // On the same disk as the app, so that swapping them is one step and can't stop halfway.
        let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: temp) }
        let disk = temp.appendingPathComponent("disk"), new = temp.appendingPathComponent("LLDX.app")
        try fm.createDirectory(at: disk, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", disk.path, dmg.path]) else {
            throw Failure(errorDescription: "The download could not be opened. Try again.")
        }
        let copied = run("/usr/bin/ditto", [disk.appendingPathComponent("LLDX.app").path, new.path])
        if !run("/usr/bin/hdiutil", ["detach", "-quiet", disk.path]) { _ = run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", disk.path]) }
        guard copied else { throw Failure(errorDescription: "The download could not be copied.") }
        guard sameMaker(new, as: app) else {
            throw Failure(errorDescription: "The download was not signed by the maker of this LLDX, so it was not used.")
        }
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == r.version else {
            throw Failure(errorDescription: "The download is not version \(r.version), so it was not used.")
        }
        _ = try fm.replaceItemAt(app, withItemAt: new)
    }

    /// Intact, and signed with the same certificate as the app it replaces. macOS uses the same rule to keep its permissions.
    static func sameMaker(_ new: URL, as old: URL) -> Bool {
        var a: SecStaticCode?, b: SecStaticCode?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(old as CFURL, [], &a) == errSecSuccess, let a,
              SecCodeCopyDesignatedRequirement(a, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCreateWithPath(new as CFURL, [], &b) == errSecSuccess, let b else { return false }
        return SecStaticCodeCheckValidity(b, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), rule) == errSecSuccess
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
