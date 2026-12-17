import Foundation
import CoreGraphics

/// Global Accessibility coordinates, with y increasing down from the main screen's top edge.
public enum Tile: String, CaseIterable, Codable, Sendable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, middleThird, lastThird, firstTwo, lastTwo
    case maximize, center, restore, previous, next

    public var title: String {
        switch self {
        case .left: "Left half"
        case .right: "Right half"
        case .top: "Top half"
        case .bottom: "Bottom half"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .firstThird: "Left third"
        case .middleThird: "Middle third"
        case .lastThird: "Right third"
        case .firstTwo: "Left two thirds"
        case .lastTwo: "Right two thirds"
        case .maximize: "Maximize"
        case .center: "Center"
        case .restore: "Restore"
        case .previous: "Previous display"
        case .next: "Next display"
        }
    }

    public func cycled(after last: Tile?) -> Tile {
        switch (self, last) {
        case (.left, .left): .firstTwo
        case (.left, .firstTwo): .firstThird
        case (.right, .right): .lastTwo
        case (.right, .lastTwo): .lastThird
        default: self
        }
    }

    /// A column or row boundary is rounded once, so adjacent tiles share the same gap.
    public func target(in area: CGRect, current: CGRect, gap: CGFloat) -> CGRect? {
        guard area.width > 1, area.height > 1 else { return nil }
        let g = min(max(0, gap.rounded()), floor(min(area.width, area.height) / 6))
        let box = area.insetBy(dx: g, dy: g)
        func part(_ col: Int, _ cols: Int, _ row: Int = 0, _ rows: Int = 1, span: Int = 1) -> CGRect {
            func x(_ i: Int) -> CGFloat { box.minX + ((box.width + g) * CGFloat(i) / CGFloat(cols)).rounded() }
            func y(_ i: Int) -> CGFloat { box.minY + ((box.height + g) * CGFloat(i) / CGFloat(rows)).rounded() }
            return CGRect(x: x(col), y: y(row), width: x(col+span) - x(col) - g, height: y(row+1) - y(row) - g)
        }
        switch self {
        case .left: return part(0, 2)
        case .right: return part(1, 2)
        case .top: return part(0, 1, 0, 2)
        case .bottom: return part(0, 1, 1, 2)
        case .topLeft: return part(0, 2, 0, 2)
        case .topRight: return part(1, 2, 0, 2)
        case .bottomLeft: return part(0, 2, 1, 2)
        case .bottomRight: return part(1, 2, 1, 2)
        case .firstThird: return part(0, 3)
        case .middleThird: return part(1, 3)
        case .lastThird: return part(2, 3)
        case .firstTwo: return part(0, 3, span: 2)
        case .lastTwo: return part(1, 3, span: 2)
        case .maximize: return box
        case .center:
            let w = min(current.width, box.width), h = min(current.height, box.height)
            return CGRect(x: floor(box.midX-w/2), y: floor(box.midY-h/2), width: w, height: h)
        case .previous, .next, .restore: return nil
        }
    }

    public static func edge(at point: CGPoint, screen: CGRect) -> Tile? {
        guard screen.contains(point) else { return nil }
        let x = point.x - screen.minX, y = point.y - screen.minY
        let dx = min(x, screen.width - x), dy = min(y, screen.height - y)
        guard min(dx, dy) <= 16 else { return nil }
        if dx <= 64 && dy <= 64 {
            if y < screen.height/2 { return x < screen.width/2 ? .topLeft : .topRight }
            return x < screen.width/2 ? .bottomLeft : .bottomRight
        }
        if dx <= 16 { return x < screen.width/2 ? .left : .right }
        if y <= 16 { return .maximize }
        return x < screen.width/3 ? .firstThird : x < 2*screen.width/3 ? .middleThird : .lastThird
    }
}

public struct Display: Equatable, Sendable {
    public let bounds: CGRect
    public let work: CGRect
    public init(bounds: CGRect, work: CGRect) { self.bounds = bounds; self.work = work }

    public static func flip(_ rect: CGRect, height: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func containing(_ window: CGRect, in screens: [Display]) -> Display? {
        func area(_ s: Display) -> CGFloat {
            let r = window.intersection(s.bounds)
            return r.isNull ? 0 : r.width * r.height
        }
        return screens.max { area($0) < area($1) }.flatMap { area($0) > 0 ? $0 : nil }
    }

    public func neighbor(in screens: [Display], forward: Bool) -> Display? {
        guard screens.count > 1, let i = screens.firstIndex(of: self) else { return nil }
        let step = forward ? 1 : screens.count - 1
        return screens[(i + step) % screens.count]
    }

    public func moved(_ frame: CGRect, to other: Display) -> CGRect {
        let r = other.work
        let width = min(frame.width, r.width), height = min(frame.height, r.height)
        func offset(_ p: CGFloat, _ room: CGFloat, _ available: CGFloat) -> CGFloat {
            let fraction = room > 0 ? max(0, min(1, p / room)) : 0.5
            return floor(available * fraction)
        }
        return CGRect(x: r.minX + offset(frame.minX - work.minX, work.width-frame.width, r.width-width),
                      y: r.minY + offset(frame.minY - work.minY, work.height-frame.height, r.height-height),
                      width: width, height: height)
    }
}
