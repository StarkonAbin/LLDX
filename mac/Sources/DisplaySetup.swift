import CoreGraphics
import Foundation

extension VirtualDisplay {
    /// macOS does not reliably start a new display in the mode we want (Retina in particular),
    /// and it may restore an old mirroring setup. Wait for the display, then set both explicitly.
    func activate(size: Size, fps: Int, retina: Bool) async -> Bool {
        var points = retina ? Size(w: size.w / 2, h: size.h / 2) : size
        func matches(_ m: CGDisplayMode) -> Bool {
            m.pixelWidth == size.w && m.pixelHeight == size.h && m.width == points.w && m.height == points.h
                && abs(m.refreshRate - Double(fps)) < 1
        }
        var tries = 0
        for _ in 0..<40 {
            let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
            let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] ?? []
            if let current = CGDisplayCopyDisplayMode(displayID), matches(current),
               CGDisplayMirrorsDisplay(displayID) == kCGNullDirectDisplay { return true }
            if let wanted = modes.first(where: matches) {
                var c: CGDisplayConfigRef?
                if CGBeginDisplayConfiguration(&c) == .success {
                    CGConfigureDisplayWithDisplayMode(c, displayID, wanted, nil)
                    if CGDisplayMirrorsDisplay(displayID) != kCGNullDirectDisplay {
                        CGConfigureDisplayMirrorOfDisplay(c, displayID, kCGNullDirectDisplay)
                    }
                    CGCompleteDisplayConfiguration(c, .forSession)
                }
            }
            if !modes.isEmpty {
                // On small displays (below roughly 1700 x 1000) macOS lists a Retina mode but will not use it.
                // Settle for normal scale rather than fail.
                tries += 1
                if tries == 10 { points = size }
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }
}
