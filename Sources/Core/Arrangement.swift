import Foundation

/// A placement belongs to one window. Only carry the original bounds forward
/// while the app, rather than the user, made the last change to the window.
public struct Arrangement {
    public let original: CGRect
    public let result: CGRect
    /// Group and helper placements restore normally but never start a shortcut cycle.
    public let command: LayoutCommand?

    public init(original: CGRect, result: CGRect, command: LayoutCommand?) {
        self.original = original
        self.result = result
        self.command = command
    }

    public func baseline(before frame: CGRect) -> CGRect {
        result == frame ? original : frame
    }

    public func restored(on screens: [Display], fallback: Display) -> CGRect {
        Self.fitting(original, on: screens, fallback: fallback)
    }

    public static func fitting(_ original: CGRect, on screens: [Display], fallback: Display) -> CGRect {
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
