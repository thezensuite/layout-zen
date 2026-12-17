import AppKit
import LayoutZenCore
import ZenCompatibility

extension Display {
    @MainActor static var connected: [Display] {
        let screens = NSScreen.screens
        guard let height = screens.first?.frame.maxY else { return [] }
        return screens.map { Display(bounds: flip($0.frame, height: height),
                                     work: flip($0.visibleFrame, height: height)) }
            .sorted { ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY) }
    }
}

enum WindowIssue: String, Error {
    case permission = "Enable Accessibility in System settings."
    case focus = "Select a window and try again."
    case fixed = "This window cannot be arranged."
    case unavailable = "The window did not respond."
    case constrained = "This app limits its window size."
    case missing = "No saved position for this window."
    case single = "Connect another display first."
}

/// All Accessibility calls run on a single background queue. Never wait on another app from the UI thread.
struct WindowRef: ArrangedWindow {
    let app: AXUIElement
    let window: AXUIElement

    static func authorized(permissions: ZenPermissions = .live, os: ZenOSVersion = .current) throws {
        guard ZenCapability.evaluate(on: os, requiresAccessibility: true,
                                     trusted: permissions.isTrusted) == .available else { throw WindowIssue.permission }
    }

    static func focused(pid: pid_t) throws -> WindowRef {
        try authorized()
        guard pid > 0, pid != getpid() else { throw WindowIssue.focus }
        let app = AXUIElementCreateApplication(pid)
        ZenAX.setTimeout(0.15, on: app)
        guard let window = ZenAX.element(app, kAXFocusedWindowAttribute) else { throw WindowIssue.focus }
        ZenAX.setTimeout(0.15, on: window)
        return WindowRef(app: app, window: window)
    }

    static func under(_ point: CGPoint) -> WindowRef? {
        guard ZenPermissions.live.isTrusted else { return nil }
        let system = AXUIElementCreateSystemWide()
        ZenAX.setTimeout(0.12, on: system)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return nil }
        ZenAX.setTimeout(0.12, on: hit)
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid != getpid(),
              let window = ZenAX.element(hit, kAXWindowAttribute) ??
                (ZenAX.attribute(hit, kAXRoleAttribute) as? String == kAXWindowRole ? hit : nil) else { return nil }
        let app = AXUIElementCreateApplication(pid)
        ZenAX.setTimeout(0.15, on: app)
        ZenAX.setTimeout(0.15, on: window)
        return WindowRef(app: app, window: window)
    }

    func validate() throws {
        try Self.authorized()
        guard ZenAX.attribute(app, kAXFrontmostAttribute) as? Bool == true,
              let live = ZenAX.element(app, kAXFocusedWindowAttribute),
              CFEqual(live, window) else { throw WindowIssue.focus }
        guard ZenAX.attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              ZenAX.attribute(window, "AXFullScreen") as? Bool != true,
              ZenAX.attribute(window, kAXMinimizedAttribute) as? Bool != true else { throw WindowIssue.fixed }
    }

    func frame() throws -> CGRect {
        guard let r = ZenAX.frame(window), !r.isEmpty, !r.isInfinite, r.minX.isFinite, r.minY.isFinite
        else { throw WindowIssue.unavailable }
        return r
    }

    func apply(_ target: CGRect, current: CGRect) throws -> CGRect {
        let move = kAXPositionAttribute as CFString, resize = kAXSizeAttribute as CFString
        func supports(_ key: CFString) -> Bool {
            var value: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(window, key, &value) == .success && value.boolValue
        }
        var point = target.origin, size = target.size
        let changingSize = current.size != size
        guard supports(move), !changingSize || supports(resize),
              let pos = AXValueCreate(.cgPoint, &point), let extent = AXValueCreate(.cgSize, &size)
        else { throw WindowIssue.fixed }
        func write(_ key: CFString, _ value: AXValue) throws {
            try validate()
            guard AXUIElementSetAttributeValue(window, key, value) == .success else { throw WindowIssue.unavailable }
        }
        // Shrink before moving to avoid clipping on the destination screen.
        if changingSize && (size.width < current.width || size.height < current.height) {
            try write(resize, extent)
        }
        try write(move, pos)
        if changingSize {
            try write(resize, extent)
            if try frame().origin != point { try write(move, pos) }
        }
        return try frame()
    }
}

protocol ArrangedWindow: Equatable {
    func validate() throws
    func frame() throws -> CGRect
    func apply(_ target: CGRect, current: CGRect) throws -> CGRect
}

final class WindowEngine {
    private var placements = Placements<WindowRef>()
    private var drag: (WindowRef, DragIntent)?
    private var moved = false
    private var probing = false
    private var busy = false
    private let worker = DispatchQueue(label: "Window arrangement", qos: .userInitiated)

    @MainActor func startDrag(_ point: CGPoint) {
        guard !busy else { return }
        worker.async {
            self.drag = nil
            self.moved = false
            if let w = WindowRef.under(point), let frame = try? w.frame(), frame.contains(point) {
                self.drag = (w, DragIntent(original: frame, start: point))
            }
        }
    }

    @MainActor func checkDrag(_ point: CGPoint, completion: @escaping @MainActor (Bool) -> Void) {
        guard !probing && !busy else { return }
        probing = true
        worker.async {
            if let (w, intent) = self.drag, !self.moved, let r = try? w.frame() {
                self.moved = intent.movedWindow(r, pointer: point)
            }
            let result = self.moved
            DispatchQueue.main.async { self.probing = false; completion(result) }
        }
    }

    @MainActor func clearDrag() { worker.async { self.drag = nil; self.moved = false } }

    @MainActor func perform(_ action: Tile, gap: CGFloat, cycle: Bool, drop: (Display, CGPoint)? = nil,
                            completion: @escaping @MainActor (WindowIssue?) -> Void) {
        guard !busy else { return }
        busy = true
        let screens = Display.connected
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        worker.async {
            let issueResult: WindowIssue?
            do {
                let window: WindowRef
                var original: CGRect?
                if let (_, pointer) = drop {
                    guard let (ref, intent) = self.drag, try self.moved || intent.movedWindow(ref.frame(), pointer: pointer)
                    else { DispatchQueue.main.async { self.busy = false }; return }
                    window = ref
                    original = intent.original
                } else {
                    window = try WindowRef.focused(pid: pid)
                }
                issueResult = try self.placements.arrange(action, window: window, screens: screens, destination: drop?.0,
                                         original: original, gap: gap, cycle: cycle)
            } catch let issue as WindowIssue { issueResult = issue }
              catch { issueResult = .unavailable }
            DispatchQueue.main.async { self.busy = false; completion(issueResult) }
        }
    }

    @MainActor func stop() async {
        await withCheckedContinuation { continuation in
            worker.async {
                self.placements = Placements()
                self.drag = nil
                continuation.resume()
            }
        }
    }
}

/// Keep successful placements separate for each window, even within the same app.
struct Placements<Window: ArrangedWindow> {
    private var history: [(window: Window, placement: Arrangement)] = []

    mutating func arrange(_ action: Tile, window: Window, screens: [Display], destination: Display? = nil,
                          original: CGRect? = nil, gap: CGFloat, cycle: Bool) throws -> WindowIssue? {
        try window.validate()
        let frame = try window.frame()
        let previous = history.last { $0.window == window }?.placement
        guard let screen = destination ?? Display.containing(frame, in: screens) else { throw WindowIssue.focus }
        var tile = action
        let now = ProcessInfo.processInfo.systemUptime
        if cycle, destination == nil, let previous {
            tile = previous.repeatKey(action, frame: frame, now: now)
        }
        let target: CGRect
        switch tile {
        case .restore:
            guard let previous else { throw WindowIssue.missing }
            target = previous.restored(on: screens, fallback: screen)
        case .next, .previous:
            guard let other = screen.neighbor(in: screens, forward: tile == .next) else { throw WindowIssue.single }
            target = screen.moved(frame, to: other)
        default:
            guard let r = tile.target(in: screen.work, current: frame, gap: gap) else { throw WindowIssue.fixed }
            target = r
        }
        let before = original ?? frame
        let saved = previous?.baseline(before: before) ?? before
        let final = try window.apply(target, current: frame)
        let exact = abs(final.width-target.width) <= 2 && abs(final.height-target.height) <= 2 &&
            abs(final.minX-target.minX) <= 2 && abs(final.minY-target.minY) <= 2
        history.removeAll { $0.window == window }
        if tile != .restore || !exact {
            if history.count >= 80 { history.removeFirst() }
            let placement = Arrangement(original: tile == .restore ? target : saved,
                                        result: final, action: tile, timestamp: now)
            history.append((window, placement))
        }
        return exact ? nil : .constrained
    }
}
