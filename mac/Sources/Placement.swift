import AppKit
import SwiftUI

/// Keeps LLDX's own windows from opening on top of each other.
enum Placement {
    static func window<V: View>(_ title: String, _ view: V) -> NSWindow {
        let c = NSHostingController(rootView: view), w = NSWindow(contentViewController: c)
        w.title = title
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.setContentSize(c.view.fittingSize) // Otherwise its size is only known once it is on screen
        w.center()
        return w
    }

    /// Shows `w` in front, moving it beside any of `others` it would cover. A window the user moved clear stays where it is.
    static func show(_ w: NSWindow, beside others: [NSWindow?]) {
        let open = others.compactMap { $0 }.filter { $0 !== w && $0.isVisible }
        if let area = (open.first?.screen ?? w.screen ?? NSScreen.main)?.visibleFrame {
            w.setFrameOrigin(origin(for: w.frame, avoiding: open.map(\.frame), in: area))
            // No room beside it where it is: centre the pair.
            if open.count == 1, let o = open.first, o.frame.intersects(w.frame), o.frame.width + 16 + w.frame.width <= area.width {
                let x = area.midX - (o.frame.width + 16 + w.frame.width) / 2, top = max(o.frame.maxY, area.minY + w.frame.height)
                o.setFrameOrigin(NSPoint(x: x, y: top - o.frame.height))
                w.setFrameOrigin(NSPoint(x: x + o.frame.width + 16, y: top - w.frame.height))
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    static func origin(for f: NSRect, avoiding others: [NSRect], in area: NSRect, gap: CGFloat = 16) -> NSPoint {
        func free(_ r: NSRect) -> Bool { !others.contains { $0.intersects(r) } }
        if free(f) { return f.origin }
        // Beside with the tops level, then below, then above.
        let spots = others.flatMap { o in [
            NSPoint(x: o.maxX + gap, y: o.maxY - f.height), NSPoint(x: o.minX - gap - f.width, y: o.maxY - f.height),
            NSPoint(x: o.minX, y: o.minY - gap - f.height), NSPoint(x: o.minX, y: o.maxY + gap)] }
        for p in spots {
            // Slide it back onto the screen if that still leaves both uncovered.
            let x = min(max(p.x, area.minX), area.maxX - f.width), y = min(max(p.y, area.minY), area.maxY - f.height)
            if free(NSRect(x: x, y: y, width: f.width, height: f.height)) { return NSPoint(x: x, y: y) }
        }
        return NSPoint(x: f.minX + 40, y: f.minY - 40) // No room anywhere: at least show that there are two
    }
}
