import AppKit
import LayoutZenCore
import os

/// A queued batch only owns the original Space, displays and user interaction.
/// Consecutive size shortcuts can still complete in order on the AX queue.
@MainActor
final class BatchEnvironment {
    private let revision = OSAllocatedUnfairLock(initialState: 0)
    private var observers = [(NotificationCenter, NSObjectProtocol)]()

    func invalidate() { revision.withLock { $0 += 1 } }

    func stop() {
        invalidate()
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
    }

    func request(screens: [Display]) -> BatchRequest {
        if observers.isEmpty {
            let workspace = NSWorkspace.shared.notificationCenter
            let changes = [(workspace, NSWorkspace.activeSpaceDidChangeNotification),
                           (workspace, NSWorkspace.sessionDidResignActiveNotification),
                           (workspace, NSWorkspace.screensDidSleepNotification),
                           (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")),
                           (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)]
            for (center, name) in changes {
                let token = center.addObserver(forName: name, object: nil, queue: nil) { [revision] _ in
                    revision.withLock { $0 += 1 }
                }
                observers.append((center, token))
            }
        }
        let version = revision.withLock { $0 }
        let start = ProcessInfo.processInfo.systemUptime
        return BatchRequest(screens: screens, apps: HelperCatalog.applications()) { [revision] in
            let age = ProcessInfo.processInfo.systemUptime - start
            return age < 3 && revision.withLock { $0 == version } &&
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) >= age &&
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown) >= age
        }
    }
}

struct BatchRequest: Sendable {
    let screens: [Display]
    let apps: [pid_t: HelperCatalog.Application]
    let active: @Sendable () -> Bool

    private func catalog(_ anchor: WindowRef, display: Display) throws -> WindowBatch {
        guard active() else { throw WindowIssue.focus }
        try anchor.validate()
        let windows = HelperCatalog.read(apps: apps, display: display, screens: screens,
                                         onScreenOnly: true, active: active)
        guard active() else { throw WindowIssue.focus }
        return WindowBatch(anchor: anchor, display: display, candidates: windows)
    }

    func layout(_ tile: Tile, anchor: WindowRef, gap: CGFloat, state: WindowState) throws {
        guard let screen = Display.containing(try anchor.frame(), in: screens) else { throw WindowIssue.focus }
        let batch = try catalog(anchor, display: screen)
        let moves = try batch.layout(tile, gap: gap) { active() && $0.canTile }
        try batch.perform(moves, placements: &state.placements, active: active)
    }

    func adjust(anchor: WindowRef, original: CGRect, result: CGRect, gap: CGFloat,
                drag: (start: CGPoint, end: CGPoint)? = nil, state: WindowState) throws {
        guard let display = Display.containing(original, in: screens),
              let resize = AdjacentResize(original: original, result: result, work: display.work,
                                          gap: gap, drag: drag) else { return }
        let batch = try catalog(anchor, display: display)
        let moves = batch.adjacent(resize)
        guard !moves.isEmpty, try anchor.frame() == result else { return }
        try batch.perform(moves, placements: &state.placements) {
            active() && (try? anchor.frame()) == result
        }
        if drag != nil { state.placements.recordPlacement(anchor, original: original, result: result) }
    }
}
