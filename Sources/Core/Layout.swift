import Foundation
import CoreGraphics

/// Global Accessibility coordinates, with y increasing down from the main screen's top edge.
public enum Tile: String, CaseIterable, Codable, Sendable {
    case left, right, top, bottom
    case topLeft, topRight, bottomLeft, bottomRight
    case firstThird, middleThird, lastThird, firstTwo, middleTwo, lastTwo
    case leftAndRight, topAndBottom, leftAndQuarters, rightAndQuarters
    case cornerTiles, thirdsTiles, fourthsTiles, sixthsTiles
    case maximize, maximizeHeight, larger, smaller, center, restore, previous, next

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
        case .firstThird: "First third"
        case .middleThird: "Middle third"
        case .lastThird: "Last third"
        case .firstTwo: "First two thirds"
        case .middleTwo: "Center two thirds"
        case .lastTwo: "Last two thirds"
        case .leftAndRight: "Left & Right"
        case .topAndBottom: "Top & Bottom"
        case .leftAndQuarters: "Left & Quarters"
        case .rightAndQuarters: "Right & Quarters"
        case .cornerTiles: "Corner Tiles"
        case .thirdsTiles: "Thirds Tiles"
        case .fourthsTiles: "Fourths Tiles"
        case .sixthsTiles: "Sixths Tiles"
        case .maximize: "Maximize"
        case .maximizeHeight: "Maximize height"
        case .larger: "Larger"
        case .smaller: "Smaller"
        case .center: "Center"
        case .restore: "Restore"
        case .previous: "Previous display"
        case .next: "Next display"
        }
    }

    /// Shortcuts, snap previews and drops share the same work-area and gap calculations.
    public func target(in area: CGRect, current: CGRect, gap: CGFloat, split: Split = .half) -> CGRect? {
        guard area.width > 1, area.height > 1 else { return nil }
        let g = min(max(0, gap.rounded()), floor(min(area.width, area.height) / 6))
        let box = area.insetBy(dx: g, dy: g)
        let portrait = area.height > area.width
        func span(_ side: Split, trailing: Bool, vertical: Bool) -> (CGFloat, CGFloat) {
            let length = vertical ? box.height : box.width
            let total = length + g
            let cut: CGFloat
            switch side {
            case .half: cut = (total / 2).rounded()
            case .twoThirds: cut = trailing ? floor(total / 3) : total - floor(total / 3)
            case .third: cut = trailing ? total - floor(total / 3) : floor(total / 3)
            }
            return trailing ? (cut, length - cut) : (0, cut - g)
        }
        func portion(_ side: Split, trailing: Bool, vertical: Bool = false) -> CGRect {
            let (start, extent) = span(side, trailing: trailing, vertical: vertical)
            if vertical {
                return CGRect(x: box.minX, y: box.minY + start, width: box.width, height: extent)
            }
            return CGRect(x: box.minX + start, y: box.minY, width: extent, height: box.height)
        }
        switch self {
        case .left, .right:
            return portion(split, trailing: self == .right)
        case .top, .bottom:
            return portion(split, trailing: self == .bottom, vertical: true)
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            let column = portion(split, trailing: self == .topRight || self == .bottomRight)
            let row = portion(.half, trailing: self == .bottomLeft || self == .bottomRight, vertical: true)
            return column.intersection(row)
        case .firstThird, .lastThird, .firstTwo, .lastTwo:
            return portion(self == .firstThird || self == .lastThird ? .third : .twoThirds,
                           trailing: self == .lastThird || self == .lastTwo, vertical: portrait)
        case .middleThird, .middleTwo:
            let length = portrait ? box.height : box.width
            let inset = self == .middleThird ? floor((length + g) / 3) : floor((length - 2 * floor(length / 3)) / 2)
            let extent = self == .middleThird ? length - 2 * inset : 2 * floor(length / 3)
            if portrait {
                return CGRect(x: box.minX, y: box.minY + inset, width: box.width, height: extent)
            }
            return CGRect(x: box.minX + inset, y: box.minY, width: extent, height: box.height)
        case .maximize: return box
        case .maximizeHeight:
            let width = min(current.width, box.width)
            return CGRect(x: min(max(current.minX, box.minX), box.maxX - width),
                          y: box.minY, width: width, height: box.height)
        case .larger, .smaller:
            return resized(current, in: area, gap: g)
        case .center:
            let w = min(current.width, box.width), h = min(current.height, box.height)
            return CGRect(x: floor(box.midX-w/2), y: floor(box.midY-h/2), width: w, height: h)
        case .leftAndRight, .topAndBottom, .leftAndQuarters, .rightAndQuarters,
             .cornerTiles, .thirdsTiles, .fourthsTiles, .sixthsTiles,
             .previous, .next, .restore: return nil
        }
    }

    /// A floating window grows around its center. Preserve any edges already touching the work area.
    private func resized(_ frame: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        let delta: CGFloat = self == .larger ? 30 : -30
        let tolerance = gap > 0 ? gap : 5
        let releaseEdges = self == .smaller && abs(frame.minX - area.minX) <= tolerance &&
            abs(frame.minY - area.minY) <= tolerance && abs(frame.maxX - area.maxX) <= tolerance &&
            abs(frame.maxY - area.maxY) <= tolerance
        func resize(_ range: ClosedRange<CGFloat>, within bounds: ClosedRange<CGFloat>) -> (CGFloat, CGFloat) {
            let low = bounds.lowerBound + gap, high = bounds.upperBound - gap
            let leading = !releaseEdges && abs(range.lowerBound - bounds.lowerBound) <= tolerance
            let trailing = !releaseEdges && abs(range.upperBound - bounds.upperBound) <= tolerance
            if leading && trailing { return (low, high - low) }
            let size = min(high - low, range.upperBound - range.lowerBound + delta)
            let origin = leading ? low : trailing ? high - size : range.lowerBound - delta / 2
            return (min(max(origin, low), high - size), size)
        }
        let (x, w) = resize(frame.minX...frame.maxX, within: area.minX...area.maxX)
        let (y, h) = resize(frame.minY...frame.maxY, within: area.minY...area.maxY)
        if self == .smaller && (w < max(1, floor(area.width / 4)) || h < max(1, floor(area.height / 4))) {
            let box = area.insetBy(dx: gap, dy: gap)
            let width = min(frame.width, box.width), height = min(frame.height, box.height)
            return CGRect(x: min(max(box.minX, frame.minX), box.maxX - width),
                          y: min(max(box.minY, frame.minY), box.maxY - height),
                          width: width, height: height)
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

public enum Split: Sendable {
    case half, twoThirds, third

    var next: Split {
        switch self {
        case .half: .twoThirds
        case .twoThirds: .third
        case .third: .half
        }
    }
}
