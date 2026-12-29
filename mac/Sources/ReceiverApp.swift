import Foundation

/// The LLDX app on the Android device, for the profile now in use there. Devices can have several, such as Work or
/// Private space, and an app installed in only one of the others can't be opened from this one.
struct ReceiverApp {
    static let package = "app.cabledisplay"
    let serial: String
    let user: String

    init(serial: String) {
        self.serial = serial
        let u = Adb.run(["-s", serial, "shell", "am", "get-current-user"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
        user = Int(u) == nil ? "0" : u
    }

    /// Its version code, or nil if this profile does not have it.
    var installed: String? {
        Self.version(in: Adb.run(["-s", serial, "shell", "pm", "list", "packages", "--user", user, "--show-versioncode", Self.package]).out)
    }

    /// Lines look like "package:app.cabledisplay versionCode:19", and names that merely start the same are listed too.
    static func version(in list: String) -> String? {
        for line in list.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: " ")
            if f.count == 2, f[0] == "package:" + package, f[1].hasPrefix("versionCode:") { return String(f[1].dropFirst(12)) }
        }
        return nil
    }

    /// Closes the app first: a Lenovo tablet kept installs waiting for as long as it was showing the stream.
    func install(_ apk: String) -> (ok: Bool, out: String) {
        Adb.run(["-s", serial, "shell", "am", "force-stop", "--user", user, Self.package])
        return Adb.run(["-s", serial, "install", "-r", "--user", user, apk])
    }

    func open(token: String) -> (ok: Bool, out: String) {
        let r = Adb.run(["-s", serial, "shell", "am", "start", "--user", user, "-n", Self.package + "/.MainActivity", "--es", "token", token])
        return (r.ok && !r.out.contains("Error"), r.out)
    }
}
