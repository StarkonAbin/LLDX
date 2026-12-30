// Exercises the real server, encoder and flow control against a simulated tablet that decodes
// the video, and checks virtual displays.
import AppKit
import Network
import SwiftUI
import VideoToolbox

func check(_ ok: Bool, _ what: String) { print((ok ? "PASS " : "FAIL ") + what); if !ok { failed = true } }
var failed = false
let port: UInt16 = 28199

/// Stand-in for the Android app: same protocol, VideoToolbox decoder.
final class FakeTablet {
    let c = NWConnection(host: "127.0.0.1", port: .init(rawValue: port)!, using: { let t = NWProtocolTCP.Options(); t.noDelay = true; return NWParameters(tls: nil, tcp: t) }())
    let q = DispatchQueue(label: "tablet")
    var decoded = 0, bad = 0, closed = false, width = 0, height = 0
    var fmt: CMFormatDescription?, dec: VTDecompressionSession?, hevc = true
    var delayMs = 0
    func start(token: String, hevc: Bool) {
        self.hevc = hevc
        c.stateUpdateHandler = { [weak self] in if case .failed = $0 { self?.closed = true } }
        c.start(queue: q)
        let h = Hello(token: token, model: "Fake", w: 2560, h: 1600, rates: [60, 120, 165], hevc: hevc)
        c.send(content: try! JSONEncoder().encode(h) + Data([10]), completion: .idempotent)
        next()
    }
    func next() {
        c.receive(minimumIncompleteLength: 5, maximumLength: 5) { [self] h, _, _, _ in
            guard let h, h.count == 5 else { closed = true; return }
            let n = Int(h.dropFirst().reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            c.receive(minimumIncompleteLength: n, maximumLength: n) { [self] p, _, _, _ in
                guard let p, p.count == n else { closed = true; return }
                if h[h.startIndex] == Msg.csd.rawValue { setup([UInt8](p)) }
                if h[h.startIndex] == Msg.video.rawValue { video(p) }
                next()
            }
        }
    }
    func setup(_ b: [UInt8]) {
        var sets: [[UInt8]] = [], cur: [UInt8] = [], i = 0
        while i < b.count {
            if i + 4 <= b.count, b[i] == 0, b[i+1] == 0, b[i+2] == 0, b[i+3] == 1 { if !cur.isEmpty { sets.append(cur) }; cur = []; i += 4 }
            else { cur.append(b[i]); i += 1 }
        }
        sets.append(cur)
        let ptrs = sets.map { s -> UnsafePointer<UInt8> in let p = UnsafeMutablePointer<UInt8>.allocate(capacity: s.count); p.initialize(from: s, count: s.count); return UnsafePointer(p) }
        let sizes = sets.map(\.count)
        let r = hevc ? CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: ptrs.count, parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &fmt)
            : CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: ptrs.count, parameterSetPointers: ptrs, parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &fmt)
        guard r == noErr, let fmt else { bad += 1; return }
        VTDecompressionSessionCreate(allocator: nil, formatDescription: fmt, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &dec)
    }
    func video(_ p: Data) {
        guard let dec, let fmt else { bad += 1; return }
        let pts = p.prefix(8)
        var d = Data(p.dropFirst(8))
        // Undo start codes. The encoder may emit several units, so walk them.
        var starts: [Int] = []
        d.withUnsafeBytes { b in var i = 0; while i + 4 <= b.count { if b[i] == 0, b[i+1] == 0, b[i+2] == 0, b[i+3] == 1 { starts.append(i); i += 4 } else { i += 1 } } }
        for (k, s) in starts.enumerated() {
            let len = UInt32((k + 1 < starts.count ? starts[k+1] : d.count) - s - 4)
            withUnsafeBytes(of: len.bigEndian) { d.replaceSubrange(s..<s+4, with: $0) }
        }
        var bb: CMBlockBuffer?, sb: CMSampleBuffer?, n = d.count
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &bb)
        d.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bb!, offsetIntoDestination: 0, dataLength: n) }
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: bb, formatDescription: fmt, sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &n, sampleBufferOut: &sb)
        // Decode in the background and acknowledge on completion, as the Android app does.
        let ack = Data([Msg.ack.rawValue, 0, 0, 0, 8]) + pts
        VTDecompressionSessionDecodeFrame(dec, sampleBuffer: sb!, flags: delayMs > 0 ? [] : [._EnableAsynchronousDecompression], infoFlagsOut: nil) { [self] st, _, img, _, _ in
            if st == noErr, let img { decoded += 1; width = CVPixelBufferGetWidth(img); height = CVPixelBufferGetHeight(img) } else { bad += 1 }
            if delayMs > 0 { usleep(UInt32(delayMs) * 1000) }
            c.send(content: ack, completion: .idempotent)
        }
    }
}

/// Scrolling page of random "letters" on white, like fast-scrolling dense text.
let glyphs: [UInt8] = { var r = SystemRandomNumberGenerator(); return (0..<(1 << 16)).map { _ in UInt8.random(in: 0...3, using: &r) == 0 ? 30 : 230 } }()
func pattern(_ s: Size, _ n: Int) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, s.w, s.h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
    CVPixelBufferLockBaseAddress(pb!, [])
    let p = CVPixelBufferGetBaseAddressOfPlane(pb!, 0)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRowOfPlane(pb!, 0)
    for y in 0..<s.h {
        let line = (y + n * 24) / 2, blank = line % 16 >= 11
        for x in 0..<s.w { p[y * row + x] = blank ? 230 : glyphs[(line * 977 + x / 2) & 0xffff] }
    }
    let uv = CVPixelBufferGetBaseAddressOfPlane(pb!, 1)!; memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(pb!, 1) * (s.h / 2))
    CVPixelBufferUnlockBaseAddress(pb!, [])
    return pb!
}

func streamTest(_ s: Size, _ fps: Int, hevc: Bool, slow: Bool = false) {
    let server = Server(), tablet = FakeTablet(), frames = (0..<12).map { pattern(s, $0) }
    var streamer: Streamer?, stats: [Stats] = []
    server.start(port: port, token: "t", onHello: { 
        do { let x = try Streamer(client: $0, size: s, fps: fps, hevc: hevc); x.onStats = { stats.append($0) }; streamer = x } catch { print("streamer:", error) } }, onError: { print("listen", $0) })
    tablet.delayMs = slow ? 40 : 0
    usleep(200_000); tablet.start(token: "t", hevc: hevc)
    for _ in 0..<50 where streamer == nil { usleep(100_000) }
    guard let streamer else { return check(false, "device connects") }
    let t0 = Streamer.now(); var i = 0
    while Streamer.now() < t0 + 4_000_000 {
        streamer.submitAsync(frames[i % 12]); i += 1
        let due = t0 + UInt64(i) * 1_000_000 / UInt64(fps), n = Streamer.now()
        if due > n { usleep(UInt32(due - n)) }
    }
    streamer.stop(); server.stop(); tablet.c.cancel(); usleep(300_000)
    let body = stats.dropFirst(), k = Double(max(1, body.count))
    let f = body.map { Double($0.fps) }.reduce(0, +) / k, ms = body.map(\.averageMs).reduce(0, +) / k
    let name = "\(s.w)x\(s.h)@\(fps) \(hevc ? "HEVC" : "H.264")\(slow ? " slow tablet" : "")"
    print(String(format: "     %@: %.0f fps, %.1f ms avg, %.1f ms worst, %.0f Mbps, bad %d, skipped/s %d", name, f, ms, body.map(\.worstMs).max() ?? 0, body.map(\.mbps).reduce(0, +) / k, tablet.bad, body.map(\.drops).reduce(0, +) / Int(k)))
    check(tablet.bad == 0 && tablet.decoded > 0 && tablet.width == s.w && tablet.height == s.h, "\(name) decodes cleanly")
    if slow { check(ms < 250, "a slow tablet drops frames instead of building delay") }
    else { check(f > Double(fps) * 0.93, "\(name) keeps up") }
}

switch CommandLine.arguments.dropFirst().first ?? "" {
case "modes":
    var tab = Hello(token: "", model: "", w: 2560, h: 1600, rates: [60, 120, 165], hevc: true, decodeFps: 240)
    let weak = Hello(token: "", model: "", w: 2560, h: 1600, rates: [60, 120], hevc: true, decodeFps: 90)
    let uhd = Hello(token: "", model: "", w: 3840, h: 2160, rates: [60, 120], hevc: true, decodeFps: 120)
    check(Modes.sizes(for: tab)[0] == Size(w: 2560, h: 1600) && Modes.sizes(for: tab).contains(Size(w: 1920, h: 1200)), "tablet sizes")
    func rates(_ w: Int, _ h: Int, _ d: Hello) -> [Int] { Modes.rates(for: Size(w: w, h: h), device: d) }
    tab.rates = [30, 60, 90, 120, 144, 165]
    check(rates(2560, 1600, tab) == [30, 60, 90, 120, 144, 165], "tablet native: up to 165 Hz")
    check(Modes.mayStutter(Size(w: 2560, h: 1600), fps: 165) && !Modes.mayStutter(Size(w: 2560, h: 1600), fps: 144) && !Modes.mayStutter(Size(w: 2304, h: 1440), fps: 165), "only native 165 Hz carries the warning")
    check(rates(2304, 1440, tab).max() == 165 && rates(1920, 1200, tab).max() == 165, "tablet 1440p and 1200p: 165 Hz")
    check(rates(2560, 1600, weak) == [30, 60, 90], "weak decoder limits the rate")
    check(rates(3840, 2160, uhd).max() == 60, "4K stays at 60 Hz")
    let qhd = Hello(token: "", model: "", w: 3168, h: 1440, rates: [60, 90, 120, 144], hevc: true, decodeFps: 465)
    check(rates(3168, 1440, qhd).max() == 144, "3168x1440 phone: 144 Hz")
    let fast = Hello(token: "", model: "", w: 2400, h: 1080, rates: [60, 120, 185], hevc: true, decodeFps: 480)
    check(rates(2400, 1080, fast) == [30, 60, 90, 120, 185], "185 Hz phone: 185 Hz, but not rates it lacks")
    let phone = Hello(token: "", model: "", w: 2400, h: 1080, rates: [60, 90], hevc: false)
    check(rates(2400, 1080, phone) == [30, 60, 90], "90 Hz phone from receiver version 1")
    var panel = qhd; panel.aspect = "Native"; panel.panelW = 3168; panel.panelH = 1440
    let m = DeviceSettings(Choice(kind: .extend, size: Size(w: 3168, h: 1440), fps: 144, retina: true), panel)
    m.aspect = "16:9"
    check(m.choice.size == Size(w: 2560, h: 1440) && m.choice.valid(for: m.device), "picking 16:9 updates the resolution")
    m.aspect = "4:3"; m.aspect = "Native"
    check(m.choice.size == Size(w: 3168, h: 1440) && m.device.decodeFps == 465, "going back to Native restores it")
    check(ReceiverApp.version(in: "package:app.cabledisplay.other versionCode:7\r\npackage:app.cabledisplay versionCode:19\r\n") == "19"
        && ReceiverApp.version(in: "") == nil && ReceiverApp.version(in: "package:app.cabledisplay.other versionCode:7") == nil, "reads the installed version")
    check(Installer.reason("adb: failed\nFailure [INSTALL_FAILED_USER_RESTRICTED: x]").contains("Developer options") && Installer.reason("a\nlast line\n") == "last line", "explains a failed install")
    var small = Hello(token: "", model: "", w: 1920, h: 1200, rates: [60, 90], hevc: true, decodeFps: 54, aspect: "Native", panelW: 1920, panelH: 1200, maxW: 1920, maxH: 1088)
    check(Modes.sizes(for: small) == [Size(w: 1728, h: 1080), Size(w: 1440, h: 900), Size(w: 1280, h: 800), Size(w: 1152, h: 720)], "sizes stay within the video chip's limit")
    check(Modes.sizes(for: Modes.reshape(small, to: "16:9"))[0] == Size(w: 1920, h: 1080), "16:9 uses the full width of a limited chip")
    check(!Choice(kind: .extend, size: Size(w: 1920, h: 1200), fps: 60, retina: true).valid(for: small), "a saved size that is too large is not reused")
    small.maxW = 1000; small.maxH = 600
    check(Modes.sizes(for: small) == [Size(w: 960, h: 600)], "there is always a size to offer")
    var wide = qhd; wide.w = 2560
    let full = Choice(kind: .extend, size: Size(w: 3168, h: 1440), fps: 144, retina: true)
    check(Modes.carry(full, from: qhd, to: wide).size == Size(w: 2560, h: 1440) && Modes.carry(full, from: qhd, to: wide).fps == 144, "native stays native after an aspect change")
    let mid = Choice(kind: .extend, size: Size(w: 2640, h: 1200), fps: 120, retina: true)
    check(Modes.carry(mid, from: qhd, to: wide).size.h == 1200 && Modes.carry(mid, from: qhd, to: wide).valid(for: wide), "same height after an aspect change")
    check(Modes.fit(sourceW: 1470, sourceH: 956, into: Size(w: 2560, h: 1600)) == Size(w: 2460, h: 1600), "mirror keeps aspect")
    var b = Data("0010abc\tdevice\nxx".utf8.prefix(0)); let line = "abc\tdevice\n"
    b.append(Data((String(format: "%04x", line.count) + line + "0000" + "00").utf8))
    let r = Adb.parse(&b); check(r.count == 2 && r[0]["abc"] == "device" && r[1].isEmpty && b.count == 2, "adb device list parsing")
    let srv = Server(); var got = false
    srv.start(port: port, token: "right", onHello: { _ in got = true }, onError: { _ in }); usleep(200_000)
    let bad = FakeTablet(); bad.start(token: "wrong", hevc: true); usleep(500_000)
    check(!got && bad.closed, "wrong token is refused")
case "stream":
    streamTest(Size(w: 2560, h: 1600), 60, hevc: true)
    streamTest(Size(w: 2560, h: 1600), 120, hevc: true)
    streamTest(Size(w: 1920, h: 1200), 120, hevc: true)
    streamTest(Size(w: 1920, h: 1080), 60, hevc: false)
    streamTest(Size(w: 1920, h: 1200), 60, hevc: true, slow: true)
case "fast": // The most demanding modes offered
    streamTest(Size(w: 3168, h: 1440), 120, hevc: true)
    streamTest(Size(w: 2560, h: 1600), 120, hevc: true)
case "receiver": // Install state on a real device: receiver SERIAL [APK to install and open]
    let a = CommandLine.arguments, app = ReceiverApp(serial: a[2])
    print("     profile \(app.user), installed:", app.installed ?? "no")
    if app.installed == nil { check(!app.open(token: "x").ok, "opening a missing app is reported as a failure") }
    if a.count > 3 {
        let r = app.install(a[3]); check(r.ok, "installs for this profile \(r.ok ? "" : r.out)")
        check(app.installed != nil, "then counts as installed: \(app.installed ?? "no")")
    }
case "adbsetup": // Downloads adb into a folder: adbsetup FOLDER [URL to use instead, which must be refused]
    let a = CommandLine.arguments, folder = URL(fileURLWithPath: a[2]), bad = a.count > 3
    let s = bad ? AdbSetup(source: URL(string: a[3])!, folder: folder) : AdbSetup(folder: folder)
    var ready = false, seen = Set<Int>()
    s.onReady = { ready = true }
    s.start(); check(s.busy, "starts")
    let end = Date() + 90
    while s.busy && Date() < end { RunLoop.main.run(until: Date() + 0.05); if let p = s.progress { seen.insert(Int(p * 10)) } }
    let adb = folder.appendingPathComponent("platform-tools/adb")
    if bad { check(!ready && !s.busy && !FileManager.default.fileExists(atPath: adb.path), "refused: " + s.message) }
    else { check(ready && AdbSetup.isFromGoogle(adb), "installed and signed by Google; progress steps \(seen.sorted())") }
case "updater": // The Version tab's buttons on a copy of the app: updater APP VERSION [URL|-] [text the last message must contain]
    let a = CommandLine.arguments, app = URL(fileURLWithPath: a[2])
    let u = Updater(app: app, version: a[3], source: a.count > 4 && a[4] != "-" ? URL(string: a[4])! : Updater.latest)
    func number() -> String { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String ?? "missing" }
    func wait() { let end = Date() + 60; while u.busy && Date() < end { RunLoop.main.run(until: Date() + 0.05) } }
    let before = number(); var installed = false
    u.onInstalled = { installed = true }
    u.check(); wait(); print("  " + u.message)
    if u.canUpdate { u.update(); wait(); print("  " + u.message) }
    if a.count > 5 { check(!installed && number() == before && u.message.contains(a[5]), "left alone: \(a[5])") }
    else { check(installed && number() != before, "updated \(before) to \(number())") }
case "windows": // Opens Settings and Set Up in both orders; they must never overlap
    _ = NSApplication.shared
    let test = SettingsModel(display: DisplaySettings(store: UserDefaults(suiteName: "lldx.selftest")!), installer: Installer(apk: ""), updater: Updater())
    let area = NSScreen.main!.visibleFrame
    let set = { SettingsWindow.make(test) }, up = { Placement.window("Test", SetupView(setup: AdbSetup())) }
    for (name, first, second) in [("Settings, then Set Up", set(), up()), ("Set Up, then Settings", up(), set())] {
        Placement.show(first, beside: [second])
        Placement.show(second, beside: [first]); RunLoop.main.run(until: Date() + 0.4)
        check(!first.frame.intersects(second.frame) && area.contains(second.frame) && area.contains(first.frame), "\(name): \(first.frame) \(second.frame)")
        let there = second.frame; second.orderOut(nil); Placement.show(second, beside: [first])
        check(second.frame == there, "reopening it leaves it in place")
        first.close(); second.close()
    }
    let f = NSRect(x: 0, y: 0, width: 360, height: 360), screen = NSRect(x: 0, y: 0, width: 1280, height: 720)
    for (x, y) in [(0, 0), (920, 0), (0, 360), (920, 360), (460, 180)] {
        let o = NSRect(x: x, y: y, width: 360, height: 360), r = NSRect(origin: Placement.origin(for: o, avoiding: [o], in: screen), size: f.size)
        check(!r.intersects(o) && screen.contains(r), "first window at \(x),\(y): second at \(r.origin)")
    }
case "menus": // Uses the menus on the Display page as a click would
    let suite = UserDefaults(suiteName: "lldx.selftest")!; suite.removePersistentDomain(forName: "lldx.selftest")
    defer { suite.removePersistentDomain(forName: "lldx.selftest") }
    let h = Hello(token: "secret", model: "Test", w: 2560, h: 1600, rates: [60, 120, 165], hevc: true, decodeFps: 486, aspect: "Native", panelW: 2560, panelH: 1600)
    let d = DisplaySettings(store: suite)
    _ = NSApplication.shared
    let w = SettingsWindow.make(SettingsModel(display: d, installer: Installer(apk: ""), updater: Updater())); w.setFrameOrigin(NSPoint(x: -5000, y: -5000)); w.orderBack(nil)
    func spin() { RunLoop.main.run(until: Date() + 0.3) }
    func all(_ v: NSView) -> [NSPopUpButton] { (v as? NSPopUpButton).map { [$0] } ?? v.subviews.flatMap(all) }
    func menu(_ n: String) -> NSPopUpButton { all(w.contentView!).first { $0.accessibilityLabel() == n }! }
    func pick(_ n: String, _ i: Int) { let b = menu(n); b.selectItem(at: i); b.sendAction(b.action, to: b.target); spin() }
    spin()
    check(d.known.isEmpty && menu("Device").itemTitles == ["New Devices"] && all(w.contentView!).count == 4, "never connected: settings for new devices")
    pick("Resolution", 2); pick("Refresh Rate", 3); check(d.starting.lines == 1440 && d.starting.fps == 120, "new devices: up to 1440p, 120 Hz")
    d.connect(h); d.disconnect(); spin()
    var m = d.editor!
    check(menu("Device").itemTitles == ["Test", "New Devices"] && m.choice.size == Size(w: 2304, h: 1440) && m.fps == 120, "a new device starts with those, and is remembered")
    check(Set(all(w.contentView!).map(\.frame.width)).count == 1, "all menus \(menu("Resolution").frame.width) wide")
    pick("Resolution", 0); pick("Refresh Rate", menu("Refresh Rate").numberOfItems - 1); check(m.size.w == 2560 && m.fps == 165, "unplugged: resolution and refresh rate change")
    pick("Resolution", 1); check(menu("Refresh Rate").titleOfSelectedItem!.hasPrefix("\(m.fps) Hz"), "refresh rate menu follows: \(menu("Refresh Rate").titleOfSelectedItem!)")
    pick("Aspect Ratio", m.aspects.firstIndex(of: "16:9")!)
    check(m.aspect == "16:9" && menu("Resolution").itemTitles.count == Modes.sizes(for: m.device).count && menu("Resolution").titleOfSelectedItem!.hasPrefix("\(m.size.w) "), "resolution menu follows 16:9: \(menu("Resolution").titleOfSelectedItem!)")
    pick("Device", 1); check(d.editor == nil && menu("Resolution").titleOfSelectedItem == "Up to 1440p", "switching to New Devices")
    pick("Device", 0); check(d.editor!.aspect == "16:9", "and back")
case "saved": // Display settings while a device comes and goes
    let suite = UserDefaults(suiteName: "lldx.selftest2")!; suite.removePersistentDomain(forName: "lldx.selftest2")
    defer { suite.removePersistentDomain(forName: "lldx.selftest2") }
    func open() -> DisplaySettings { DisplaySettings(store: suite) } // As if LLDX were reopened
    let h = Hello(token: "secret", model: "Test", w: 2560, h: 1600, rates: [60, 120, 165], hevc: true, decodeFps: 486, aspect: "Native", panelW: 2560, panelH: 1600)
    var d = open(); check(d.selected == DisplaySettings.newDevices && d.editor == nil, "starts empty")
    d.connect(h); check(d.connected == "Test" && d.editor!.choice == .standard(for: h), "first connection: standard settings")
    check(!suite.dictionaryRepresentation().values.contains { ($0 as? Data).map { String(decoding: $0, as: UTF8.self).contains("secret") } ?? false }, "the pairing token is not saved")
    d = open(); check(d.selected == "Test" && d.connected == nil && d.editor != nil, "reopened: the device is still listed")
    d.editor!.fps = 120; d.editor!.aspect = "16:9"; d.editor!.retina = false
    let want = d.editor!.choice
    d = open(); check(d.editor!.choice == want && d.editor!.aspect == "16:9", "changes made while unplugged are kept: \(want.size.w) × \(want.size.h), \(want.fps) Hz")
    d.connect(h); check(d.editor!.choice == want && d.editor!.aspect == "16:9" && d.editor!.actual.aspect == "Native", "plugging in keeps them, ready to send 16:9 to the device")
    d.connect(Modes.reshape(h, to: "16:9")); check(d.editor!.choice == want && d.editor!.actual.aspect == "16:9" && suite.string(forKey: "aspect.Test") == nil, "the device switched to 16:9")
    d.editor!.aspect = "4:3"
    d.connect(Modes.reshape(h, to: "21:9")); check(d.editor!.aspect == "21:9" && d.editor!.choice.valid(for: d.editor!.device), "a change on the device itself wins while connected")
    var plain = h; plain.model = "Plain"; d.connect(plain); d.disconnect()
    d.starting = Starting(aspect: "4:3", lines: 1080, fps: 185, retina: false)
    check(d.settings(for: "Plain")!.choice == .standard(for: h) && d.settings(for: "Plain")!.aspect == "Native", "changing New Devices leaves known devices alone")
    var other = h; other.model = "Other"; other.rates = [60, 90]
    d.connect(other); let e = d.editor!
    check(e.aspect == "4:3" && e.size.h <= 1080 && e.fps == 90 && !e.retina && d.known == ["Other", "Plain", "Test"], "new devices use the starting settings: \(e.size.w) × \(e.size.h), \(e.fps) Hz")
    suite.set(Data("junk".utf8), forKey: "choice.Test"); suite.set(Data("junk".utf8), forKey: "starting")
    d = open(); d.selected = "Test"; check(d.editor!.choice.valid(for: d.editor!.device), "damaged settings are replaced")
case "installer": // What the Install App on Device button does: installer SERIAL APK [fails]
    let a = CommandLine.arguments, i = Installer(apk: a[3])
    var done = ""
    i.onReady = { done = $0 }
    i.install(); check(!i.busy, "nothing happens without a device")
    i.attached([a[2]: "device", "locked": "unauthorized"])
    check(i.devices.map(\.id) == [a[2]] && i.chosen == a[2], "offers only devices that allow it")
    i.install(); check(i.busy, "shows that it is installing")
    let end = Date() + 30
    while i.busy && Date() < end { RunLoop.main.run(until: Date() + 0.1) }
    check(done == a[2] && i.message.hasPrefix(a.count > 4 ? "Could not" : "Installed"), i.message)
case "aspect": // Plays the Mac's part with a real device: quit LLDX first, open it on the device, then run this
    let token = UserDefaults(suiteName: "app.cabledisplay.mac")?.string(forKey: "token") ?? ""
    let server = Server(), got = DispatchSemaphore(value: 0)
    var latest: Client?
    server.start(token: token, onHello: { latest = $0; $0.status("Testing aspect ratios"); got.signal() }, onError: { print("listen:", $0) })
    guard got.wait(timeout: .now() + 15) == .success else { check(false, "device connects"); break }
    let before = latest!.hello!.aspect ?? "none"
    print("     device starts at", before)
    let real = latest!.hello!
    for a in Modes.aspects.reversed() {
        if latest!.hello!.aspect == a { continue }
        latest!.setAspect(a)
        let ok = got.wait(timeout: .now() + 6) == .success, h = latest!.hello!
        let guess = Modes.reshape(real, to: a)
        check(ok && h.aspect == a && (a == real.aspect || (guess.w == h.w && guess.h == h.h)), "\(a) -> \(h.w)x\(h.h), up to \(Modes.rates(for: Modes.sizes(for: h)[0], device: h).max()!) Hz")
    }
    latest!.setAspect("Custom"); check(got.wait(timeout: .now() + 2) == .timedOut, "Custom from the Mac is ignored")
case "rate": // One mode: rate W H FPS
    let a = CommandLine.arguments
    streamTest(Size(w: Int(a[2])!, h: Int(a[3])!), Int(a[4])!, hevc: true)
case "motion": // Animates a window on a device's display so real frame rates can be measured: motion NAME SECONDS
    let a = CommandLine.arguments, app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    guard let screen = NSScreen.screens.first(where: { $0.localizedName.contains(a[2]) }) else { print("no such display:", NSScreen.screens.map(\.localizedName)); exit(1) }
    let f = screen.visibleFrame
    let win = NSWindow(contentRect: NSRect(x: f.midX - 250, y: f.midY - 150, width: 500, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
    win.level = .floating; win.ignoresMouseEvents = true
    // Core Animation runs this in macOS's window server at the display's own rate, unlike drawing from this process.
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 300)), bar = CALayer()
    view.wantsLayer = true; view.layer!.backgroundColor = .white
    bar.frame = CGRect(x: 0, y: 0, width: 40, height: 300); bar.backgroundColor = NSColor.systemBlue.cgColor
    view.layer!.addSublayer(bar); win.contentView = view
    win.orderFrontRegardless()
    let hz = Float(screen.maximumFramesPerSecond), move = CABasicAnimation(keyPath: "position.x")
    move.fromValue = 20; move.toValue = 480; move.duration = 0.7; move.autoreverses = true; move.repeatCount = .infinity
    move.preferredFrameRateRange = CAFrameRateRange(minimum: hz, maximum: hz, preferred: hz)
    bar.add(move, forKey: "move")
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(a[3])!) { exit(0) }
    app.run()
case "display": // One display per process, as in the app: display 2560 1600 60 retina
    let a = CommandLine.arguments, w = Int(a[2])!, h = Int(a[3])!, fps = Int(a[4])!, retina = a.count > 5
    let name = "display \(w)x\(h)@\(fps)\(retina ? " Retina" : "")"
    guard let d = VirtualDisplay(name: "Self Test", serial: UInt32(w + fps + (retina ? 1 : 0)), width: UInt32(w), height: UInt32(h), fps: Double(fps), retina: retina) else { check(false, name + " created"); break }
    Task {
        let t = Date(), ok = await d.activate(size: Size(w: w, h: h), fps: fps, retina: retina)
        print("    ", name, CGDisplayCopyDisplayMode(d.displayID).map { "-> \($0.pixelWidth)x\($0.pixelHeight) px, \($0.width)x\($0.height) pt, \($0.refreshRate) Hz" } ?? "-> no mode", String(format: "in %.1f s", Date().timeIntervalSince(t)))
        check(ok, name + " active")
        exit(failed ? 1 : 0)
    }
    NSApplication.shared.run() // macOS only refreshes the display list inside a real event loop.
case "window": // Shows a Settings page for a few seconds, to be captured: window PAGE|setup [light|dark] [new|connected|readme|running|update|phone]
    let a = CommandLine.arguments + ["", ""], app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.appearance = NSAppearance(named: a[3] == "dark" ? .darkAqua : .aqua)
    app.applicationIconImage = NSImage(contentsOfFile: "../assets/AppIcon.icns")
    let own = "lldx.selftest3.\(ProcessInfo.processInfo.processIdentifier)", suite = UserDefaults(suiteName: own)! // Several may run at once
    ; suite.removePersistentDomain(forName: own)
    let d = DisplaySettings(store: suite), u = Updater(version: a[4] == "update" ? "0.0.1" : "999.0.0")
    if a[4] != "new" { d.connect(Hello(token: "", model: "LENOVO Legion Tab", w: 2560, h: 1600, rates: [60, 120, 165], hevc: true, decodeFps: 486, aspect: "Native", panelW: 2560, panelH: 1600)) }
    if a[4] == "phone" { d.connect(Hello(token: "", model: "vivo I2501", w: 3168, h: 1440, rates: [60, 120, 144], hevc: true, decodeFps: 465, aspect: "Native", panelW: 3168, panelH: 1440)) }
    if a[4] == "running" { d.running = d.editor!.choice; d.editor!.fps = 120 } else if a[4] == "readme" { d.editor!.fps = 165 } else if a[4] != "connected" && a[4] != "phone" { d.disconnect() }
    suite.removePersistentDomain(forName: own)
    if a[2] == "version" { u.check() }
    let m = SettingsModel(display: d, installer: Installer(apk: ""), updater: u)
    m.page = ["display": .display, "connect": .connect, "android": .android, "version": .version, "about": .about][a[2]] ?? .display
    let w = a[2] == "setup" ? Placement.window("Set Up LLDX", SetupView(setup: AdbSetup())) : SettingsWindow.make(m)
    if a[2] == "connect" { w.setContentSize(NSSize(width: 765, height: 860)) } // All of it, without scrolling
    w.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { print(w.windowNumber); fflush(stdout) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { suite.removePersistentDomain(forName: own); exit(0) }
    app.run()
default: print("usage: selftest modes | stream | display W H FPS [retina]")
}
exit(failed ? 1 : 0)
