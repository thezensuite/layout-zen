import AppKit
import LayoutZenCore
import ZenCompatibility

/// macOS can replace a successful edge drop with a margin-inset tile after
/// the first AX read. A shortcut on that native tile can also leave a clipped size.
struct SnapSettlement: Sendable {
    let target: CGRect
    private let drop: Bool
    private let native: CGRect
    private let work: CGRect
    private let beganInset: Bool

    var delay: TimeInterval { drop ? 0.52 : 0.27 }
    static let stepDelay: TimeInterval = 0.28

    init?(command: LayoutCommand, display: Display, target: CGRect, before: CGRect,
          drop: Bool, os: ZenOSVersion = .current) {
        guard os.major >= 15, command.split == .half,
              [Tile.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight].contains(command.tile),
              let native = command.tile.target(in: display.work, current: before, gap: 0) else { return nil }
        self.target = target
        self.drop = drop
        self.native = native
        work = display.work
        beganInset = Self.isInset(before, in: native, work: display.work)
        guard drop || (beganInset && before != target) else { return nil }
    }

    private static func isInset(_ frame: CGRect, in cell: CGRect, work: CGRect) -> Bool {
        // The exterior edges have a full margin. Interior edges share a margin.
        // Allow one edge to have already moved to its requested position.
        let x = cell.width == work.width ? 2.0 : 1.5
        let y = cell.height == work.height ? 2.0 : 1.5
        let horizontal = (cell.width - frame.width) / x
        let vertical = (cell.height - frame.height) / y
        guard (4...20).contains(horizontal), abs(horizontal - vertical) <= 2 else { return false }
        return cell.insetBy(dx: -1, dy: -1).contains(frame)
    }

    enum Step: Equatable {
        case finished
        case leaveAlone
        case adjust(CGRect)
    }

    func step(frame: CGRect, attempt: Int) -> Step {
        guard frame.isUsable else { return .leaveAlone }
        if frame == target { return .finished }
        // Do not fight user moves or application minimum sizes. Only follow up
        // on a native margin, or a partial transition we already started.
        guard beganInset || attempt > 0 || Self.isInset(frame, in: native, work: work),
              native.insetBy(dx: -2, dy: -2).contains(frame),
              frame.width >= min(native.width - 40, target.width) - 2,
              frame.height >= min(native.height - 40, target.height) - 2,
              attempt < 3 else { return .leaveAlone }

        // AX reports the final position before the visible animation ends.
        // Growing immediately can clip the bottom or right against the old origin.
        if frame.width > target.width || frame.height > target.height {
            return .adjust(CGRect(origin: frame.origin, size: CGSize(width: min(frame.width, target.width),
                                                                    height: min(frame.height, target.height))))
        }
        if frame.origin != target.origin {
            return .adjust(CGRect(origin: target.origin, size: frame.size))
        }
        return .adjust(target)
    }
}

extension WindowRef {
    /// A single move or resize. Never issue both writes during the same animation.
    func adjust(_ next: CGRect, current: CGRect, whileActive: () -> Bool) throws {
        let moving = current.origin != next.origin
        let key = (moving ? kAXPositionAttribute : kAXSizeAttribute) as CFString
        var origin = next.origin, size = next.size
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(window, key, &settable) == .success, settable.boolValue,
              let value = moving ? AXValueCreate(.cgPoint, &origin) : AXValueCreate(.cgSize, &size)
        else { throw WindowIssue.fixed }
        try validate()
        guard try frame() == current, whileActive() else { throw WindowIssue.focus }
        guard AXUIElementSetAttributeValue(window, key, value) == .success else { throw WindowIssue.unavailable }
    }
}
