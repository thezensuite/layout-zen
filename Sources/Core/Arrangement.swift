import Foundation

/// A placement belongs to one window. Only carry the original bounds forward
/// while the app, rather than the user, made the last change to the window.
public struct Arrangement {
    public let original: CGRect
    public let result: CGRect
    let action: Tile
    let timestamp: TimeInterval

    public init(original: CGRect, result: CGRect, action: Tile, timestamp: TimeInterval) {
        self.original = original
        self.result = result
        self.action = action
        self.timestamp = timestamp
    }

    public func baseline(before frame: CGRect) -> CGRect {
        result == frame ? original : frame
    }

    public func repeatKey(_ key: Tile, frame: CGRect, now: TimeInterval) -> Tile {
        guard frame == result, now >= timestamp, now - timestamp < 1.5 else { return key }
        return key.cycled(after: action)
    }

    public func restored(on screens: [Display], fallback: Display) -> CGRect {
        guard let screen = Display.containing(original, in: screens) else {
            return Tile.center.target(in: fallback.work, current: original, gap: 0) ?? fallback.work
        }
        let area = screen.work
        let width = min(original.width, area.width), height = min(original.height, area.height)
        return CGRect(x: max(area.minX, min(original.minX, area.maxX - width)),
                      y: max(area.minY, min(original.minY, area.maxY - height)),
                      width: width, height: height)
    }
}
