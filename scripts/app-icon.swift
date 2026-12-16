// Draws the Plugwake app icon (a closed laptop with a charging bolt above it)
// and writes an .iconset folder. Convert with: iconutil -c icns <iconset>
// Usage: swift scripts/app-icon.swift <output.iconset> [preview.png]
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> NSColor {
    NSColor(calibratedRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // Work in a 1024 x 1024 design space (y goes up).
    let t = NSAffineTransform(); t.scale(by: s / 1024); t.concat()

    // Background: macOS icon grid, 824 x 824 rounded square, dark graphite.
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0x2B3038), ending: color(0x101216))!.draw(in: bg, angle: -90)

    // Closed laptop, seen from the front: lid slab, then the slightly wider base.
    let lid = NSBezierPath(roundedRect: NSRect(x: 222, y: 318, width: 580, height: 74), xRadius: 26, yRadius: 26)
    NSGradient(starting: color(0xC9CED6), ending: color(0x8C929C))!.draw(in: lid, angle: -90)
    let base = NSBezierPath(roundedRect: NSRect(x: 180, y: 270, width: 664, height: 52), xRadius: 24, yRadius: 24)
    NSGradient(starting: color(0xE4E7EC), ending: color(0xA4AAB3))!.draw(in: base, angle: -90)
    // Thumb notch on the front of the base.
    color(0x7D838D).setFill()
    NSBezierPath(roundedRect: NSRect(x: 452, y: 304, width: 120, height: 14), xRadius: 7, yRadius: 7).fill()

    // Charging bolt above the laptop.
    let bolt = NSBezierPath()
    bolt.move(to: NSPoint(x: 560, y: 838))
    bolt.line(to: NSPoint(x: 392, y: 590))
    bolt.line(to: NSPoint(x: 500, y: 590))
    bolt.line(to: NSPoint(x: 452, y: 432))
    bolt.line(to: NSPoint(x: 640, y: 690))
    bolt.line(to: NSPoint(x: 528, y: 690))
    bolt.line(to: NSPoint(x: 600, y: 838))
    bolt.close()
    bolt.lineJoinStyle = .round
    NSGradient(starting: color(0x5CF29E), ending: color(0x1FB866))!.draw(in: bolt, angle: -90)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
if CommandLine.arguments.count > 2 {
    try! render(1024).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
