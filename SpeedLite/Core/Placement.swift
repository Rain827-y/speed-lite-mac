import CoreGraphics
import Foundation

enum Edge: String, CaseIterable {
    case left, right, top, bottom
    var vertical: Bool { self == .left || self == .right }

    func distance(from p: CGPoint, to screen: CGRect) -> CGFloat {
        switch self {
        case .left: p.x - screen.minX
        case .right: screen.maxX - p.x
        case .top: screen.maxY - p.y
        case .bottom: p.y - screen.minY
        }
    }

    func gap(from rect: CGRect, to screen: CGRect) -> CGFloat {
        switch self {
        case .left: rect.minX - screen.minX
        case .right: screen.maxX - rect.maxX
        case .top: screen.maxY - rect.maxY
        case .bottom: rect.minY - screen.minY
        }
    }
}

enum StripLayout {
    private static let pitch: CGFloat = 4
    private static let padding: CGFloat = 5
    // One unused slot between the two banks, including the normal spacing on either side.
    private static let downloadStart = MeterScale.count + 1
    static let size = CGSize(width: padding * 2 + CGFloat(downloadStart + MeterScale.count) * pitch - 1, height: 15)

    static func separator(vertical: Bool) -> CGRect {
        let start = padding + CGFloat(MeterScale.count) * pitch - 1
        return vertical ? CGRect(x: 2, y: start, width: size.height - 4, height: pitch + 1)
                        : CGRect(x: start, y: 2, width: pitch + 1, height: size.height - 4)
    }

    // The view is flipped, so the bottom cell has the largest y in each group.
    static func cell(_ index: Int, upload: Bool, vertical: Bool) -> CGRect {
        let start = upload ? 0 : downloadStart
        let slot = start + (vertical ? MeterScale.count - 1 - index : index)
        let along = padding + CGFloat(slot) * pitch
        return vertical ? CGRect(x: 3, y: along, width: size.height - 6, height: pitch - 1)
                        : CGRect(x: along, y: 3, width: pitch - 1, height: size.height - 6)
    }
}

struct Placement: Equatable {
    static let pillSize = CGSize(width: 156, height: 28)
    static let stripSize = StripLayout.size
    var frame: CGRect
    var edge: Edge?

    static func initial(in screen: CGRect) -> Placement {
        make(center: CGPoint(x: screen.maxX - 138, y: screen.maxY - 94), edge: nil, in: screen)
    }

    static func make(center: CGPoint, edge: Edge?, in screen: CGRect) -> Placement {
        let size = edge.map { $0.vertical ? CGSize(width: stripSize.height, height: stripSize.width) : stripSize } ?? pillSize
        var rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                          width: size.width, height: size.height)
        switch edge {
        case .left: rect.origin.x = screen.minX
        case .right: rect.origin.x = screen.maxX - size.width
        case .top: rect.origin.y = screen.maxY - size.height
        case .bottom: rect.origin.y = screen.minY
        case nil: break
        }
        return Placement(frame: fit(rect, in: screen), edge: edge)
    }

    static func fit(_ rect: CGRect, in screen: CGRect) -> CGRect {
        CGRect(x: max(screen.minX, min(rect.minX.rounded(), screen.maxX - rect.width)),
               y: max(screen.minY, min(rect.minY.rounded(), screen.maxY - rect.height)),
               width: rect.width, height: rect.height)
    }

    func dragged(from start: CGPoint, to pointer: CGPoint, in screen: CGRect) -> Placement {
        let shifted = frame.offsetBy(dx: pointer.x - start.x, dy: pointer.y - start.y)
        let center = CGPoint(x: shifted.midX, y: shifted.midY)
        if let edge, edge.distance(from: pointer, to: screen) <= 32 {
            return Self.make(center: center, edge: edge, in: screen)
        }

        let freeCenter = edge == nil ? center : pointer
        let pill = CGRect(x: freeCenter.x - Self.pillSize.width / 2,
                          y: freeCenter.y - Self.pillSize.height / 2,
                          width: Self.pillSize.width, height: Self.pillSize.height)
        // After pulling a strip off its edge, let go even if the wider pill would touch it.
        let nearest = Edge.allCases.filter { candidate in
            if candidate == edge { return false }
            return candidate.gap(from: pill, to: screen) <= 10
        }.min { $0.distance(from: pointer, to: screen) < $1.distance(from: pointer, to: screen) }
        let snapCenter = nearest == nil ? freeCenter : pointer
        return Self.make(center: snapCenter, edge: nearest, in: screen)
    }

    static func details(size: CGSize, near anchor: CGRect, edge: Edge?, in visible: CGRect) -> CGRect {
        let margin: CGFloat = 8
        let area = visible.insetBy(dx: margin, dy: margin)
        var x = anchor.midX - size.width / 2
        var y = anchor.minY - size.height - margin
        if edge == .left || edge == .right {
            x = edge == .left ? anchor.maxX + margin : anchor.minX - margin - size.width
            y = anchor.midY - size.height / 2
        } else if y < area.minY {
            if anchor.maxY + size.height + margin <= area.maxY {
                y = anchor.maxY + margin
            } else {
                // A centered pill on a laptop display may not have enough vertical
                // space in either direction. Keep it clickable beside the ranking.
                x = anchor.midX < area.midX ? anchor.maxX + margin : anchor.minX - margin - size.width
                y = anchor.midY - size.height / 2
            }
        }
        return fit(CGRect(origin: CGPoint(x: x, y: y), size: size), in: area)
    }
}
