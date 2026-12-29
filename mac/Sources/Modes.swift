import Foundation

/// What the Android app tells us about its screen (always landscape).
struct Hello: Codable {
    var token: String
    var model: String
    var w: Int
    var h: Int
    var rates: [Int]
    var hevc: Bool
    /// Fastest rate its decoder supports at native size. Missing from receiver version 1.
    var decodeFps: Int?
    /// The aspect ratio chosen on the device: one of Modes.aspects, or "Custom". Missing from older receivers.
    var aspect: String?
    /// The whole screen, when w and h are only the chosen part of it.
    var panelW: Int?
    var panelH: Int?
    /// Largest picture its video chip can decode, which can be smaller than the screen. Missing from older receivers.
    var maxW: Int?
    var maxH: Int?
}

struct Size: Hashable, Codable { var w: Int; var h: Int }

enum Modes {
    /// Offered on the Mac. The names must match Aspect.CHOICES in the Android app.
    static let aspects = ["Native", "21:9", "18:9", "16:9", "16:10", "5:4", "4:3"]

    /// What the device will report once it switches to `aspect`. Same arithmetic as Aspect.area in the Android app.
    static func reshape(_ d: Hello, to aspect: String) -> Hello {
        guard aspect != d.aspect, let pw = d.panelW, let ph = d.panelH else { return d }
        var n = d
        n.aspect = aspect
        let r = aspect.split(separator: ":").compactMap { Double($0) }
        if r.count == 2 {
            let k = r[0] / r[1]
            func down(_ v: Double) -> Int { Int(v + 0.01) / 8 * 8 }
            n.w = down(min(Double(pw), Double(ph) * k))
            n.h = down(min(Double(ph), Double(pw) / k))
        } else { n.w = pw & ~1; n.h = ph & ~1 }
        n.decodeFps = d.decodeFps.map { $0 * d.w * d.h / (n.w * n.h) }
        return n
    }

    /// Native size first, then common heights at the device's own aspect ratio; only sizes the device can decode.
    static func sizes(for d: Hello) -> [Size] {
        var out = [Size(w: d.w & ~1, h: d.h & ~1)]
        for h in [1600, 1440, 1200, 1080, 900, 800, 720] where h < d.h {
            out.append(Size(w: Int((Double(h) * Double(d.w) / Double(d.h)).rounded()) & ~1, h: h))
        }
        let maxW = d.maxW ?? .max, maxH = d.maxH ?? .max
        if out[0].w <= maxW && out[0].h <= maxH { return out }
        out.removeAll { $0.w > maxW || $0.h > maxH }
        // The largest that fits, unless a common size is practically as large.
        let k = min(Double(maxW) / Double(d.w), Double(maxH) / Double(d.h))
        let h = Int(Double(d.h) * k + 0.01) / 8 * 8, w = Int(Double(h) * Double(d.w) / Double(d.h)) & ~1
        if (out.first?.h ?? 0) < h - 16 { out.insert(Size(w: w, h: h), at: 0) }
        return out
    }

    /// Pixels per second an M1 encodes steadily. 3168x1440 at 144 Hz (657 million) holds; 2560x1600 at 165 Hz
    /// (676 million) works on a real tablet but stutters now and then, so it is offered with a warning.
    static let steadyLimit = 660_000_000, offeredLimit = 680_000_000

    static func mayStutter(_ s: Size, fps: Int) -> Bool { s.w * s.h * fps > steadyLimit && fps > 60 }

    /// Rates the panel, the device's decoder and this Mac can all sustain at a size. 60 Hz is always offered.
    static func rates(for s: Size, device: Hello) -> [Int] {
        let pixels = s.w * s.h, panel = max(60, device.rates.max() ?? 60)
        // The device reports its decoder's speed at native size; smaller pictures decode proportionally faster.
        let decoder = device.decodeFps.map { $0 * device.w * device.h / pixels } ?? (pixels <= 2_700_000 ? 120 : 60)
        return [30, 60, 90, 120, 144, 165, 185].filter { r in
            if r <= 60 { return true }
            // Up to 120 Hz looks fine on any faster panel; above that the panel must have the exact mode.
            let shown = r <= 120 ? r <= panel : device.rates.contains { abs($0 - r) <= 1 }
            return shown && r <= decoder && pixels * r <= offeredLimit
        }
    }

    /// The device switched to another aspect ratio: keep the user's mode as close as possible.
    static func carry(_ c: Choice, from old: Hello, to new: Hello) -> Choice {
        var n = c
        let all = sizes(for: new)
        n.size = c.size == sizes(for: old)[0] ? all[0] : all.first { $0.h == c.size.h } ?? all[0]
        n.fps = rates(for: n.size, device: new).last { $0 <= c.fps } ?? 60
        return n
    }

    static func bitrate(_ s: Size, fps: Int) -> Int {
        min(max(Int(Double(s.w * s.h * fps) * 0.2), 12_000_000), 80_000_000)
    }

    /// Fit a source aspect ratio inside the chosen size, even dimensions only.
    static func fit(sourceW: Int, sourceH: Int, into s: Size) -> Size {
        let k = min(Double(s.w) / Double(sourceW), Double(s.h) / Double(sourceH))
        return Size(w: Int((Double(sourceW) * k).rounded()) & ~1, h: Int((Double(sourceH) * k).rounded()) & ~1)
    }
}
