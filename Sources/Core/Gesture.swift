import Foundation
import CoreGraphics

public struct DragIntent {
    public let original: CGRect
    private let start: CGPoint
    public init(original: CGRect, start: CGPoint) {
        self.original = original
        self.start = start
    }

    /// Ignore selection, scrolling, file drags and resize handles.
    public func movedWindow(_ frame: CGRect, pointer: CGPoint) -> Bool {
        let dx = frame.minX-original.minX, dy = frame.minY-original.minY
        return abs(original.width-frame.width) <= 1 && abs(original.height-frame.height) <= 1 &&
            hypot(dx, dy) >= 4 && hypot(pointer.x-start.x, pointer.y-start.y) >= 4
    }
}

extension DragIntent {
    /// Preserve the original grab. Only pull it inward when the restored width
    /// leaves too little room at the right edge.
    public func restoredGrip(in size: CGSize) -> CGPoint? {
        guard size.width > 0, size.height > 0, size.width < original.width,
              original.contains(start) else { return nil }
        let available = size.width - min(32, size.width / 2)
        let x = min(max(start.x - original.minX, min(1, size.width / 2)), available)
        let margin = min(1, size.height / 2)
        let y = min(max(start.y - original.minY, margin), size.height - margin)
        return CGPoint(x: x, y: y)
    }

    public func detachedFrame(moving: CGRect, size: CGSize, pointer: CGPoint? = nil) -> CGRect {
        var origin = moving.origin
        if let grip = restoredGrip(in: size) {
            // The AX frame can lag behind the pointer while a window is being dragged.
            if let pointer, pointer.x.isFinite, pointer.y.isFinite {
                origin.x = (pointer.x - grip.x).rounded()
                origin.y = (pointer.y - grip.y).rounded()
            } else {
                origin.x = (moving.minX + start.x - original.minX - grip.x).rounded()
            }
        }
        return CGRect(origin: origin, size: size)
    }
}

/// Track the route along one edge. A direct hit on the middle third differs
/// from sliding into it from an outer third of the same display.
public struct SnapPath: Sendable {
    public private(set) var tile: Tile?
    public private(set) var screen: Display?
    private var edge: Edge?
    private enum Edge: Sendable { case left, right, bottom }

    public init() {}

    public mutating func update(_ point: CGPoint, screens: [Display]) {
        let previous = self
        self = SnapPath()
        for display in screens {
            let bounds = display.bounds
            let x = point.x - bounds.minX, y = point.y - bounds.minY
            let w = bounds.width, h = bounds.height
            guard x >= 0, x <= w, y >= 0, y <= h else { continue }
            screen = display
            if min(x, w - x) < 25 && min(y, h - y) <= 25 {
                if y < h / 2 { tile = x < w / 2 ? .topLeft : .topRight }
                else { tile = x < w / 2 ? .bottomLeft : .bottomRight }
                return
            }
            if min(x, w - x) < 5 {
                if y <= 150 { tile = .top }
                else if h - y <= 150 { tile = .bottom }
                else if h > w {
                    edge = x < w / 2 ? .left : .right
                    tile = third(at: y, length: h, previous: previous)
                } else { tile = x < w / 2 ? .left : .right }
            } else if y < 5 {
                tile = .maximize
            } else if h - y < 5 {
                if h > w { tile = x < w / 2 ? .left : .right }
                else {
                    edge = .bottom
                    tile = third(at: x, length: w, previous: previous)
                }
            }
            if tile == nil { screen = nil }
            return
        }
    }

    private func third(at offset: CGFloat, length: CGFloat, previous: SnapPath) -> Tile {
        let width = floor(length / 3)
        if offset <= width { return .firstThird }
        if offset > length - width { return .lastThird }
        guard previous.screen == screen, previous.edge == edge else { return .middleThird }
        switch previous.tile {
        case .firstThird, .firstTwo: return .firstTwo
        case .lastThird, .lastTwo: return .lastTwo
        default: return .middleThird
        }
    }
}
