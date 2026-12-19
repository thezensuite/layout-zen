import CoreGraphics
import Foundation

public extension Tile {
    static let multipleWindows: [Tile] = [
        .leftAndRight, .topAndBottom, .leftAndQuarters, .rightAndQuarters,
        .cornerTiles, .thirdsTiles, .fourthsTiles, .sixthsTiles
    ]

    /// The first cell belongs to the focused window. Fill the others in reading order.
    func groupTargets(in work: CGRect, gap: CGFloat) -> [CGRect] {
        guard work.isUsable, gap.isFinite else { return [] }
        let g = min(max(0, gap.rounded()), floor(min(work.width, work.height) / 6))
        let portrait = work.height > work.width
        func parts(_ tiles: [Tile]) -> [CGRect] {
            tiles.compactMap { $0.target(in: work, current: work, gap: g) }
        }
        func stripes(_ count: Int) -> [CGRect] {
            let span = (portrait ? work.height : work.width) - g
            func cut(_ i: Int) -> CGFloat { (span * CGFloat(i) / CGFloat(count)).rounded() }
            return (0..<count).map { i in
                let offset = cut(i) + g, length = cut(i + 1) - offset
                if portrait {
                    return CGRect(x: work.minX + g, y: work.minY + offset, width: work.width - 2*g, height: length)
                }
                return CGRect(x: work.minX + offset, y: work.minY + g, width: length, height: work.height - 2*g)
            }
        }
        let cells: [CGRect]
        switch self {
        case .leftAndRight: cells = parts([.left, .right])
        case .topAndBottom: cells = parts([.top, .bottom])
        case .leftAndQuarters: cells = parts([.left, .topRight, .bottomRight])
        case .rightAndQuarters: cells = parts([.right, .topLeft, .bottomLeft])
        case .cornerTiles: cells = parts([.topLeft, .topRight, .bottomLeft, .bottomRight])
        case .thirdsTiles: cells = parts([.firstThird, .middleThird, .lastThird])
        case .fourthsTiles: cells = stripes(4)
        case .sixthsTiles:
            let thirds = parts([.firstThird, .middleThird, .lastThird])
            if portrait {
                let columns = parts([.left, .right])
                cells = thirds.flatMap { row in columns.map { row.intersection($0) } }
            } else {
                cells = parts([.top, .bottom]).flatMap { row in thirds.map { row.intersection($0) } }
            }
        default: return []
        }
        return cells.allSatisfy { $0.isUsable && work.contains($0) } ? cells : []
    }
}

/// Independent opt-ins. Edge resizing also works when drag-to-snap is off.
public struct AdjacentOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let dragging = Self(rawValue: 1)
    public static let resizing = Self(rawValue: 2)
    public static let cycling = Self(rawValue: 4)

    public func follows(_ action: Tile, previous: Arrangement?, current: CGRect) -> Bool {
        if action == .smaller || action == .larger { return contains(.resizing) }
        guard contains(.cycling), let previous, previous.result == current,
              previous.command?.action == action else { return false }
        switch action {
        case .left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight: return true
        default: return false
        }
    }
}
