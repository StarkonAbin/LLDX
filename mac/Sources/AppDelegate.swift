import AppKit
import SwiftUI

/// Everything here runs on the main thread; other queues hop back with `main {}`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let server = Server()
    private let watcher = DeviceWatcher()
    private let work = DispatchQueue(label: "cabledisplay.adb")
    private var item: NSStatusItem!
    private var window: NSWindow?
    private var aboutWindow: NSWindow?
    private var setupWindow: NSWindow?
    private let setup = AdbSetup()
    private var serial: String?       // The device in use
    private var declined: Set<String> = []
    private var client: Client?
    private var streamer: Streamer?
    private var virtual: VirtualDisplay?
    private var choice: Choice?       // Set while the user wants a picture on the tablet
    private var shape: Hello?         // The device's description when `choice` was last used
    private var generation = 0
    private var statusLine = "Connect an Android device by USB"
    private var statsLine: String?
    private var panelRate: Int?
    private let defaults = UserDefaults.standard
    private let apk = Bundle.main.resourceURL!.appendingPathComponent("receiver.apk").path
    private lazy var installer = Installer(apk: apk)

    private lazy var token: String = {
        if let t = defaults.string(forKey: "token") { return t }
        let t = UUID().uuidString
        defaults.set(t, forKey: "token")
        return t
    }()

    private func main(_ f: @escaping () -> Void) { DispatchQueue.main.async(execute: f) }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "laptopcomputer.and.iphone", accessibilityDescription: "LLDX")
        installer.onReady = { [weak self] s in self?.installed(s) }
        refreshMenu()
        guard Adb.path != nil else {
            setStatus("Setup is not finished")
            showSetup()
            if defaults.integer(forKey: "debug.autostart") == 1 { setup.start() } // Tests the button's work
            return
        }
        begin()
    }

    /// adb is here: ask for permission to show the screen, and look for devices.
    private func begin() {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        server.start(token: token, onHello: { [weak self] c in self?.main { self?.connected(c) } },
                     onError: { [weak self] e in self?.main { self?.setStatus("Could not start: \(e.localizedDescription)") } })
        watcher.start { [weak self] d in self?.main { self?.devices(d) } }
    }

    @objc private func showSetup() {
        if setupWindow == nil {
            setup.onReady = { [weak self] in
                guard let self, Adb.path != nil else { return }
                self.setupWindow?.close()
                self.setupWindow = nil
                self.setStatus("Connect an Android device by USB")
                self.begin()
            }
            let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(setup: setup)))
            w.title = "Set Up LLDX"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            setupWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ n: Notification) {
        stopStream()
        virtual = nil
        watcher.stop()
        if let serial { PanelRate.restore(serial: serial) }
        if let serial { Adb.run(["-s", serial, "reverse", "--remove", "tcp:\(Server.port)"]) }
    }

    // MARK: Devices

    private func devices(_ d: [String: String]) {
        installer.attached(d)
        declined.formIntersection(d.keys)
        if let s = serial, d[s] != "device" { unplugged() }
        guard serial == nil else { return }
        if let s = d.filter({ $0.value == "device" && !declined.contains($0.key) }).keys.sorted().first { prepare(s) }
        else if d.values.contains("unauthorized") { setStatus("Tap Allow on the device to permit USB debugging") }
        else { setStatus("Connect an Android device by USB") }
    }

    private func unplugged() {
        serial = nil
        choice = nil
        stopStream()
        virtual = nil
        client?.close()
        client = nil
        window?.close()
        setStatus("Connect an Android device by USB")
    }

    /// Install the receiver if needed, forward the port, open the receiver.
    private func prepare(_ s: String) {
        serial = s
        setStatus("Preparing device…")
        let wanted = Bundle.main.object(forInfoDictionaryKey: "ReceiverVersion") as? String ?? "1"
        work.async { [self] in
            let app = ReceiverApp(serial: s), installed = app.installed
            if installed == wanted { return launch(app) }
            main { [self] in
                guard serial == s else { return }
                let a = NSAlert()
                a.messageText = installed == nil ? "Install LLDX on this device?" : "Update LLDX on this device?"
                a.informativeText = "The small receiver app is needed to show your Mac's screen."
                a.addButton(withTitle: installed == nil ? "Install" : "Update")
                a.addButton(withTitle: "Not Now")
                NSApp.activate(ignoringOtherApps: true)
                guard a.runModal() == .alertFirstButtonReturn else {
                    declined.insert(s); serial = nil
                    return setStatus("App not installed. Install it from About LLDX.")
                }
                guard serial == s else { return }
                setStatus("Installing receiver…")
                work.async { [self] in
                    let r = app.install(apk)
                    r.ok ? launch(app) : main { self.setStatus("Install failed: " + (r.out.split(separator: "\n").last.map(String.init) ?? "unknown")) }
                }
            }
        }
    }

    /// The Android App tab has finished installing: connect to it, unless another device is in use.
    private func installed(_ s: String) {
        declined.remove(s)
        guard serial == nil || serial == s else { return }
        serial = s
        work.async { [self] in launch(ReceiverApp(serial: s)) }
    }

    private func launch(_ app: ReceiverApp) {
        let s = app.serial
        let r = Adb.run(["-s", s, "reverse", "tcp:\(Server.port)", "tcp:\(Server.port)"])
        guard r.ok else { return main { self.setStatus("USB link failed: \(r.out)") } }
        guard app.open(token: token).ok else {
            return main { if self.serial == s { self.setStatus("Could not open LLDX on the device. Unplug it and plug it in again.") } }
        }
        main { if self.serial == s, self.client == nil { self.setStatus("Waiting for the device…") } }
    }

    // MARK: Session

    private func connected(_ c: Client) {
        stopStream()
        client?.close()
        client = c
        c.onClose = { [weak self, weak c] in self?.main {
            guard let self, self.client === c else { return }
            self.client = nil
            self.stopStream()
            if self.serial != nil { self.setStatus("Open LLDX on the device to continue") }
        } }
        if let h = c.hello, let old = shape, let was = choice, old.w != h.w || old.h != h.h {
            let now = Modes.carry(was, from: old, to: h)
            choice = now
            virtual = nil // The extra display must be made again in the new shape
            if let d = try? JSONEncoder().encode(now) { defaults.set(d, forKey: "choice." + h.model) }
        }
        shape = c.hello
        // Coming back from the home screen resumes the same session; otherwise ask.
        if choice == nil, defaults.integer(forKey: "debug.autostart") == 1, let h = c.hello,
           let d = defaults.data(forKey: "choice." + h.model), let saved = try? JSONDecoder().decode(Choice.self, from: d) {
            choice = saved.valid(for: h) ? saved : .standard(for: h)
        }
        if choice != nil {
            startStream()
            if window?.isVisible == true { ask() } // Show the new shape there too
        } else { ask() }
    }

    @objc private func ask() {
        guard let c = client, let h = c.hello else { return }
        if streamer == nil { c.status("Choose Mirror or Extend on your Mac"); setStatus("Connected to \(h.model)") }
        var start = Choice.standard(for: h)
        if let d = defaults.data(forKey: "choice." + h.model), let saved = try? JSONDecoder().decode(Choice.self, from: d),
           saved.valid(for: h) { start = saved }
        window?.close()
        let w = NSWindow(contentViewController: NSHostingController(rootView: Chooser(model: ChooserModel(start, h)) { [weak self] in self?.chose($0, $1) }))
        w.title = "LLDX"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private func chose(_ c: Choice, _ device: Hello) {
        window?.close()
        if let m = client?.hello?.model, let d = try? JSONEncoder().encode(c) { defaults.set(d, forKey: "choice." + m) }
        stopStream()
        virtual = nil
        choice = c
        guard let client, let aspect = device.aspect, aspect != client.hello?.aspect else { return startStream() }
        // The device reconnects in its new shape, and connected() then starts the stream.
        shape = device
        setStatus("Changing aspect ratio…")
        client.setAspect(aspect)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.client === client, self.streamer == nil, self.choice != nil else { return }
            self.startStream() // It did not respond: carry on in the old shape
        }
    }

    private func startStream() {
        guard let c = client, let h = c.hello, let choice else { return }
        guard CGPreflightScreenCaptureAccess() else {
            self.choice = nil
            c.status("Your Mac needs permission to share its screen")
            setStatus("Allow Screen Recording, then reopen this app")
            let a = NSAlert()
            a.messageText = "Allow LLDX to record the screen"
            a.informativeText = "Turn on LLDX in System Settings > Privacy & Security > Screen & System Audio Recording, then quit and reopen it."
            a.addButton(withTitle: "Open Settings")
            a.addButton(withTitle: "Cancel")
            if a.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            return
        }
        var id = CGMainDisplayID()
        var size = choice.size
        if choice.kind == .extend {
            if virtual == nil {
                let hash = (serial ?? h.model).utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) }
                virtual = VirtualDisplay(name: h.model, serial: hash, width: UInt32(size.w), height: UInt32(size.h),
                                         fps: Double(choice.fps), retina: choice.retina)
            }
            guard let v = virtual else { return fail("macOS refused to create an extra display") }
            id = v.displayID
        } else {
            size = Modes.fit(sourceW: CGDisplayPixelsWide(id), sourceH: CGDisplayPixelsHigh(id), into: size)
        }
        generation += 1
        let g = generation
        do {
            let s = try Streamer(client: c, size: size, fps: choice.fps, hevc: h.hevc)
            streamer = s
            if let serial { work.async { PanelRate.raise(serial: serial, fps: choice.fps) } }
            setStatus("\(choice.kind == .mirror ? "Mirroring" : "Extending") at \(size.w) × \(size.h), \(choice.fps) Hz")
            s.onStats = { [weak self] st in self?.main {
                guard let self, self.generation == g else { return }
                self.statsLine = st.fps < 5 ? "Screen idle"
                    : String(format: "%d fps, %.0f ms capture to decode, %.0f Mbps", st.fps, st.averageMs, st.mbps)
                self.refreshMenu()
            } }
            c.onPanelRate = { [weak self] r in self?.main {
                guard let self, self.generation == g else { return }
                self.panelRate = r
                self.refreshMenu()
            } }
            s.onError = { [weak self] e in self?.main { if self?.generation == g { self?.fail(e) } } }
            let v = virtual
            Task {
                do {
                    if let v, await !v.activate(size: size, fps: choice.fps, retina: choice.retina) {
                        throw Encoder.Failure(description: "macOS did not accept \(size.w) × \(size.h) at \(choice.fps) Hz for the extra display")
                    }
                    try await s.capture(displayID: id, size: size, ownRate: v != nil)
                }
                catch { self.main { if self.generation == g { self.fail(error.localizedDescription) } } }
            }
        } catch { fail("\(error)") }
    }

    private func fail(_ why: String) {
        endSession()
        setStatus("Stopped: \(why)")
    }

    private func stopStream() {
        generation += 1
        streamer?.stop()
        streamer = nil
        statsLine = nil
        panelRate = nil
        refreshMenu()
    }

    @objc private func endSession() {
        choice = nil
        stopStream()
        if let serial { work.async { PanelRate.restore(serial: serial) } }
        virtual = nil
        client?.status("Stopped. Use the LLDX menu on your Mac to start again.")
        if let h = client?.hello { setStatus("Connected to \(h.model)") }
    }

    // MARK: Menu

    private func setStatus(_ s: String) { statusLine = s; refreshMenu() }

    private struct Entry { var title: String; var symbol: String; var action: Selector?; var target: AnyObject?; var key = "" }

    private static func icon(_ symbol: String) -> NSImage? { NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }

    private func refreshMenu() {
        guard item != nil else { return }
        var e: [Entry?] = [Entry(title: statusLine, symbol: streamer == nil ? "cable.connector" : choice?.kind == .mirror ? "rectangle.on.rectangle" : "rectangle.split.2x1")] // nil is a separator
        if streamer != nil { e.append(Entry(title: statsLine ?? "Measuring…", symbol: "speedometer")) }
        if streamer != nil, let panelRate, let choice, panelRate < choice.fps - 1 {
            e.append(Entry(title: "The device is holding its screen at \(panelRate) Hz", symbol: "exclamationmark.triangle"))
        }
        e.append(nil)
        if Adb.path == nil { e.append(Entry(title: "Finish Setup…", symbol: "arrow.down.circle", action: #selector(showSetup), target: self)) }
        if client != nil { e.append(Entry(title: "Display Preferences", symbol: "aspectratio", action: #selector(ask), target: self)) }
        if streamer != nil { e.append(Entry(title: "Stop", symbol: "stop.circle", action: #selector(endSession), target: self)) }
        if e.last.flatMap({ $0 }) != nil { e.append(nil) }
        e.append(Entry(title: "About LLDX", symbol: "info.circle", action: #selector(about), target: self))
        e.append(Entry(title: "Quit LLDX", symbol: "power", action: #selector(NSApplication.terminate(_:)), target: NSApp, key: "q"))

        let m = item.menu ?? NSMenu()
        // The stats change every second. Rebuilding an open menu leaves gaps, so only change its text when possible.
        if m.items.count == e.count, zip(m.items, e).allSatisfy({ $0.isSeparatorItem == ($1 == nil) && $0.action == $1?.action }) {
            for (i, x) in zip(m.items, e) {
                guard let x else { continue }
                if i.title != x.title { i.title = x.title }
                if i.representedObject as? String != x.symbol { i.representedObject = x.symbol; i.image = AppDelegate.icon(x.symbol) }
            }
            return
        }
        m.removeAllItems()
        m.autoenablesItems = false
        for x in e {
            guard let x else { m.addItem(.separator()); continue }
            let i = NSMenuItem(title: x.title, action: x.action, keyEquivalent: x.key)
            i.target = x.target
            i.representedObject = x.symbol
            i.image = AppDelegate.icon(x.symbol)
            i.isEnabled = x.action != nil
            m.addItem(i)
        }
        item.menu = m
    }

    @objc private func about() {
        if aboutWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: AboutWindow(installer: installer)))
            w.title = "About LLDX"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            aboutWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }
}
