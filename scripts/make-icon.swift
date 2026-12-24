// Draws Jumper's placeholder icon into the asset catalog.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit

let out = "Jumper/Resources/Assets.xcassets/AppIcon.appiconset"

func draw(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // macOS icon grid: the shape fills about 80% of the canvas.
    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let path = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.98, alpha: 1),
                        NSColor(calibratedRed: 0.42, green: 0.25, blue: 0.92, alpha: 1)])!
        .draw(in: path, angle: -60)

    // An arc with an arrowhead: a jump.
    NSColor.white.setStroke()
    NSColor.white.setFill()
    let w = rect.width
    let arc = NSBezierPath()
    arc.lineWidth = w * 0.085
    arc.lineCapStyle = .round
    let start = NSPoint(x: rect.minX + w * 0.24, y: rect.minY + w * 0.30)
    let end = NSPoint(x: rect.minX + w * 0.70, y: rect.minY + w * 0.42)
    arc.move(to: start)
    arc.curve(to: end, controlPoint1: NSPoint(x: rect.minX + w * 0.30, y: rect.minY + w * 0.82),
              controlPoint2: NSPoint(x: rect.minX + w * 0.66, y: rect.minY + w * 0.82))
    arc.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: end.x - w * 0.13, y: end.y + w * 0.06))
    head.line(to: NSPoint(x: end.x + w * 0.02, y: end.y - w * 0.12))
    head.line(to: NSPoint(x: end.x + w * 0.11, y: end.y + w * 0.09))
    head.close()
    head.fill()
    // Ground line.
    let ground = NSBezierPath(roundedRect: NSRect(x: rect.minX + w * 0.18, y: rect.minY + w * 0.17,
                                                  width: w * 0.64, height: w * 0.05),
                              xRadius: w * 0.025, yRadius: w * 0.025)
    NSColor.white.withAlphaComponent(0.55).setFill()
    ground.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = points * scale
    let name = "icon-\(px).png"
    try! draw(size: px).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
}
let json = try! JSONSerialization.data(withJSONObject: ["images": images, "info": ["author": "xcode", "version": 1]],
                                       options: [.prettyPrinted, .sortedKeys])
try! json.write(to: URL(fileURLWithPath: "\(out)/Contents.json"))
print("wrote \(images.count) images")
