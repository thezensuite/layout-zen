import Foundation
import CoreGraphics

/// Coordinates are global AX points. Walk unfilled regions in reading order.
/// Adapted from Rectangle's LayoutHelperLayout and LayoutHelperOccupancy (see NOTICE).
public struct HelperLayout: Sendable {
    public let display: Display
    public let cells: [CGRect]
    public let anchor: Int

    private enum Axis {
        case full, start, end, thirds(Int), center
        func spans(_ low: CGFloat, _ high: CGFloat, _ start: CGFloat, _ end: CGFloat,
                   gap: CGFloat) -> [ClosedRange<CGFloat>]? {
            let atStart = abs(start - low) <= 2, atEnd = abs(end - high) <= 2
            guard start >= low - 2, end <= high + 2 else { return nil }
            let before: Int, after: Int
            switch self {
            case .full: (before, after) = (0, 0)
            case .start: (before, after) = (0, 1)
            case .end: (before, after) = (1, 0)
            case .thirds(let i): (before, after) = (i, 2 - i)
            case .center: (before, after) = (1, 1)
            }
            guard (before == 0) == atStart, (after == 0) == atEnd else { return nil }
            func split(_ a: CGFloat, _ b: CGFloat, _ count: Int) -> [ClosedRange<CGFloat>]? {
                if count == 0 { return [] }
                guard b - a > CGFloat(count - 1) * gap + CGFloat(count) else { return nil }
                if count == 1 { return [a...b] }
                let length = floor((b - a - gap) / 2)
                return [a...(a + length), (a + length + gap)...b]
            }
            guard let leading = split(low, start - gap, before),
                  let trailing = split(end + gap, high, after) else { return nil }
            return leading + [start...end] + trailing
        }
    }

    public static func supports(_ tile: Tile) -> Bool {
        axes(tile, portrait: false) != nil
    }

    private static func axes(_ tile: Tile, portrait: Bool) -> (Axis, Axis)? {
        switch tile {
        case .left: return (.start, .full)
        case .right: return (.end, .full)
        case .top: return (.full, .start)
        case .bottom: return (.full, .end)
        case .topLeft: return (.start, .start)
        case .topRight: return (.end, .start)
        case .bottomLeft: return (.start, .end)
        case .bottomRight: return (.end, .end)
        case .firstThird, .middleThird, .lastThird, .firstTwo, .middleTwo, .lastTwo:
            let axis: Axis
            switch tile {
            case .firstThird: axis = .thirds(0)
            case .middleThird: axis = .thirds(1)
            case .lastThird: axis = .thirds(2)
            case .firstTwo: axis = .start
            case .middleTwo: axis = .center
            default: axis = .end
            }
            return portrait ? (.full, axis) : (axis, .full)
        default: return nil
        }
    }

    /// Use the actual split, including repeated commands and an app's minimum size.
    public init?(tile: Tile, achieved: CGRect, display: Display, gap: CGFloat) {
        let work = display.work
        guard work.isUsable, achieved.isUsable, gap.isFinite,
              let (horizontal, vertical) = Self.axes(tile, portrait: work.height > work.width) else { return nil }
        let g = min(max(0, gap.rounded()), floor(min(work.width, work.height) / 6))
        let area = work.insetBy(dx: g, dy: g)
        guard let xs = horizontal.spans(area.minX, area.maxX, achieved.minX, achieved.maxX, gap: g),
              let ys = vertical.spans(area.minY, area.maxY, achieved.minY, achieved.maxY, gap: g) else { return nil }
        let targets = ys.flatMap { y in xs.map { x in
            CGRect(x: x.lowerBound, y: y.lowerBound, width: x.upperBound - x.lowerBound,
                   height: y.upperBound - y.lowerBound)
        }}
        guard let index = targets.firstIndex(where: { $0.near(achieved) }) else { return nil }
        self.display = display
        cells = targets
        anchor = index
    }

    /// A right half, for example, fills two slots beside a left quarter.
    public func occupied(by frame: CGRect) -> Set<Int> {
        let covered = cells.indices.filter { frame.contains(CGPoint(x: cells[$0].midX, y: cells[$0].midY)) }
        let union = covered.reduce(CGRect.null) { $0.union(cells[$1]) }
        return union.near(frame) ? Set(covered) : []
    }

    /// A floating, unaligned window can cover a snapped window without filling its slot.
    public static func exposed(_ frame: CGRect, behind covering: [CGRect]) -> Bool {
        var exposed = [frame.insetBy(dx: min(3, frame.width / 4), dy: min(3, frame.height / 4))]
        for cover in covering {
            exposed = exposed.flatMap { piece -> [CGRect] in
                let cut = piece.intersection(cover)
                guard !cut.isEmpty else { return [piece] }
                return [CGRect(x: piece.minX, y: piece.minY, width: piece.width, height: cut.minY - piece.minY),
                        CGRect(x: piece.minX, y: cut.maxY, width: piece.width, height: piece.maxY - cut.maxY),
                        CGRect(x: piece.minX, y: cut.minY, width: cut.minX - piece.minX, height: cut.height),
                        CGRect(x: cut.maxX, y: cut.minY, width: piece.maxX - cut.maxX, height: cut.height)]
                    .filter { !$0.isEmpty }
            }
            if exposed.isEmpty { return false }
        }
        return true
    }
}

public extension CGRect {
    var isUsable: Bool {
        !isEmpty && !isInfinite && minX.isFinite && minY.isFinite &&
            maxX.isFinite && maxY.isFinite && size.width > 0 && size.height > 0
    }

    func near(_ frame: CGRect) -> Bool {
        isUsable && frame.isUsable && abs(minX - frame.minX) <= 3 && abs(minY - frame.minY) <= 3 &&
            abs(maxX - frame.maxX) <= 3 && abs(maxY - frame.maxY) <= 3
    }
}
