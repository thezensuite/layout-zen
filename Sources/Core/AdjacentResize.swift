import CoreGraphics
import Foundation

/// Neighbor discovery uses the original borders. The released frame can already
/// cover the whole shared edge, so testing adjacency against it would miss growth.
public struct AdjacentResize: Sendable {
    private let original: CGRect
    private let work: CGRect
    private let gap: CGFloat
    private let edges: [Edge]

    private enum Edge: CaseIterable {
        case left, right, top, bottom

        var horizontal: Bool { self == .left || self == .right }
        var leading: Bool { self == .left || self == .top }
        var opposite: Edge {
            switch self {
            case .left: .right
            case .right: .left
            case .top: .bottom
            case .bottom: .top
            }
        }

        func position(_ frame: CGRect) -> CGFloat {
            switch self {
            case .left: frame.minX
            case .right: frame.maxX
            case .top: frame.minY
            case .bottom: frame.maxY
            }
        }

        func coordinate(_ pointer: CGPoint) -> CGFloat { horizontal ? pointer.x : pointer.y }

        func extent(_ frame: CGRect) -> CGFloat { horizontal ? frame.width : frame.height }

        func span(_ frame: CGRect) -> ClosedRange<CGFloat> {
            horizontal ? frame.minY...frame.maxY : frame.minX...frame.maxX
        }

        func moving(_ frame: CGRect, by delta: CGFloat) -> CGRect {
            var result = frame
            if horizontal {
                if leading { result.origin.x += delta }
                result.size.width += leading ? -delta : delta
            } else {
                if leading { result.origin.y += delta }
                result.size.height += leading ? -delta : delta
            }
            return result
        }
    }

    private let result: CGRect

    public static func onBorder(_ point: CGPoint, of frame: CGRect) -> Bool {
        frame.insetBy(dx: -8, dy: -8).contains(point) && !frame.insetBy(dx: 8, dy: 8).contains(point)
    }

    public init?(original: CGRect, result: CGRect, work: CGRect, gap: CGFloat,
                 drag: (start: CGPoint, end: CGPoint)? = nil) {
        guard work.isUsable, original.isUsable, result.isUsable, gap.isFinite,
              work.insetBy(dx: -3, dy: -3).contains(original),
              work.insetBy(dx: -3, dy: -3).contains(result),
              original.intersects(result) else { return nil }
        let edges = Edge.allCases.filter { edge in
            let delta = edge.position(result) - edge.position(original)
            guard abs(delta) > 1, abs(edge.extent(original) - edge.extent(result)) > 1 else { return false }
            guard let drag else { return true }
            let travel = edge.coordinate(drag.end) - edge.coordinate(drag.start)
            return Self.onBorder(drag.start, of: original) &&
                abs(edge.coordinate(drag.start) - edge.position(original)) <= 8 &&
                abs(travel) >= 2 && delta * travel > 0
        }
        guard !edges.isEmpty else { return nil }
        self.original = original
        self.result = result
        self.work = work
        self.gap = max(0, gap.rounded())
        self.edges = edges
    }

    /// Input is ordered front to back, excluding the resized window. Preserve
    /// the actual seam and the neighbor's far edge, even for manually placed pairs.
    public func targets(_ neighbors: [CGRect]) -> [Int: CGRect] {
        var updates = [Int: CGRect]()
        var covers = [CGRect]()
        for (index, frame) in neighbors.enumerated() where frame.isUsable {
            defer { covers.append(frame) }
            guard work.insetBy(dx: -3, dy: -3).contains(frame) else { continue }
            let touching = edges.filter { edge in
                let distance = (edge.opposite.position(frame) - edge.position(original)) * (edge.leading ? -1 : 1)
                return abs(distance) <= 2 || abs(distance - gap) <= 2
            }
            var next = frame
            var shared = [Edge]()
            for edge in touching {
                let a = edge.span(original), b = edge.span(frame)
                let overlap = min(a.upperBound, b.upperBound) - max(a.lowerBound, b.lowerBound)
                // A diagonal cell participates only when both edges of a corner move.
                let corner = touching.contains { $0.horizontal != edge.horizontal }
                guard overlap > 2 || corner else { continue }
                let line = edge.opposite.position(frame) + (edge.leading ? -4 : 0)
                let start = overlap > 2 ? max(a.lowerBound, b.lowerBound) : b.lowerBound
                let length = overlap > 2 ? overlap : b.upperBound - b.lowerBound
                let seam = edge.horizontal ? CGRect(x: line, y: start, width: 4, height: length)
                                           : CGRect(x: start, y: line, width: length, height: 4)
                guard HelperLayout.exposed(seam, behind: covers) else { continue }
                next = edge.opposite.moving(next, by: edge.position(result) - edge.position(original))
                shared.append(edge)
            }
            // At a four-way junction, the two side neighbors also share an
            // endpoint with the grabbed corner. Keep those endpoints aligned.
            for edge in edges where shared.contains(where: { $0.horizontal != edge.horizontal }) &&
                abs(edge.position(frame) - edge.position(original)) <= 2 {
                next = edge.moving(next, by: edge.position(result) - edge.position(original))
            }
            if next != frame, next.isUsable, work.insetBy(dx: -3, dy: -3).contains(next) {
                updates[index] = next
            }
        }
        // A long window can face two shorter windows. When the user resizes
        // either short window, the other one shares the same uninterrupted seam.
        if edges.count == 1, let edge = edges.first {
            let a = edge.span(original)
            let spans = updates.keys.map { edge.span(neighbors[$0]) }
            for (index, frame) in neighbors.enumerated() where updates[index] == nil && frame.isUsable {
                let b = edge.span(frame)
                let separation = max(a.lowerBound - b.upperBound, b.lowerBound - a.upperBound)
                guard abs(edge.position(frame) - edge.position(original)) <= 2,
                      abs(separation) <= 2 || abs(separation - gap) <= 2,
                      spans.contains(where: { $0.lowerBound <= b.lowerBound && $0.upperBound >= b.upperBound }),
                      HelperLayout.exposed(frame, behind: Array(neighbors.prefix(index))) else { continue }
                let next = edge.moving(frame, by: edge.position(result) - edge.position(original))
                if next.isUsable, work.insetBy(dx: -3, dy: -3).contains(next) { updates[index] = next }
            }
        }
        return updates
    }
}
