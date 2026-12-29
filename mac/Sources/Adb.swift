import Foundation

/// Thin wrapper around Google's adb tool, which carries our connection over the USB cable.
enum Adb {
    /// Found again until it exists, because LLDX can download it while running.
    static var path: String? {
        if let found { return found }
        var places = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb", NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb"]
        if UserDefaults.standard.bool(forKey: "debug.ownadb") { places = [] } // For testing the setup on a Mac that has adb
        places.append(AdbSetup.folder.appendingPathComponent("platform-tools/adb").path)
        found = places.first { FileManager.default.isExecutableFile(atPath: $0) }
        return found
    }
    private static var found: String?

    @discardableResult
    static func run(_ args: [String]) -> (ok: Bool, out: String) {
        guard let path else { return (false, "adb not found") }
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, error.localizedDescription) }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: d, as: UTF8.self))
    }

    /// Splits adb's "track-devices" stream (4 hex digits of length, then "serial\tstate" lines).
    static func parse(_ buf: inout Data) -> [[String: String]] {
        var out: [[String: String]] = []
        while buf.count >= 4, let n = Int(String(decoding: buf.prefix(4), as: UTF8.self), radix: 16), buf.count >= 4 + n {
            var m: [String: String] = [:]
            for line in String(decoding: buf.dropFirst(4).prefix(n), as: UTF8.self).split(separator: "\n") {
                let f = line.split(separator: "\t")
                if f.count >= 2 { m[String(f[0])] = String(f[1]) }
            }
            buf = Data(buf.dropFirst(4 + n))
            out.append(m)
        }
        return out
    }
}

/// Reports the set of attached devices whenever it changes.
final class DeviceWatcher {
    private var proc: Process?
    private var stopped = false
    func start(_ onChange: @escaping ([String: String]) -> Void) {
        guard let path = Adb.path else { return }
        DispatchQueue.global().async { [self] in
            while !stopped {
                Adb.run(["start-server"])
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = ["track-devices"]
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return }
                proc = p
                var buf = Data()
                while case let d = pipe.fileHandleForReading.availableData, !d.isEmpty {
                    buf.append(d)
                    for m in Adb.parse(&buf) { onChange(m) }
                }
                p.waitUntilExit()
                if stopped { return }
                onChange([:]) // adb server restarted
                sleep(1)
            }
        }
    }
    func stop() { stopped = true; proc?.terminate() }
}
