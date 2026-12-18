import AppKit
import LayoutZenCore
import ZenCompatibility
import os

extension Display {
    @MainActor static var connected: [Display] {
        let screens = NSScreen.screens
        guard let height = screens.first?.frame.maxY else { return [] }
        return Display.ordered(screens.map {
            Display(bounds: flip($0.frame, height: height), work: flip($0.visibleFrame, height: height))
        })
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

/// Only the worker queue may access these AX references and placement histories.
private final class WindowState: @unchecked Sendable {
    var placements = Placements<WindowRef>()
    var drag: (window: WindowRef, intent: DragIntent, baseline: CGRect)?
    var moved = false

    func confirm(_ pointer: CGPoint) -> Bool {
        guard !moved, let drag, let frame = try? drag.window.frame() else { return moved }
        moved = drag.intent.movedWindow(frame, pointer: pointer)
        return moved
    }
}

@MainActor
final class WindowEngine {
    private let state = WindowState()
    private let worker = DispatchQueue(label: "Window arrangement", qos: .userInitiated)
    private var activeDrag: OSAllocatedUnfairLock<Bool>?
    private var probing = false
    private var pending = 0
    private let running = OSAllocatedUnfairLock(initialState: true)
    private let interaction = OSAllocatedUnfairLock(initialState: 0)

    func startDrag(_ point: CGPoint) {
        interaction.withLock { $0 += 1 }
        let active = OSAllocatedUnfairLock(initialState: true)
        activeDrag = active
        worker.async { [state] in
            state.drag = nil
            state.moved = false
            guard active.withLock({ $0 }), let w = WindowRef.under(point),
                  let frame = try? w.frame(), frame.contains(point) else { return }
            let baseline = state.placements.last(w)?.baseline(before: frame) ?? frame
            state.drag = (w, DragIntent(original: frame, start: point), baseline)
        }
    }

    func checkDrag(_ point: CGPoint, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard !probing, let active = activeDrag else { return }
        probing = true
        worker.async { [state] in
            let moved = active.withLock { $0 } && state.confirm(point)
            if moved, let drag = state.drag {
                try? state.placements.detach(drag.window, intent: drag.intent, whileActive: { active.withLock { $0 } })
            }
            DispatchQueue.main.async { self.probing = false; completion(moved) }
        }
    }

    func clearDrag() {
        activeDrag?.withLock { $0 = false }
        activeDrag = nil
        worker.async { [state] in state.drag = nil; state.moved = false }
    }

    func release(at point: CGPoint, path: SnapPath, gap: CGFloat,
                 completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        worker.async { [state, running] in
            guard let drag = state.drag, state.confirm(point), running.withLock({ $0 }) else { return }
            do {
                if let tile = path.tile, let screen = path.screen {
                    let issue = try state.placements.arrange(tile, window: drag.window, screens: [screen],
                        destination: screen, original: drag.baseline, gap: gap, mode: .stay)
                    DispatchQueue.main.async { completion(issue) }
                } else {
                    // A quick pull may have ended before the first probe finished.
                    try state.placements.detach(drag.window, intent: drag.intent, whileActive: { running.withLock { $0 } })
                }
            } catch {
                let issue = error as? WindowIssue ?? .unavailable
                DispatchQueue.main.async { completion(issue) }
            }
        }
    }

    func perform(_ action: Tile, gap: CGFloat, mode: RepeatMode,
                 completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        // Preserve fast repeated presses in order, but bound the backlog for unresponsive apps.
        guard pending < 8 else { return }
        pending += 1
        let token = interaction.withLock { $0 += 1; return $0 }
        let screens = Display.connected
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        worker.async { [state, running] in
            guard running.withLock({ $0 }) else { return }
            let result: WindowIssue?
            var delay: TimeInterval?
            do {
                let window = try WindowRef.focused(pid: pid)
                result = try state.placements.arrange(action, window: window, screens: screens, gap: gap, mode: mode)
                delay = state.placements.restoreDelay
            } catch { result = error as? WindowIssue ?? .unavailable }
            DispatchQueue.main.async { [delay] in
                self.pending -= 1
                if let delay {
                    self.verifyRestore(after: delay, token: token, screens: screens, completion: completion)
                } else { completion(result) }
            }
        }
    }

    // Never sleep on the AX queue or move a window after another user interaction.
    private func verifyRestore(after delay: TimeInterval, token: Int, screens: [Display],
                               completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        for (wait, retry) in [(delay, true), (delay + 0.2, false)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, self.interaction.withLock({ $0 == token }), screens == Display.connected else { return }
                self.worker.async { [state = self.state, interaction = self.interaction] in
                    let result: WindowIssue?
                    do {
                        result = try state.placements.verifyRestore(retry: retry) { interaction.withLock { $0 == token } }
                    } catch { result = error as? WindowIssue ?? .unavailable }
                    if !retry {
                        DispatchQueue.main.async {
                            if interaction.withLock({ $0 == token }) { completion(result) }
                        }
                    }
                }
            }
        }
    }

    func stop() async {
        interaction.withLock { $0 += 1 }
        running.withLock { $0 = false }
        clearDrag()
        await withCheckedContinuation { continuation in
            worker.async { [state] in
                state.placements = Placements()
                continuation.resume()
            }
        }
    }
}

private extension CGRect {
    func matches(_ target: CGRect) -> Bool {
        abs(width - target.width) <= 2 && abs(height - target.height) <= 2 &&
            abs(minX - target.minX) <= 2 && abs(minY - target.minY) <= 2
    }
}

/// Keep successful placements separate for each window, even within the same app.
struct Placements<Window: ArrangedWindow> {
    private struct TopDrop {
        let time: TimeInterval
        let screen: Display
        let maximized: CGRect
    }
    private var history: [(window: Window, placement: Arrangement, drop: TopDrop?)] = []
    private var restoring: (window: Window, target: CGRect, drop: TopDrop, delay: TimeInterval)?
    var restoreDelay: TimeInterval? { restoring?.delay }

    func last(_ window: Window) -> Arrangement? {
        history.last { $0.window == window }?.placement
    }

    mutating func detach(_ window: Window, intent: DragIntent, whileActive: () -> Bool) throws {
        guard let saved = last(window), saved.result == intent.original,
              saved.original.size != intent.original.size else { return }
        try window.validate()
        let frame = try window.frame()
        guard frame.size == intent.original.size, whileActive() else { return }
        let target = intent.detachedFrame(moving: frame, size: saved.original.size)
        _ = try window.apply(target, current: frame)
        history.removeAll { $0.window == window }
    }

    mutating func arrange(_ action: Tile, window: Window, screens: [Display], destination: Display? = nil,
                          original: CGRect? = nil, gap: CGFloat, mode: RepeatMode,
                          now: TimeInterval = ProcessInfo.processInfo.systemUptime) throws -> WindowIssue? {
        restoring = nil
        try window.validate()
        let frame = try window.frame()
        let entry = history.last { $0.window == window }
        let previous = entry?.placement
        guard var screen = destination ?? Display.containing(frame, in: screens) else { throw WindowIssue.focus }
        var command = LayoutCommand(action)
        if destination == nil, let previous, previous.result == frame {
            (command, screen) = previous.command.repeated(action, mode: mode, on: screen, among: screens)
        }
        let target: CGRect
        switch command.tile {
        case .restore:
            guard let previous else { throw WindowIssue.missing }
            target = previous.restored(on: screens, fallback: screen)
        case .next, .previous:
            guard let other = screen.neighbor(in: screens, forward: action == .next) else { throw WindowIssue.single }
            target = screen.moved(frame, to: other, gap: gap)
        default:
            guard let r = command.tile.target(in: screen.work, current: frame, gap: gap, split: command.split)
            else { throw WindowIssue.fixed }
            target = r
        }
        let before = original ?? frame
        let saved = previous?.baseline(before: before) ?? before
        let final = target == frame ? frame : try window.apply(target, current: frame)
        // Native top-edge tiling can finish after AX has already reported a successful restore.
        // Keep the original intact until a later read confirms that the position held.
        if action == .restore, let drop = entry?.drop, now - drop.time < 1.5, screens.contains(drop.screen) {
            restoring = (window, target, drop, max(0.2, drop.time + 1.1 - now))
            return nil
        }
        let exact = final.matches(target)
        history.removeAll { $0.window == window }
        if action != .restore || !exact {
            if history.count >= 80 { history.removeFirst() }
            let placement = Arrangement(original: action == .restore ? target : saved, result: final, command: command)
            let drop = action == .maximize && destination != nil
                ? TopDrop(time: now, screen: screen, maximized: target) : nil
            history.append((window, placement, drop))
        }
        return exact ? nil : .constrained
    }

    mutating func verifyRestore(retry: Bool, whileActive: () -> Bool) throws -> WindowIssue? {
        guard let check = restoring, whileActive() else { return nil }
        defer { if !retry { restoring = nil } }
        try check.window.validate()
        let frame = try check.window.frame()
        guard whileActive() else { return nil }
        if retry {
            // Only undo a return to a known maximize frame. Respect manual moves and size constraints.
            if !frame.matches(check.target),
               frame.matches(check.drop.maximized) || frame.matches(check.drop.screen.work) {
                _ = try check.window.apply(check.target, current: frame)
            }
        } else {
            guard frame.matches(check.target) else { return .constrained }
            history.removeAll { $0.window == check.window }
        }
        return nil
    }
}
