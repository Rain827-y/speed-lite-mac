// Render the real views with fixed data. This never samples the host's network or desktop.
import AppKit
import SwiftUI

@main
@MainActor
struct GeneratePreviews {
    static let sample = Rate(up: 2_860_000, down: 32_400_000)

    static func main() throws {
        _ = NSApplication.shared
        let panel = ranking()
        let icon = NSImage(contentsOfFile: "SpeedLite/Assets.xcassets/AppIcon.appiconset/Icon-256@2x.png")!
        try render("Overview", size: CGSize(width: 920, height: 474)) { rect in
            wallpaper(rect, colors: [0x061d30, 0x154060, 0x239aaf, 0x3871cb, 0x142c65])
            let center: CGFloat = 225
            draw(icon, in: CGRect(x: center - 65, y: 95, width: 130, height: 130))
            label("Speed Lite", x: center, y: 229, size: 60, weight: .bold)
            label("macOS 实时网速与应用流量排行", x: center, y: 311, size: 19, weight: .medium)
            meter(at: CGPoint(x: 661, y: 58), rate: sample)
            let frame = CGRect(origin: CGPoint(x: 475, y: 80), size: panel.size)
            glass(frame, radius: 20) { draw(panel, in: frame) }
        }
        try render("Floating", size: CGSize(width: 260, height: 126)) { rect in
            wallpaper(rect, colors: [0x316687, 0x88c3c6, 0xf4e3ad, 0x82c7ce, 0x198295])
            meter(at: CGPoint(x: rect.midX, y: rect.midY), rate: sample)
        }
        try render("Docked", size: CGSize(width: 260, height: 126)) { rect in
            wallpaper(rect, colors: [0x1b4760, 0x317e97, 0x8cd9bb, 0x51b6ae, 0x15678c])
            let inset = Placement.stripSize.height / 2
            meter(at: CGPoint(x: rect.midX, y: rect.maxY - inset), edge: .bottom, rate: Rate(up: 30e6, down: 80e6))
            meter(at: CGPoint(x: rect.maxX - inset, y: rect.midY), edge: .right, rate: Rate(up: 100e6, down: 100e6))
        }
        try render("Meters", size: CGSize(width: 920, height: 292)) { rect in
            wallpaper(rect, colors: [0x07192a, 0x123755, 0x155667, 0x185576, 0x172d55])
            let speeds: [Double] = [0, 8_000, 10e6, 30e6, 60e6, 80e6, 100e6]
            let width = (rect.width - 52) / CGFloat(speeds.count)
            for (index, speed) in speeds.enumerated() {
                let x = 26 + (CGFloat(index) + 0.5) * width
                // Enlarge the actual strip so the unlit cells and center gap stay visible on GitHub.
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.cgContext.scaleBy(x: 2, y: 2)
                meter(at: CGPoint(x: x / 2, y: 59), edge: .right, rate: Rate(up: speed, down: speed))
                NSGraphicsContext.restoreGraphicsState()

                var scale = MeterScale()
                scale.update(speed)
                label(SpeedText(speed).full, x: x, y: 224, size: 17, weight: .semibold)
                label("\(scale.litCells) 格", x: x, y: 249, size: 14, weight: .medium, opacity: 0.74)
            }
        }
        try render("MenuBar", size: CGSize(width: 260, height: 126)) { rect in
            wallpaper(rect, colors: [0x192c64, 0x5e65b6, 0xd1b9e8, 0x858acc, 0x515eb8])
            menuBar()
        }
    }

    static func ranking() -> NSImage {
        let model = RankingModel()
        let uploads: [Double] = [0.6,0.5,1.8,2,1.2,1,1.5,1.3,4.8,5.3,2.7,0.6,0.8,0.9,1.5,0.8,1.3,2.1,3.8,3.6,4.7,1.4,1.1,1.8,1.4,1.7,3.4,3.1,2.8]
        let downloads: [Double] = [8,9,4,6,18,28,27,36,26,18,14,6,5,7,20,18,9,8,28,40,38,44,37,25,17,18,28,36,29]
        for (up, down) in zip(uploads, downloads) {
            model.record(Rate(up: up * 1e6, down: down * 1e6))
        }
        model.record(sample)
        func usage(_ id: String, _ name: String, up: Double, down: Double) -> AppUsage {
            let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple." + id)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
            return AppUsage(id: id, name: name, icon: icon, rate: Rate(up: up, down: down))
        }
        model.rows = [
            usage("AppStore", "App Store", up: 286_000, down: 21_400_000),
            usage("Safari", "Safari", up: 1_210_000, down: 8_410_000),
            usage("Photos", "照片", up: 1_140_000, down: 2_240_000),
            usage("Music", "音乐", up: 224_000, down: 350_000)
        ]
        _ = model.adjustHeight(for: model.rows.count)
        model.state = .ready

        // A backing window lets NSHostingView lay out the scrollable rows offscreen.
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: model.size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        let host = NSHostingView(rootView: RankingView(model: model) { }.background(Color(nsColor: color(0x344c62))))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.display()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        let image = NSImage(size: model.size)
        image.addRepresentation(rep)
        return image
    }

    static func meter(at center: CGPoint, edge: Edge? = nil, rate: Rate) {
        let size = Placement.make(center: center, edge: edge, in: CGRect(x: 0, y: 0, width: 920, height: 474)).frame.size
        let frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        let view = MeterView(frame: CGRect(origin: .zero, size: size))
        view.edge = edge
        view.rate = rate
        glass(frame, radius: edge == nil ? size.height / 2 : 6) {
            let move = NSAffineTransform()
            move.translateX(by: frame.minX, yBy: frame.minY)
            move.concat()
            view.draw(view.bounds)
        }
    }

    static func glass(_ rect: CGRect, radius: CGFloat, content: () -> Void) {
        let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shadow.shadowBlurRadius = radius
        shadow.shadowOffset = CGSize(width: 0, height: -radius / 2)
        shadow.set()
        color(0x2b4054).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        content()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.22).setStroke()
        shape.lineWidth = 0.75
        shape.stroke()
    }

    static func menuBar() {
        color(0x161931).withAlphaComponent(0.55).setFill()
        CGRect(x: 0, y: 0, width: 260, height: 32).fill()
        // Draw the system template in white against the dark example menu bar.
        let image = MeterView.statusImage(for: sample)
        image.isTemplate = false
        image.lockFocus()
        NSColor.white.setFill()
        CGRect(origin: .zero, size: image.size).fill(using: .sourceAtop)
        image.unlockFocus()
        draw(image, in: CGRect(origin: CGPoint(x: 14, y: 5), size: image.size))
        for (name, x, width) in [("battery.100percent", 95, 25), ("wifi", 134, 17), ("magnifyingglass", 166, 14)] {
            let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(paletteColors: [.white]))!
            draw(symbol, in: CGRect(x: x, y: 9, width: width, height: 14))
        }
        label("09:41", x: 221, y: 8, size: 13, weight: .medium)
    }

    static func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    static func wallpaper(_ rect: CGRect, colors: [Int]) {
        let palette = colors.map(color)
        let w = rect.width, h = rect.height
        NSGradient(starting: palette[0], ending: palette[2])!.draw(in: rect, angle: 12)
        for i in 0..<3 {
            let offset = CGFloat(i) * 0.115
            let path = NSBezierPath()
            path.move(to: CGPoint(x: -1, y: h * (0.76 + offset)))
            path.curve(to: CGPoint(x: w + 1, y: h * (-0.32 + 2.7 * offset)),
                       controlPoint1: CGPoint(x: w * 0.50, y: h * (1.22 + offset)),
                       controlPoint2: CGPoint(x: w * 0.59, y: h * (-0.14 + 4 * offset)))
            path.line(to: CGPoint(x: w + 1, y: h + 1))
            path.line(to: CGPoint(x: -1, y: h + 1))
            path.close()
            NSGradient(colors: [palette[1 + i], palette[2 + i], palette[1]])!.draw(in: path, angle: 64)
            NSColor.white.withAlphaComponent(0.17).setStroke()
            path.lineWidth = 0.7
            path.stroke()
        }
    }

    static func label(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: NSFont.Weight, opacity: CGFloat = 1) {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let title = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(opacity)])
        title.draw(at: CGPoint(x: x - title.size().width / 2, y: y))
    }

    static func draw(_ image: NSImage, in rect: CGRect) {
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    static func render(_ name: String, size: CGSize, content: (CGRect) -> Void) throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2,
                                   pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        cg.translateBy(x: 0, y: size.height * 2)
        cg.scaleBy(x: 2, y: -2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let rect = CGRect(origin: .zero, size: size)
        NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).addClip()
        content(rect)
        NSGraphicsContext.restoreGraphicsState()
        let file = URL(fileURLWithPath: "docs/\(name).png")
        try rep.representation(using: .png, properties: [:])!.write(to: file)
    }
}
