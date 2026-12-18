import CoreGraphics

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

    /// Order rows from the top, then walk left to right within each row.
    public static func ordered(_ displays: [Display]) -> [Display] {
        var rows = [[Display]]()
        var bottom = -CGFloat.infinity
        for screen in displays.sorted(by: { $0.bounds.minY < $1.bounds.minY }) {
            if screen.bounds.minY >= bottom {
                rows.append([])
                bottom = screen.bounds.maxY
            }
            rows[rows.count - 1].append(screen)
            bottom = max(bottom, screen.bounds.maxY)
        }
        return rows.flatMap { $0.sorted { ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY) } }
    }

    func neighbor(for side: Tile, in screens: [Display], wrap: Bool) -> Display? {
        if side == .left || side == .right {
            let forward = side == .right
            if !wrap && self == (forward ? screens.last : screens.first) { return nil }
            return neighbor(in: screens, forward: forward)
        }
        // Only displays that share part of the horizontal span can be above or below.
        let candidates = screens.compactMap { screen -> (Display, CGFloat, CGFloat)? in
            let other = screen.bounds
            let overlap = min(bounds.maxX, other.maxX) - max(bounds.minX, other.minX)
            guard overlap > 0, other.maxY <= bounds.minY || other.minY >= bounds.maxY else { return nil }
            let distance = side == .top ? bounds.minY - other.maxY : other.minY - bounds.maxY
            guard distance >= 0 || wrap else { return nil }
            return (screen, distance, overlap)
        }
        return candidates.min { a, b in
            (a.1 < 0 ? 1 : 0, a.1, -a.2) < (b.1 < 0 ? 1 : 0, b.1, -b.2)
        }?.0
    }

    public func moved(_ frame: CGRect, to other: Display, gap: CGFloat = 0) -> CGRect {
        let dest = other.work
        let tolerance = 4 + gap
        let edges = [frame.minX - work.minX, work.maxX - frame.maxX,
                     frame.minY - work.minY, work.maxY - frame.maxY]
        let rotated = (work.width - work.height) * (dest.width - dest.height) < 0
        let centerSpan = rotated && edges.filter { $0 <= tolerance }.count == 3
        func map(_ start: CGFloat, _ end: CGFloat, _ from: CGFloat, _ to: CGFloat) -> (CGFloat, CGFloat) {
            let length = min(to, from - start - end)
            if start <= tolerance && end <= tolerance {
                let left = max(0, start)
                let span = max(1, to - left - max(0, end))
                if centerSpan && span > length { return (floor((to - length) / 2), length) }
                return (left, span)
            }
            let room = to - length
            let origin: CGFloat
            if start <= tolerance { origin = start }
            else if end <= tolerance { origin = room - end }
            else { origin = ((from + start - end) * to / from - length) / 2 }
            return (min(room, max(0, origin.rounded())), length)
        }
        let (x, width) = map(edges[0], edges[1], work.width, dest.width)
        let (y, height) = map(edges[2], edges[3], work.height, dest.height)
        return CGRect(x: dest.minX + x, y: dest.minY + y, width: width, height: height)
    }
}
