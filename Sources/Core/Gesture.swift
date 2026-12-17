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
