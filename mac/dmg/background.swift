// Draws the picture behind the download window: background.swift OUT.tiff
import AppKit
let W = 660.0, H = 500.0
func draw(_ scale: Int) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W) * scale, pixelsHigh: Int(H) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = NSSize(width: W, height: H)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    // Finder writes the icon names in black or white depending on the Mac's appearance, so this has to suit both.
    NSColor(red: 0.47, green: 0.52, blue: 0.62, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    func text(_ s: String, _ x: Double, _ top: Double, _ size: Double, _ weight: NSFont.Weight, _ c: NSColor, width: Double, center: Bool = false) {
        let p = NSMutableParagraphStyle(); p.alignment = center ? .center : .left; p.lineSpacing = 3
        let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .paragraphStyle: p])
        a.draw(with: NSRect(x: x, y: H - top - 200, width: width, height: 200), options: [.usesLineFragmentOrigin])
    }
    let dark = NSColor(white: 0.11, alpha: 1), orange = NSColor(red: 1, green: 0.42, blue: 0.07, alpha: 1)
    text("1.  Drag LLDX to Applications", 0, 22, 21, .bold, .white, width: W, center: true)
    let arrow = NSBezierPath(); arrow.lineWidth = 7; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 285, y: H - 135)); arrow.line(to: NSPoint(x: 375, y: H - 135))
    arrow.move(to: NSPoint(x: 353, y: H - 113)); arrow.line(to: NSPoint(x: 375, y: H - 135)); arrow.line(to: NSPoint(x: 353, y: H - 157))
    orange.setStroke(); arrow.stroke()
    // The tutorial's icon sits to the right of this card.
    NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: 28, y: 28, width: 412, height: 212), xRadius: 18, yRadius: 18).fill()
    text("2.  macOS will block LLDX the first time", 48, 278, 17, .bold, dark, width: 380)
    text("That is expected: LLDX is not registered with Apple. If you are happy to trust it:", 48, 306, 13.5, .regular, dark, width: 372)
    text("•  Open LLDX from Applications, then click Done.\n•  Go to System Settings > Privacy & Security.\n•  Scroll down and click Open Anyway.", 48, 350, 13.5, .medium, dark, width: 372)
    text("Need help? Open the guide on the right.", 48, 430, 13.5, .bold, NSColor(red: 0.12, green: 0.33, blue: 0.86, alpha: 1), width: 372)
    return r
}
let out = NSMutableData(), dest = CGImageDestinationCreateWithData(out, "public.tiff" as CFString, 2, nil)!
for s in [1, 2] { CGImageDestinationAddImage(dest, draw(s).cgImage!, [kCGImagePropertyDPIWidth: 72 * s, kCGImagePropertyDPIHeight: 72 * s] as CFDictionary) }
CGImageDestinationFinalize(dest); try! (out as Data).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
