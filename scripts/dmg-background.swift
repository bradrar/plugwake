// Draws the background for the installer window (drag the app to Applications).
// Usage: swift scripts/dmg-background.swift <output.png> <scale 1|2>
import AppKit

let out = CommandLine.arguments[1]
let scale = CGFloat(Double(CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "1") ?? 1)
let size = NSSize(width: 640, height: 400)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                           pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Soft light background.
NSGradient(starting: NSColor(calibratedWhite: 0.99, alpha: 1),
           ending: NSColor(calibratedWhite: 0.93, alpha: 1))!
    .draw(in: NSRect(origin: .zero, size: size), angle: -90)

func text(_ s: String, _ y: CGFloat, _ font: NSFont, _ color: NSColor) {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
    s.draw(in: NSRect(x: 0, y: y, width: size.width, height: 30), withAttributes: a)
}
text("Lid on Charger", 340, .systemFont(ofSize: 22, weight: .semibold), NSColor(calibratedWhite: 0.15, alpha: 1))
text("Drag the app to Applications to install", 312, .systemFont(ofSize: 14), NSColor(calibratedWhite: 0.4, alpha: 1))

// Arrow between the two icons (icons sit at x=160 and x=480, y=200 from the top).
let arrow = NSBezierPath()
arrow.lineWidth = 5
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
let y: CGFloat = 400 - 200
arrow.move(to: NSPoint(x: 250, y: y)); arrow.line(to: NSPoint(x: 385, y: y))
arrow.move(to: NSPoint(x: 365, y: y + 18)); arrow.line(to: NSPoint(x: 388, y: y)); arrow.line(to: NSPoint(x: 365, y: y - 18))
NSColor(calibratedWhite: 0.55, alpha: 1).setStroke()
arrow.stroke()

text("First open: System Settings > Privacy & Security > Open Anyway", 48,
     .systemFont(ofSize: 11), NSColor(calibratedWhite: 0.5, alpha: 1))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
