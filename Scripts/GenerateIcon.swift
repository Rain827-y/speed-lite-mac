import AppKit

let folder = URL(fileURLWithPath: "SpeedLite/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
var images = [[String: String]]()
func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 1024)
        transform.concat()
        let base = NSBezierPath(roundedRect: CGRect(x: 91, y: 91, width: 842, height: 842), xRadius: 194, yRadius: 194)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 35
        shadow.shadowOffset = CGSize(width: 0, height: -16)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shadow.set()
        color(0x0C1424).setFill()
        base.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: color(0x101626), ending: color(0x344B59))!.draw(in: base, angle: 75)
        base.lineWidth = 5
        NSColor.white.withAlphaComponent(0.18).setStroke()
        base.stroke()
        for up in [true, false] {
            let x: CGFloat = up ? 366 : 658
            let d: CGFloat = up ? 1 : -1
            let path = NSBezierPath()
            path.lineWidth = 82
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: CGPoint(x: x, y: 512 - d * 192))
            path.line(to: CGPoint(x: x, y: 512 + d * 212))
            path.move(to: CGPoint(x: x - 112, y: 512 + d * 100))
            path.line(to: CGPoint(x: x, y: 512 + d * 212))
            path.line(to: CGPoint(x: x + 112, y: 512 + d * 100))
            color(up ? 0x66F1C3 : 0x63BEFF).setStroke()
            path.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "Icon-\(size)@\(scale)x.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
let catalog: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appendingPathComponent("Contents.json"))
