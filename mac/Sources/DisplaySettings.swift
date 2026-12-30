import Foundation

enum Kind: String, Codable { case mirror, extend }

struct Choice: Codable, Equatable {
    var kind: Kind = .extend
    var size: Size
    var fps: Int
    var retina: Bool

    static func standard(for d: Hello) -> Choice { Starting().choice(for: d) }
    /// A saved choice is only reused if this device still offers it.
    func valid(for d: Hello) -> Bool {
        Modes.sizes(for: d).contains(size) && Modes.rates(for: size, device: d).contains(fps)
    }
}

/// What a device LLDX has not seen before starts with. Its real sizes and rates are not known yet, so these are upper limits.
struct Starting: Codable, Equatable {
    static let allLines = [0, 1600, 1440, 1200, 1080, 900, 800, 720], allRates = [30, 60, 90, 120, 144, 165, 185]
    var aspect = "Native"
    var lines = 0 // 0 is the device's own resolution
    var fps = 60
    var retina = true

    func choice(for d: Hello) -> Choice {
        let all = Modes.sizes(for: d), s = lines == 0 ? all[0] : all.first { $0.h <= lines } ?? all.last!
        return Choice(size: s, fps: Modes.rates(for: s, device: d).last { $0 <= fps } ?? 60, retina: retina && s.w >= 1920)
    }
}

/// The settings of one device, connected or not.
final class DeviceSettings: ObservableObject {
    @Published private(set) var choice: Choice
    /// The device as it will be with the aspect ratio picked here.
    @Published private(set) var device: Hello
    /// The device as it last described itself.
    let actual: Hello
    var onChange: (() -> Void)?

    init(_ c: Choice, _ actual: Hello, reshaped: Hello? = nil) { choice = c; self.actual = actual; device = reshaped ?? actual }

    var aspect: String {
        get { device.aspect ?? "" }
        set {
            let next = Modes.reshape(actual, to: newValue)
            choice = Modes.carry(choice, from: device, to: next)
            device = next
            onChange?()
        }
    }
    var size: Size {
        get { choice.size }
        set {
            var c = choice
            c.size = newValue
            let r = Modes.rates(for: newValue, device: device)
            if !r.contains(c.fps) { c.fps = r.last { !Modes.mayStutter(newValue, fps: $0) } ?? 60 }
            choice = c
            onChange?()
        }
    }
    var fps: Int { get { choice.fps } set { choice.fps = newValue; onChange?() } }
    var retina: Bool { get { choice.retina } set { choice.retina = newValue; onChange?() } }
    var kind: Kind { get { choice.kind } set { choice.kind = newValue; onChange?() } }

    /// Custom can only be drawn on the device, so it is listed just while it is in use there.
    var aspects: [String] { Modes.aspects + (actual.aspect == "Custom" ? ["Custom"] : []) }
    var canPickAspect: Bool { actual.aspect != nil && actual.panelW != nil }
}

/// Every device's display settings, saved as they are changed. Used on the main thread.
final class DisplaySettings: ObservableObject {
    /// Stands for devices LLDX has not seen before in `selected`.
    static let newDevices = ""

    @Published private(set) var known: [String] = []
    @Published private(set) var connected: String?
    /// What is being streamed, if anything.
    @Published var running: Choice?
    @Published var starting: Starting { didSet { put(starting, "starting") } }
    @Published private(set) var editor: DeviceSettings?
    @Published var selected = newDevices { didSet { if selected != oldValue { editor = settings(for: selected) } } }

    private let store: UserDefaults
    private var live: Hello?

    init(store: UserDefaults = .standard) {
        self.store = store
        starting = Self.get("starting", store) ?? Starting()
        list()
        selected = known.first ?? Self.newDevices
        editor = settings(for: selected) // didSet does not run inside init
    }

    /// The device described itself, on connecting or after changing shape.
    func connect(_ h: Hello) {
        let m = h.model, before = settings(for: m)
        // Changed on the device itself while connected: that is newer than what was picked here.
        if let l = live, l.model == m, l.aspect != h.aspect { store.removeObject(forKey: "aspect." + m) }
        if before == nil, store.data(forKey: "choice." + m) == nil, starting.aspect != "Native", h.aspect != nil, h.panelW != nil {
            store.set(starting.aspect, forKey: "aspect." + m)
        }
        if store.string(forKey: "aspect." + m) == h.aspect { store.removeObject(forKey: "aspect." + m) }
        var kept = h
        kept.token = "" // The pairing token does not belong with the settings
        put(kept, "device." + m)
        live = h
        if let before, let now = settings(for: m), before.device.w != now.device.w || before.device.h != now.device.h {
            put(Modes.carry(before.choice, from: before.device, to: now.device), "choice." + m)
        }
        // From now on it has its own settings, whatever is chosen for new devices later.
        if store.data(forKey: "choice." + m) == nil, let s = settings(for: m) { put(s.choice, "choice." + m) }
        list()
        connected = m
        selected = m
        editor = settings(for: m)
    }

    func disconnect() { connected = nil; running = nil }

    /// Nil for a device that has never been connected.
    func settings(for model: String) -> DeviceSettings? {
        guard let h: Hello = Self.get("device." + model, store) else { return nil }
        let d = store.string(forKey: "aspect." + model).map { Modes.reshape(h, to: $0) } ?? h
        let saved: Choice? = Self.get("choice." + model, store)
        let s = DeviceSettings(saved.flatMap { $0.valid(for: d) ? $0 : nil } ?? starting.choice(for: d), h, reshaped: d)
        s.onChange = { [weak self, weak s] in
            guard let self, let s else { return }
            self.put(s.choice, "choice." + model)
            // The device only takes a new aspect ratio while connected, so keep it until then.
            if s.aspect == s.actual.aspect ?? "" { self.store.removeObject(forKey: "aspect." + model) }
            else { self.store.set(s.aspect, forKey: "aspect." + model) }
        }
        return s
    }

    private func list() {
        known = store.dictionaryRepresentation().keys.filter { $0.hasPrefix("device.") }.map { String($0.dropFirst(7)) }.sorted()
    }
    private func put<T: Encodable>(_ v: T, _ key: String) { if let d = try? JSONEncoder().encode(v) { store.set(d, forKey: key) } }
    private static func get<T: Decodable>(_ key: String, _ store: UserDefaults) -> T? {
        store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
