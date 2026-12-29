// Makes both apps' icons from assets/icon.jpg. Run from mac/: swift tools/icons.swift
import AppKit
let art = NSImage(contentsOfFile: "../assets/icon.jpg")!
let artRep = art.representations[0]
let px = CGFloat(artRep.pixelsWide)
art.size = NSSize(width: px, height: px)

func png(_ size: Int, _ path: String, _ draw: (CGFloat) -> Void) {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSGraphicsContext.current!.imageInterpolation = .high
    draw(CGFloat(size))
    NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
let fm = FileManager.default
// Mac: Apple's icon grid is an 824-point rounded square centred in 1024. Crop the art's wide margins.
let set = "build/AppIcon.iconset"
try? fm.removeItem(atPath: set)
try! fm.createDirectory(atPath: set, withIntermediateDirectories: true)
let crop = NSRect(x: px * 0.1, y: px * 0.1, width: px * 0.8, height: px * 0.8)
for base in [16, 32, 128, 256, 512] { for k in [1, 2] {
    png(base * k, "\(set)/icon_\(base)x\(base)\(k == 2 ? "@2x" : "").png") { s in
        let u = s / 1024, box = NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
        let shape = NSBezierPath(roundedRect: box, xRadius: 185 * u, yRadius: 185 * u)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.3); sh.shadowBlurRadius = 20 * u; sh.shadowOffset = NSSize(width: 0, height: -10 * u); sh.set()
        NSColor.white.setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        shape.addClip()
        art.draw(in: box, from: crop, operation: .sourceOver, fraction: 1)
    }
} }
// For the README and the download's guide: the Mac icon, with its round corners.
try? fm.removeItem(atPath: "../docs/images/icon.png")
try! fm.copyItem(atPath: "\(set)/icon_256x256@2x.png", toPath: "../docs/images/icon.png")
// Android: adaptive icon layer, shrunk so that round launcher icons do not cut the art off. Its background gradient
// carries on to the edges, which launchers show when they move the icon.
let dir = "../android/app/src/main/res/mipmap-xxxhdpi"
try! fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
png(432, "\(dir)/ic_launcher_art.png") { s in
    let inner = NSRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.11, dy: s * 0.11)
    func stretch(_ y: CGFloat, _ height: CGFloat, from r: NSRect) { art.draw(in: NSRect(x: 0, y: y, width: s, height: height), from: r, operation: .copy, fraction: 1) }
    stretch(0, inner.minY + 1, from: NSRect(x: 8, y: 8, width: 8, height: 8))
    stretch(inner.maxY - 1, s - inner.maxY + 1, from: NSRect(x: 8, y: px - 16, width: 8, height: 8))
    stretch(inner.minY, inner.height, from: NSRect(x: 8, y: 0, width: 8, height: px))
    art.draw(in: inner, from: .zero, operation: .sourceOver, fraction: 1)
}
