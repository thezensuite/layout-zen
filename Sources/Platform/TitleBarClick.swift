import AppKit
import ZenCompatibility

enum TitleBarClick {
    // Read only. A passive monitor must never compete with Fill, Zoom or Minimize.
    static var systemActionDisabled: Bool {
        UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") == "None"
    }

    static func accepts(count: Int, flags: NSEvent.ModifierFlags, dragged: Bool,
                        systemActionDisabled: @autoclosure () -> Bool) -> Bool {
        count == 2 && !dragged && systemActionDisabled() &&
            flags.intersection([.control, .option, .command, .shift, .function]).isEmpty
    }

    /// Use the traffic-light row as a bound, never the top of an arbitrary document.
    static func contains(_ point: CGPoint, window: CGRect, close: CGRect?, role: String,
                         isTitle: Bool) -> Bool {
        guard window.contains(point), let close, close.width > 0, close.height > 0,
              window.contains(close), close.midY - window.minY <= 36,
              !close.contains(point), point.y - window.minY < 2 * (close.midY - window.minY)
        else { return false }
        switch role {
        case kAXWindowRole, kAXToolbarRole: return true
        case kAXStaticTextRole: return isTitle
        default: return false
        }
    }
}

extension WindowRef {
    func isTitleBar(at point: CGPoint) -> Bool {
        guard let (owner, hit) = Self.hit(at: point), self == owner,
              let role = ZenAX.attribute(hit, kAXRoleAttribute) as? String,
              let bounds = try? frame(), let close = ZenAX.element(window, kAXCloseButtonAttribute)
        else { return false }
        ZenAX.setTimeout(0.1, on: close)
        let title = role == kAXStaticTextRole ? ZenAX.element(window, kAXTitleUIElementAttribute) : nil
        return TitleBarClick.contains(point, window: bounds, close: ZenAX.frame(close), role: role,
                                      isTitle: title.map { CFEqual($0, hit) } ?? false)
    }
}
