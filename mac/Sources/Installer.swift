import Foundation

/// Puts the Android app on a device when asked to from the Android App tab. Used on the main thread.
final class Installer: ObservableObject {
    struct Device: Identifiable, Hashable { let id: String; var name: String }

    @Published private(set) var devices: [Device] = []
    @Published var chosen = ""
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    /// The device's serial number, when the app is on it and can be opened, even if only the earlier version.
    var onReady: ((String) -> Void)?

    private let apk: String
    private let work = DispatchQueue(label: "cabledisplay.install")

    init(apk: String) { self.apk = apk }

    var hint: String {
        if !message.isEmpty { return message }
        if Adb.path == nil { return "adb is missing. Install Android platform-tools." }
        if devices.isEmpty { return "Connect your device by USB, with USB debugging on." }
        return devices.count == 1 ? "Connected: \(devices[0].name)" : ""
    }

    /// Serial numbers and states, as adb reports them.
    func attached(_ d: [String: String]) {
        let ready = d.filter { $0.value == "device" }.keys.sorted()
        if ready != devices.map(\.id), !busy { message = "" }
        devices = ready.map { id in devices.first { $0.id == id } ?? Device(id: id, name: "Android device") }
        if !ready.contains(chosen) { chosen = ready.first ?? "" }
        for id in ready {
            work.async { [self] in
                let r = Adb.run(["-s", id, "shell", "getprop ro.product.manufacturer; getprop ro.product.model"])
                let name = r.out.split(whereSeparator: \.isNewline).joined(separator: " ")
                guard r.ok, !name.isEmpty else { return }
                DispatchQueue.main.async { if let i = self.devices.firstIndex(where: { $0.id == id }) { self.devices[i].name = name } }
            }
        }
    }

    func install() {
        guard !busy, let d = devices.first(where: { $0.id == chosen }) else { return }
        busy = true
        message = "Installing on \(d.name)…"
        work.async { [self] in
            let app = ReceiverApp(serial: d.id), r = app.install(apk), ready = r.ok || app.installed != nil
            DispatchQueue.main.async { [self] in
                busy = false
                message = r.ok ? "Installed on \(d.name)." : "Could not install: " + Self.reason(r.out)
                if ready { onReady?(d.id) }
            }
        }
    }

    static func reason(_ out: String) -> String {
        if out.contains("UPDATE_INCOMPATIBLE") { return "a different build of LLDX is on the device. Uninstall it there first." }
        if out.contains("USER_RESTRICTED") { return "the device refused. Allow installing over USB in Developer options." }
        if out.contains("INSUFFICIENT_STORAGE") { return "the device is out of space." }
        return out.split(whereSeparator: \.isNewline).last.map(String.init) ?? "unknown error"
    }
}
