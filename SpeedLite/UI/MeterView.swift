import AppKit

enum Palette {
    static let up = NSColor(srgbRed: 0.33, green: 0.91, blue: 0.73, alpha: 1)
    static let down = NSColor(srgbRed: 0.37, green: 0.75, blue: 1, alpha: 1)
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
    var edge: Edge? {
        didSet {
            needsDisplay = true
            updateLabel()
        }
    }

    var rate = Rate() {
        didSet {
            uploadScale.update(rate.up)
            downloadScale.update(rate.down)
            needsDisplay = true
            updateLabel()
        }
    }

    override var isFlipped: Bool { true }
    override var allowsVibrancy: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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
        for upload in [true, false] {
            let color = upload ? Palette.up : Palette.down
            let level = upload ? uploadScale.litCells : downloadScale.litCells
            for index in 0..<MeterScale.count {
                let cell = StripLayout.cell(index, upload: upload, vertical: vertical)
                (index < level ? color : color.withAlphaComponent(0.18)).setFill()
                NSBezierPath(roundedRect: cell, xRadius: 1, yRadius: 1).fill()
            }
        }
    }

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
