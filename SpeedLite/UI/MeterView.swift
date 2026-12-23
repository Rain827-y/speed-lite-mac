import AppKit

enum Palette {
    static let up = NSColor(srgbRed: 0.33, green: 0.91, blue: 0.73, alpha: 1)
    static let down = NSColor(srgbRed: 0.37, green: 0.75, blue: 1, alpha: 1)

    // Fixed colors from the bottom of each vertical bank (left on a horizontal strip).
    static let uploadSpectrum = [
        0x00C8FF, 0x00F3FF, 0x00FCE8, 0x00FAB5, 0x00F979,
        0x23EA77, 0x7ED671, 0xB7A248, 0xDF6F29, 0xF3360C
    ].map(rgb)

    static let downloadSpectrum = [
        0xFFD8EF, 0xE0C6FF, 0xA4CFFF, 0x5ADDFF, 0x12ECFA,
        0x8DF5C5, 0xFFF88C, 0xFFDE32, 0xFF9416, 0xFF2310
    ].map(rgb)

    private static func rgb(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                green: CGFloat((rgb >> 8) & 0xff) / 255,
                blue: CGFloat(rgb & 0xff) / 255, alpha: 1)
    }
}

final class OverlayPanel: NSPanel {
    init(size: CGSize, name: String) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        title = name
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        animationBehavior = .none
        isMovable = false
        isExcludedFromWindowsMenu = true
    }

    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override var canBecomeKey: Bool { onCancel != nil }
    override var canBecomeMain: Bool { false }
}

final class GlassView: NSVisualEffectView {
    init(size: CGSize, radius: CGFloat) {
        super.init(frame: CGRect(origin: .zero, size: size))
        blendingMode = .behindWindow
        material = .hudWindow
        state = .active
        appearance = NSAppearance(named: .vibrantDark)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        layer?.cornerRadius = radius
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func fill(with child: NSView) {
        child.frame = bounds
        child.autoresizingMask = [.width, .height]
        addSubview(child)
    }
}

final class MeterView: NSView {
    var onClick: (() -> Void)?
    var onDrag: ((CGPoint, CGPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    private var start: CGPoint?
    private var dragging = false
    private var uploadScale = MeterScale()
    private var downloadScale = MeterScale()
    private var glowTimer: Timer?
    private var glowPhase: CGFloat = 0
    var edge: Edge? {
        didSet {
            configureGlowTimer()
            needsDisplay = true
            updateLabel()
        }
    }

    var rate = Rate() {
        didSet {
            uploadScale.update(rate.up)
            downloadScale.update(rate.down)
            configureGlowTimer()
            needsDisplay = true
            updateLabel()
        }
    }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    deinit {
        glowTimer?.invalidate()
    }

    private func configureGlowTimer() {
        guard edge != nil, window?.isVisible == true, uploadScale.litCells > 0 || downloadScale.litCells > 0 else {
            glowTimer?.invalidate()
            glowTimer = nil
            return
        }
        guard glowTimer == nil else { return }
        // A 15 Hz pulse is enough for a soft LED glow and keeps the utility
        // lightweight while the meter is docked.
        let timer = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.glowPhase += 0.12
            self.needsDisplay = true
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        glowTimer = timer
    }

    private func updateLabel() {
        let label = "上行 \(SpeedText(rate.up).full)，下行 \(SpeedText(rate.down).full)"
        setAccessibilityLabel(label)
        toolTip = edge == nil ? nil : label
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    private func screenPoint(_ event: NSEvent) -> CGPoint {
        event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        start = screenPoint(event)
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let point = screenPoint(event)
        if !dragging && hypot(start.x - point.x, start.y - point.y) < 3 { return }
        dragging = true
        onDrag?(start, point)
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        // The final drag event already positioned the panel. A resize when
        // undocking can change the window-relative coordinates at mouse-up.
        if dragging { onDragEnd?() }
        else { onClick?() }
        self.start = nil
        dragging = false
    }

    override func rightMouseDown(with event: NSEvent) { onContextMenu?(event) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.07, green: 0.082, blue: 0.105, alpha: 0.54).setFill()
        bounds.fill()
        if let edge {
            drawStrip(vertical: edge.vertical)
        } else {
            drawSpeed(rate.up, centerX: bounds.width * 0.25 + 1, upload: true)
            drawSpeed(rate.down, centerX: bounds.width * 0.75 - 1, upload: false)
            NSColor.white.withAlphaComponent(0.16).setFill()
            CGRect(x: bounds.midX - 0.5, y: bounds.midY - 5, width: 1, height: 10).fill()
        }
    }

    private func drawSpeed(_ rate: Double, centerX: CGFloat, upload: Bool) {
        let text = SpeedText(rate)
        let value = NSAttributedString(string: text.value, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white
        ])
        let unit = NSAttributedString(string: text.unit, attributes: [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.72)
        ])
        let x = (centerX - (value.size().width + unit.size().width + 14) / 2).rounded()
        Self.arrow(at: CGPoint(x: x + 4, y: bounds.midY), up: upload, size: 8.5,
                   color: upload ? Palette.up : Palette.down)
        value.draw(at: CGPoint(x: x + 11, y: bounds.midY - 7.5))
        unit.draw(at: CGPoint(x: x + 14 + value.size().width.rounded(), y: bounds.midY - 5.5))
    }

    private func drawStrip(vertical: Bool) {
        let well = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
        NSColor.black.withAlphaComponent(0.62).setFill()
        well.fill()
        NSColor.white.withAlphaComponent(0.13).setStroke()
        well.lineWidth = 0.55
        well.stroke()

        drawBank(upload: true, level: uploadScale.litCells, vertical: vertical)
        drawBank(upload: false, level: downloadScale.litCells, vertical: vertical)
        // Paint last so the glow can never light the empty slot.
        NSColor.black.setFill()
        StripLayout.separator(vertical: vertical).fill()
    }

    private func drawBank(upload: Bool, level: Int, vertical: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let lenses = upload ? Self.uploadLenses : Self.downloadLenses
        let pulse = 0.5 + 0.5 * sin(glowPhase + (upload ? 0 : 0.7))
        for index in 0..<level {
            let cell = StripLayout.cell(index, upload: upload, vertical: vertical)
            let halo = lenses[index].halo
            let peak = index == level - 1
            context.saveGState()
            context.setAlpha(peak ? 0.36 + 0.09 * pulse : 0.28)
            context.translateBy(x: cell.midX, y: cell.midY)
            let length = max(cell.width, cell.height) / 2 + 1.5
            let breadth = min(cell.width, cell.height) / 2 + 1
            context.scaleBy(x: vertical ? length : breadth, y: vertical ? breadth : length)
            halo.draw(fromCenter: .zero, radius: 0, toCenter: .zero, radius: 1, options: [])
            context.restoreGState()
        }
        // Keep the separators nearly black while leaving the side glow visible.
        let first = StripLayout.cell(0, upload: upload, vertical: vertical)
        let last = StripLayout.cell(MeterScale.count - 1, upload: upload, vertical: vertical)
        NSColor.black.withAlphaComponent(0.83).setFill()
        first.union(last).fill()
        for (index, lens) in lenses.enumerated() {
            let cell = StripLayout.cell(index, upload: upload, vertical: vertical)
            let face = NSBezierPath(roundedRect: cell, xRadius: 0.45, yRadius: 0.45)
            if index < level {
                lens.glass.draw(in: face, angle: vertical ? 0 : 90)
            } else {
                Self.unlitCell.setFill()
                face.fill()
            }
        }
    }

    // A fixed neutral gray keeps every unlit position countable, even at night.
    private static let unlitCell = NSColor(srgbRed: 0.24, green: 0.27, blue: 0.32, alpha: 1)

    private struct Lens {
        let glass: NSGradient
        let halo: NSGradient

        init(_ color: NSColor) {
            let rim = color.blended(withFraction: 0.21, of: .black) ?? color
            let center = color.blended(withFraction: 0.23, of: .white) ?? color
            glass = NSGradient(colors: [rim, color, center, color, rim])!
            halo = NSGradient(colors: [color, color.withAlphaComponent(0.78),
                                       color.withAlphaComponent(0)], atLocations: [0, 0.50, 1],
                              colorSpace: .sRGB)!
        }
    }

    private static let uploadLenses = Palette.uploadSpectrum.map(Lens.init)
    private static let downloadLenses = Palette.downloadSpectrum.map(Lens.init)

    static func arrow(at center: CGPoint, up: Bool, size: CGFloat, color: NSColor) {
        let path = NSBezierPath()
        path.lineWidth = size >= 8 ? 1.5 : 1.35
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        let dy = (up ? -1 : 1) * size * 0.5
        path.move(to: CGPoint(x: center.x, y: center.y - dy))
        path.line(to: CGPoint(x: center.x, y: center.y + dy))
        path.move(to: CGPoint(x: center.x - size * 0.36, y: center.y + dy * 0.24))
        path.line(to: CGPoint(x: center.x, y: center.y + dy))
        path.line(to: CGPoint(x: center.x + size * 0.36, y: center.y + dy * 0.24))
        color.setStroke()
        path.stroke()
    }

    static func statusImage(for rate: Rate) -> NSImage {
        let image = NSImage(size: CGSize(width: 66, height: 22), flipped: true) { _ in
            for (index, speed) in [rate.up, rate.down].enumerated() {
                let y = CGFloat(index * 11)
                let text = SpeedText(speed)
                arrow(at: CGPoint(x: 4.5, y: y + 5.5), up: index == 0, size: 7, color: .black)
                let value = NSAttributedString(string: text.value, attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold),
                    .foregroundColor: NSColor.black
                ])
                let unit = NSAttributedString(string: text.unit, attributes: [
                    .font: NSFont.systemFont(ofSize: 9, weight: .medium),
                    .foregroundColor: NSColor.black
                ])
                value.draw(at: CGPoint(x: 38 - value.size().width.rounded(), y: y - 1))
                unit.draw(at: CGPoint(x: 41, y: y))
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "上行 \(SpeedText(rate.up).full)，下行 \(SpeedText(rate.down).full)"
        return image
    }
}
