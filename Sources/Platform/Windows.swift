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
    case insufficient = "Open more resizable windows on this display."
}

/// All Accessibility calls run on a single background queue. Never wait on another app from the UI thread.
struct WindowRef: ArrangedWindow, Hashable {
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

    static func under(_ point: CGPoint) -> WindowRef? { hit(at: point)?.0 }

    static func hit(at point: CGPoint) -> (WindowRef, AXUIElement)? {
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
        return (WindowRef(app: app, window: window), hit)
    }

    func validate() throws {
        try Self.authorized()
        guard ZenAX.attribute(app, kAXFrontmostAttribute) as? Bool == true,
              let live = ZenAX.element(app, kAXFocusedWindowAttribute),
              CFEqual(live, window) else { throw WindowIssue.focus }
        try validateStandard()
    }

    func validateStandard() throws {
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
        try apply(target, current: current, whileActive: { true })
    }

    func apply(_ target: CGRect, current: CGRect, whileActive: () -> Bool) throws -> CGRect {
        try writeFrame(target, current: current) {
            try validate()
            guard whileActive() else { throw WindowIssue.focus }
        }
    }

    func supports(_ key: CFString) -> Bool {
        var value: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(window, key, &value) == .success && value.boolValue
    }

    func writeFrame(_ target: CGRect, current: CGRect, check: () throws -> Void) throws -> CGRect {
        let move = kAXPositionAttribute as CFString, resize = kAXSizeAttribute as CFString
        var point = target.origin, size = target.size
        let changingSize = current.size != size
        guard supports(move), !changingSize || supports(resize),
              let pos = AXValueCreate(.cgPoint, &point), let extent = AXValueCreate(.cgSize, &size)
        else { throw WindowIssue.fixed }
        func write(_ key: CFString, _ value: AXValue) throws {
            try check()
            guard AXUIElementSetAttributeValue(window, key, value) == .success else { throw WindowIssue.unavailable }
        }
        // Shrink before moving to avoid clipping on the destination screen.
        if changingSize && (size.width < current.width || size.height < current.height) {
            try write(resize, extent)
        }
        try write(move, pos)
        var result = try frame()
        if changingSize {
            // A successful shrink already set the size. Reapplying it mid-drag can
            // move the title bar back under AppKit's previous pointer sample.
            if result.size != size {
                try write(resize, extent)
                result = try frame()
            }
            if result.origin != point {
                try write(move, pos)
                result = try frame()
            }
        }
        return result
    }
}

protocol ArrangedWindow: Equatable {
    func validate() throws
    func frame() throws -> CGRect
    func apply(_ target: CGRect, current: CGRect) throws -> CGRect
    func apply(_ target: CGRect, current: CGRect, whileActive: () -> Bool) throws -> CGRect
}

extension ArrangedWindow {
    func apply(_ target: CGRect, current: CGRect, whileActive: () -> Bool) throws -> CGRect {
        guard whileActive() else { throw WindowIssue.focus }
        return try apply(target, current: current)
    }
}

/// Only the worker queue may access these AX references and placement histories.
final class WindowState: @unchecked Sendable {
    var placements = Placements<WindowRef>()
    var drag: (window: WindowRef, intent: DragIntent, prior: Arrangement?)?
    var borders: [(window: WindowRef, intent: DragIntent)] = []
    var grip: RestoredGrip<WindowRef>?
    var moved = false

    func confirm(_ pointer: CGPoint) -> Bool {
        guard !moved, let drag, let frame = try? drag.window.frame() else { return moved }
        moved = drag.intent.movedWindow(frame, pointer: pointer)
        return moved
    }
}

/// Mouse-up ends pointer tracking but must not interrupt an AX shrink between
/// sizing and positioning. Escape, shutdown and a later gesture still cancel it.
struct DragRelease: Sendable {
    private let last = OSAllocatedUnfairLock<(token: Int, point: CGPoint)?>(initialState: nil)

    func finish(_ token: Int, at point: CGPoint) {
        last.withLock { $0 = (token, point) }
    }

    func point(for token: Int) -> CGPoint? {
        last.withLock { $0?.token == token ? $0?.point : nil }
    }

    func canFinish(_ token: Int, current: Int, held: Bool) -> Bool {
        current == token && (held || point(for: token) != nil)
    }
}

@MainActor
final class WindowEngine {
    let batches = BatchEnvironment()
    private var helper: HelperSession?
    private let state = WindowState()
    private let worker = DispatchQueue(label: "Window arrangement", qos: .userInitiated)
    private var activeDrag: OSAllocatedUnfairLock<Bool>?
    private var followingGrip = false
    private var probing = false
    private var pendingDrag: CGPoint?
    private var pendingGrip = false
    private let dragRelease = DragRelease()
    private var pending = 0
    private let running = OSAllocatedUnfairLock(initialState: true)
    private let interaction = OSAllocatedUnfairLock(initialState: 0)

    func cancelHelper() {
        helper?.cancel()
        helper = nil
    }

    private func prepareHelper(_ source: WindowSource, tile: Tile?, model: Model) -> HelperSession? {
        cancelHelper()
        guard let tile, HelperLayout.supports(tile), model.allowsHelper(source) else { return nil }
        let session = HelperSession(source: source, model: model, worker: worker, state: state)
        helper = session
        session.watch()
        return session
    }

    func pointerDown(at point: CGPoint, trackDrag: Bool, trackResize: Bool) {
        cancelHelper()
        batches.invalidate()
        interaction.withLock { $0 += 1 }
        guard trackDrag || trackResize else { return }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        followingGrip = false
        let active = OSAllocatedUnfairLock(initialState: true)
        activeDrag = active
        worker.async { [state] in
            state.drag = nil
            state.borders.removeAll()
            state.grip = nil
            state.moved = false
            guard active.withLock({ $0 }) else { return }
            // macOS accepts grabs just outside the frame. The hit test there may
            // identify the neighboring window instead of the focused resize handle.
            if trackResize, let focused = try? WindowRef.focused(pid: pid), let frame = try? focused.frame(),
               AdjacentResize.onBorder(point, of: frame) {
                state.borders.append((focused, DragIntent(original: frame, start: point)))
            }
            guard active.withLock({ $0 }), let w = WindowRef.under(point), let frame = try? w.frame() else { return }
            let intent = DragIntent(original: frame, start: point)
            if trackResize, state.borders.first?.window != w, AdjacentResize.onBorder(point, of: frame) {
                state.borders.append((w, intent))
            }
            if trackDrag, frame.contains(point) { state.drag = (w, intent, state.placements.last(w)) }
        }
    }

    func checkDrag(_ point: CGPoint, retry: Bool = true,
                   completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard let active = activeDrag else { return }
        // AX may still be reading the initial frame when the final drag event arrives.
        if probing { pendingDrag = point; return }
        probing = true
        let token = interaction.withLock { $0 }
        worker.async { [state, interaction, dragRelease] in
            let moved = active.withLock { $0 } && state.confirm(point)
            if moved, let drag = state.drag {
                state.grip = try? state.placements.detach(drag.window, intent: drag.intent,
                    pointer: { dragRelease.point(for: token) ?? CGEvent(source: nil)?.location ?? point },
                    whileActive: {
                        dragRelease.canFinish(token, current: interaction.withLock { $0 },
                                              held: active.withLock { $0 })
                    })
            }
            let retryIfStill = !moved && retry && state.drag.map {
                state.placements.last($0.window)?.result == $0.intent.original
            } == true
            DispatchQueue.main.async { [follow = state.grip != nil] in
                guard active.withLock({ $0 }) else { return }
                self.probing = false
                let latest = self.pendingDrag
                self.pendingDrag = nil
                if !moved, let latest {
                    self.checkDrag(latest, completion: completion)
                    return
                }
                if retryIfStill {
                    // A paused pointer sends no more events. AX can still be one frame behind.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
                        guard active.withLock({ $0 }), !self.probing, !self.followingGrip,
                              self.interaction.withLock({ $0 == token }) else { return }
                        self.checkDrag(point, retry: false, completion: completion)
                    }
                    return
                }
                self.followingGrip = follow
                self.followGrip(immediate: true)
                completion(moved)
            }
        }
    }

    /// Coalesce drag events into one trailing sample, including when the pointer pauses before mouse-up.
    func followGrip(immediate: Bool = false) {
        guard followingGrip, let active = activeDrag else { return }
        if probing { pendingGrip = true; return }
        probing = true
        pendingGrip = false
        worker.asyncAfter(deadline: .now() + (immediate ? 0 : 0.025)) { [state] in
            if active.withLock({ $0 }) {
                try? state.grip?.correct(pointer: { CGEvent(source: nil)?.location },
                                         whileActive: { active.withLock { $0 } })
            }
            DispatchQueue.main.async {
                guard active.withLock({ $0 }) else { return }
                self.probing = false
                if self.pendingGrip { self.followGrip() }
            }
        }
    }

    func clearDrag() {
        activeDrag?.withLock { $0 = false }
        activeDrag = nil
        probing = false
        pendingDrag = nil
        pendingGrip = false
        followingGrip = false
        worker.async { [state] in
            state.drag = nil
            state.borders.removeAll()
            state.grip = nil
            state.moved = false
        }
    }

    func release(at point: CGPoint, path: SnapPath, model: Model,
                 completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        let token = interaction.withLock { $0 }
        dragRelease.finish(token, at: point)
        let gap = model.gap
        let requestedAt = ProcessInfo.processInfo.systemUptime
        let helper = prepareHelper(.drag, tile: path.tile, model: model)
        let resize = model.adjacent.contains(.dragging) ? batches.request(screens: Display.connected) : nil
        worker.async { [state, running, interaction, worker] in
            guard running.withLock({ $0 }) else { return }
            guard let drag = state.drag, state.confirm(point) else {
                DispatchQueue.main.async { helper?.cancel() }
                if let resize, !state.borders.isEmpty {
                    // Let the app commit its final size before reading it once on mouse-up.
                    worker.asyncAfter(deadline: .now() + 0.035) { [borders = state.borders] in
                        guard resize.active(), interaction.withLock({ $0 == token }),
                              let (window, intent) = borders.first(where: { (try? $0.window.validate()) != nil })
                        else { return }
                        do {
                            try resize.adjust(anchor: window, original: intent.original, result: window.frame(),
                                              gap: gap, drag: (intent.start, point), state: state)
                        } catch {
                            let issue = error as? WindowIssue ?? .unavailable
                            DispatchQueue.main.async {
                                if issue != .focus, interaction.withLock({ $0 == token }) { completion(issue) }
                            }
                        }
                    }
                }
                return
            }
            guard interaction.withLock({ $0 == token }) else {
                DispatchQueue.main.async { helper?.cancel() }
                return
            }
            do {
                if let tile = path.tile, let screen = path.screen {
                    let issue = try state.placements.arrange(tile, window: drag.window, screens: [screen],
                        destination: screen, original: drag.intent.original, prior: drag.prior, gap: gap, mode: .stay)
                    let snap = state.placements.snap(drag.window)
                    DispatchQueue.main.async {
                        self.finishSnap(snap, issue: issue, token: token, requestedAt: requestedAt,
                                        helper: helper, gap: gap, completion: completion)
                    }
                } else if let grip = state.grip {
                    try grip.correct(pointer: { point }, whileActive: { interaction.withLock { $0 == token } })
                } else {
                    // A quick pull may have ended before the first probe finished.
                    try state.placements.detach(drag.window, intent: drag.intent, pointer: { point },
                                                whileActive: { interaction.withLock { $0 == token } })
                }
            } catch {
                let issue = error as? WindowIssue ?? .unavailable
                DispatchQueue.main.async { helper?.cancel(); completion(issue) }
            }
        }
        if path.tile == nil { retryLatePull(at: point, token: token, requestedAt: requestedAt) }
    }

    /// A quick release can beat the window’s first AX move. Capture the pending
    /// drag on the serial worker after the normal release and before clearDrag.
    private func retryLatePull(at point: CGPoint, token: Int, requestedAt: TimeInterval) {
        worker.async { [state, worker, interaction] in
            guard !state.moved, let drag = state.drag,
                  state.placements.last(drag.window)?.result == drag.intent.original else { return }
            worker.asyncAfter(deadline: .now() + 0.060) {
                let active = {
                    let age = ProcessInfo.processInfo.systemUptime - requestedAt
                    return age < 0.35 && interaction.withLock { $0 == token } &&
                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) >= age &&
                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown) >= age
                }
                guard active() else { return }
                _ = try? state.placements.detach(drag.window, intent: drag.intent, pointer: { point },
                                                 confirmMovementAt: point, whileActive: active)
            }
        }
    }

    func perform(_ action: Tile, source: WindowSource, model: Model,
                 completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        // Preserve fast repeated presses in order, but bound the backlog for unresponsive apps.
        guard pending < 8 else { return }
        if action == .maximize, source == .shortcut, helper?.maximizeAnchor() == true { return }
        let titlePoint: CGPoint? = if case .titleBar(let point) = source { point } else { nil }
        let toggle = titlePoint != nil || (source == .shortcut && model.repeatMaximize)
        let gap = model.gap, mode = titlePoint == nil ? model.repeatMode : .stay
        let requestedAt = ProcessInfo.processInfo.systemUptime
        let helper = prepareHelper(source, tile: action, model: model)
        pending += 1
        let token = interaction.withLock { $0 += 1; return $0 }
        let screens = Display.connected
        let group = Tile.multipleWindows.contains(action)
        let adjacent = model.adjacent
        let sizeAction = action == .larger || action == .smaller
        let mayAdjust = sizeAction ? adjacent.contains(.resizing) :
            (adjacent.contains(.cycling) && HelperLayout.supports(action))
        let request = group || mayAdjust ? batches.request(screens: screens) : nil
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        worker.async { [state, running, interaction] in
            guard running.withLock({ $0 }) else { return }
            let result: WindowIssue?
            var delay: TimeInterval?
            var snap: Snap?
            do {
                let window = try WindowRef.focused(pid: pid)
                if let point = titlePoint {
                    guard window.isTitleBar(at: point), interaction.withLock({ $0 == token }),
                          ProcessInfo.processInfo.systemUptime - requestedAt < 0.5 else { throw WindowIssue.focus }
                }
                if group, let request {
                    try request.layout(action, anchor: window, gap: gap, state: state)
                    result = nil
                } else {
                    let before = mayAdjust ? try window.frame() : nil
                    let previous = state.placements.last(window)
                    let issue = try state.placements.arrange(action, window: window, screens: screens, gap: gap,
                                                            mode: mode, toggleMaximize: toggle, whileActive: {
                        running.withLock { $0 } && (titlePoint == nil || interaction.withLock { $0 == token })
                    })
                    if issue == nil, let request, let before,
                       adjacent.follows(action, previous: previous, current: before),
                       let placed = state.placements.last(window),
                       sizeAction || previous?.command?.split != placed.command?.split {
                        try request.adjust(anchor: window, original: before, result: placed.result, gap: gap, state: state)
                    }
                    result = issue
                    delay = state.placements.restoreDelay
                    snap = state.placements.snap(window)
                }
            } catch { result = error as? WindowIssue ?? .unavailable }
            DispatchQueue.main.async { [delay, snap] in
                self.pending -= 1
                if let delay {
                    self.verifyRestore(after: delay, token: token, screens: screens, completion: completion)
                } else {
                    self.finishSnap(snap, issue: result, token: token, requestedAt: requestedAt,
                                    helper: helper, gap: gap, completion: completion)
                }
            }
        }
    }

    private typealias Snap = Placements<WindowRef>.Snap

    private func finishSnap(_ snap: Snap?, issue: WindowIssue?, token: Int, requestedAt: TimeInterval,
                            helper: HelperSession?, gap: CGFloat,
                            completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        guard let snap else { helper?.cancel(); completion(issue); return }
        let finish: @MainActor @Sendable (Arrangement?, WindowIssue?) -> Void = { saved, result in
            if let saved {
                helper?.begin(window: snap.window, saved: saved, screens: [snap.display], gap: gap)
            } else { helper?.cancel() }
            completion(result)
        }
        guard let check = snap.check else { finish(snap.saved, issue); return }
        verifySnap(snap, check: check, token: token, requestedAt: requestedAt, attempt: 0, finish: finish)
    }

    private func verifySnap(_ snap: Snap, check: SnapSettlement, token: Int, requestedAt: TimeInterval,
                            attempt: Int, finish: @escaping @MainActor @Sendable (Arrangement?, WindowIssue?) -> Void) {
        let delay = attempt == 0 ? check.delay : SnapSettlement.stepDelay
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.interaction.withLock({ $0 == token }) else { return }
            guard Display.connected.contains(snap.display) else { finish(nil, nil); return }
            self.worker.async { [state = self.state, interaction = self.interaction] in
                let active = {
                    let age = ProcessInfo.processInfo.systemUptime - requestedAt
                    // Even when edge dragging is disabled, a mouse-down supersedes an old shortcut.
                    return age < 2.5 && interaction.withLock { $0 == token } &&
                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) >= age &&
                        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown) >= age
                }
                do {
                    guard active() else { throw WindowIssue.focus }
                    try snap.window.validate()
                    let frame = try snap.window.frame()
                    if case .adjust(let next) = check.step(frame: frame, attempt: attempt) {
                        try snap.window.adjust(next, current: frame, whileActive: active)
                        DispatchQueue.main.async {
                            self.verifySnap(snap, check: check, token: token, requestedAt: requestedAt,
                                            attempt: attempt + 1, finish: finish)
                        }
                    } else {
                        guard active() else { throw WindowIssue.focus }
                        let saved = state.placements.confirmSnap(snap, frame: frame)
                        DispatchQueue.main.async {
                            guard interaction.withLock({ $0 == token }) else { return }
                            finish(saved, saved != nil && !frame.matches(check.target) ? .constrained : nil)
                        }
                    }
                } catch {
                    let issue = error as? WindowIssue ?? .unavailable
                    DispatchQueue.main.async {
                        guard interaction.withLock({ $0 == token }) else { return }
                        finish(nil, issue == .focus ? nil : issue)
                    }
                }
            }
        }
    }

    // Never sleep on the AX queue or move a window after another user interaction.
    private func verifyRestore(after delay: TimeInterval, token: Int, screens: [Display], retry: Bool = true,
                               completion: @escaping @MainActor @Sendable (WindowIssue?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.interaction.withLock({ $0 == token }), screens == Display.connected else { return }
            self.worker.async { [state = self.state, interaction = self.interaction] in
                let result: WindowIssue?
                do {
                    result = try state.placements.verifyRestore(retry: retry) { interaction.withLock { $0 == token } }
                } catch { result = error as? WindowIssue ?? .unavailable }
                DispatchQueue.main.async {
                    guard interaction.withLock({ $0 == token }) else { return }
                    if retry, result == nil {
                        // Count from the completed AX write, even if the app took time to respond.
                        self.verifyRestore(after: 0.2, token: token, screens: screens, retry: false, completion: completion)
                    } else {
                        completion(result)
                    }
                }
            }
        }
    }

    func stop() async {
        cancelHelper()
        batches.stop()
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

/// AppKit can keep moving the window after its first AX resize. Correct each axis
/// independently so a good horizontal grip cannot hide a vertical slip.
struct RestoredGrip<Window: ArrangedWindow> {
    let window: Window
    let size: CGSize
    let offset: CGPoint

    func correct(pointer: () -> CGPoint?, whileActive: () -> Bool) throws {
        guard whileActive() else { return }
        try window.validate()
        let frame = try window.frame()
        guard frame.size == size, let point = pointer(), point.x.isFinite, point.y.isFinite,
              whileActive() else { return }
        var target = frame
        // A pointer inside the document body can still be far from the title bar.
        // Allow only the same two-point placement tolerance as other AX writes.
        let x = (point.x - offset.x).rounded()
        if point.x < frame.minX || point.x >= frame.maxX || abs(frame.minX - x) > 2 {
            target.origin.x = x
        }
        let y = (point.y - offset.y).rounded()
        if point.y < frame.minY || point.y >= frame.maxY || abs(frame.minY - y) > 2 {
            target.origin.y = y
        }
        guard target != frame else { return }
        _ = try window.apply(target, current: frame, whileActive: whileActive)
    }
}

/// Keep successful placements separate for each window, even within the same app.
struct Placements<Window: ArrangedWindow> {
    private struct TopDrop {
        let time: TimeInterval
        let screen: Display
        let maximized: CGRect
    }
    private struct Entry {
        let window: Window
        var placement: Arrangement
        var drop: TopDrop?
        // One step back from Maximize, separate from the original pre-tiling frame.
        var beforeMaximize: Arrangement?
    }

    private var history: [Entry] = []
    private var restoring: (window: Window, target: CGRect, drop: TopDrop, delay: TimeInterval,
                            resume: Arrangement?)?
    var restoreDelay: TimeInterval? { restoring?.delay }

    struct Snap {
        let window: Window
        let display: Display
        let saved: Arrangement
        let check: SnapSettlement?
    }
    private var latestSnap: Snap?
    func snap(_ window: Window) -> Snap? { latestSnap?.window == window ? latestSnap : nil }

    mutating func confirmSnap(_ snap: Snap, frame: CGRect) -> Arrangement? {
        guard let index = history.lastIndex(where: { $0.window == snap.window }),
              let check = snap.check,
              history[index].placement.command == snap.saved.command,
              history[index].placement.result == snap.saved.result,
              frame.matches(check.target) || frame == snap.saved.result else { return nil }
        let saved = Arrangement(original: snap.saved.original, result: frame, command: snap.saved.command)
        history[index].placement = saved
        return saved
    }

    func last(_ window: Window) -> Arrangement? {
        history.last { $0.window == window }?.placement
    }

    @discardableResult
    mutating func detach(_ window: Window, intent: DragIntent, pointer: () -> CGPoint? = { nil },
                         confirmMovementAt release: CGPoint? = nil,
                         whileActive: () -> Bool) throws -> RestoredGrip<Window>? {
        guard let saved = last(window), saved.result == intent.original,
              saved.original.size != intent.original.size else { return nil }
        try window.validate()
        let frame = try window.frame()
        guard frame.size == intent.original.size, whileActive() else { return nil }
        if let release, !intent.movedWindow(frame, pointer: release) { return nil }
        let target = intent.detachedFrame(moving: frame, size: saved.original.size, pointer: pointer())
        guard whileActive() else { return nil }
        _ = try window.apply(target, current: frame, whileActive: whileActive)
        history.removeAll { $0.window == window }
        // The resize itself may still be in flight. Follow only once the requested size is observed.
        guard let offset = intent.restoredGrip(in: target.size) else { return nil }
        return RestoredGrip(window: window, size: target.size, offset: offset)
    }

    mutating func arrange(_ action: Tile, window: Window, screens: [Display], destination: Display? = nil,
                          original: CGRect? = nil, prior: Arrangement? = nil, gap: CGFloat, mode: RepeatMode,
                          now: TimeInterval = ProcessInfo.processInfo.systemUptime,
                          os: ZenOSVersion = .current, toggleMaximize: Bool = false,
                          whileActive: () -> Bool = { true }) throws -> WindowIssue? {
        restoring = nil
        latestSnap = nil
        try window.validate()
        let frame = try window.frame()
        let entry = history.last { $0.window == window }
        let previous = prior ?? entry?.placement
        guard var screen = destination ?? Display.containing(frame, in: screens) else { throw WindowIssue.focus }
        let recentDrop = entry?.drop.flatMap { now - $0.time < 1.5 && screens.contains($0.screen) ? $0 : nil }
        if action == .maximize, toggleMaximize, destination == nil,
           let entry, let resume = entry.beforeMaximize,
           frame == entry.placement.result || (recentDrop?.screen == screen && frame.matches(screen.work)) {
            let target = Arrangement.fitting(resume.result, on: screens, fallback: screen)
            let result = try window.apply(target, current: frame, whileActive: whileActive)
            if let drop = recentDrop {
                restoring = (window, target, drop, max(0.2, drop.time + 1.1 - now), resume)
                return nil
            }
            guard result.matches(target) else { return .constrained }
            finishRestore(window, result: result, resume: resume)
            return nil
        }
        var command = LayoutCommand(action)
        if destination == nil, let previous, let last = previous.command, previous.result == frame {
            (command, screen) = last.repeated(action, mode: mode, on: screen, among: screens)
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
        let check = SnapSettlement(command: command, display: screen, target: target, before: frame,
                                   drop: destination != nil, os: os)
        // A shortcut on a native tile needs the origin to settle before expansion, too.
        let first: CGRect
        if destination == nil, let check, case .adjust(let next) = check.step(frame: frame, attempt: 0) {
            first = next
        } else { first = target }
        let final = first == frame ? frame : try window.apply(first, current: frame, whileActive: whileActive)
        // Native top-edge tiling can finish after AX has already reported a successful restore.
        // Keep the original intact until a later read confirms that the position held.
        if action == .restore, let drop = recentDrop {
            restoring = (window, target, drop, max(0.2, drop.time + 1.1 - now), nil)
            return nil
        }
        let exact = final.matches(target)
        history.removeAll { $0.window == window }
        if action != .restore || !exact {
            if history.count >= 80 { history.removeFirst() }
            let placement = Arrangement(original: action == .restore ? target : saved, result: final, command: command)
            let drop = action == .maximize && destination != nil
                ? TopDrop(time: now, screen: screen, maximized: target) : nil
            var record = Entry(window: window, placement: placement, drop: drop)
            if action == .maximize, exact {
                if before.matches(target) {
                    // An idempotent maximize must not overwrite the return point.
                    if previous?.result == before { record.beforeMaximize = entry?.beforeMaximize }
                } else {
                    record.beforeMaximize = Arrangement(original: saved, result: before,
                        command: previous?.result == before ? previous?.command : nil)
                }
            }
            history.append(record)
            if HelperLayout.supports(command.tile) {
                latestSnap = Snap(window: window, display: screen, saved: placement, check: check)
            }
        }
        return exact ? nil : .constrained
    }

    mutating func recordPlacement(_ window: Window, original: CGRect, result: CGRect) {
        let before = last(window)?.baseline(before: original) ?? original
        history.removeAll { $0.window == window }
        if history.count >= 80 { history.removeFirst() }
        history.append(Entry(window: window, placement: Arrangement(original: before, result: result, command: nil)))
    }

    private mutating func finishRestore(_ window: Window, result: CGRect, resume: Arrangement?) {
        history.removeAll { $0.window == window }
        guard let resume, resume.command != nil || resume.original != resume.result else { return }
        let restored = Arrangement(original: resume.original, result: result, command: resume.command)
        history.append(Entry(window: window, placement: restored))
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
                _ = try check.window.apply(check.target, current: frame, whileActive: whileActive)
            }
        } else {
            guard frame.matches(check.target) else { return .constrained }
            finishRestore(check.window, result: frame, resume: check.resume)
        }
        return nil
    }
}
