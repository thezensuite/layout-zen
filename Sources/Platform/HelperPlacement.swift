import AppKit
import LayoutZenCore
import ZenCompatibility

extension WindowRef {
    /// Restore only an explicitly chosen minimized window. Never substitute the app's
    /// current focused window if this particular document closes or cannot be raised.
    func focusForHelper(minimized: Bool, active: () -> Bool) throws {
        func check() throws {
            guard active() else { throw WindowIssue.focus }
            try Self.authorized()
        }
        func waitFor(_ ready: () -> Bool) throws {
            let deadline = ProcessInfo.processInfo.systemUptime + 1.2
            repeat {
                try check()
                if ready() { return }
                Thread.sleep(forTimeInterval: 0.025)
            } while ProcessInfo.processInfo.systemUptime < deadline
            throw WindowIssue.unavailable
        }
        try check()
        guard isHelperWindow(), ZenAX.attribute(window, "AXFullScreen") as? Bool != true,
              (ZenAX.attribute(window, kAXMinimizedAttribute) as? Bool == true) == minimized else {
            throw WindowIssue.fixed
        }
        if minimized {
            try check()
            let status = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            guard status == .success || status == .cannotComplete else { throw WindowIssue.unavailable }
            // The minimized flag can clear before the standard subrole returns.
            // Never raise, focus or move a window that is still a dialog.
            try waitFor {
                ZenAX.attribute(window, kAXMinimizedAttribute) as? Bool == false &&
                ZenAX.attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole &&
                ZenAX.attribute(window, "AXFullScreen") as? Bool != true
            }
        }
        try check()
        _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        try check()
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        if ZenAX.attribute(app, kAXFrontmostAttribute) as? Bool != true {
            try check()
            _ = AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        try waitFor { (try? validate()) != nil }
    }

    func helperTarget(_ target: CGRect, in area: CGRect, current: CGRect) throws -> CGRect {
        var resizable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &resizable) == .success
        else { throw WindowIssue.unavailable }
        return resizable.boolValue ? target : Self.aligned(current.size, in: target, area: area)
    }

    static func aligned(_ size: CGSize, in target: CGRect, area: CGRect) -> CGRect {
        func origin(_ edge: CGFloat, _ end: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            let delta = (edge - low) - (high - end)
            let position = abs(delta) <= 2 ? (edge + end - length) / 2 : delta < 0 ? edge : end - length
            return max(low, min(position.rounded(), high - length))
        }
        return CGRect(x: origin(target.minX, target.maxX, size.width, area.minX, area.maxX),
                      y: origin(target.minY, target.maxY, size.height, area.minY, area.maxY),
                      width: size.width, height: size.height)
    }
}
