import AppKit

enum Placement {
    static func panel(_ size: CGSize, anchor: CGFloat, area: CGRect) -> CGRect {
        let bounds = area.insetBy(dx: 6, dy: 6)
        let x = max(bounds.minX, min(anchor - size.width / 2, bounds.maxX - size.width))
        return CGRect(x: floor(x), y: bounds.maxY - size.height, width: size.width, height: size.height)
    }
}
