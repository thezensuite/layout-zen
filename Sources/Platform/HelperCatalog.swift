import AppKit
import LayoutZenCore
import ZenCompatibility

extension WindowRef {
    /// A minimized AppKit document can temporarily report AXDialog on macOS 27.
    /// Do not admit a visible dialog, sheet or panel via this exception.
    static func helperEligible(subrole: String?, minimized: @autoclosure () -> Bool,
                               role: @autoclosure () -> String?, modal: @autoclosure () -> Bool?,
                               canRestore: @autoclosure () -> Bool) -> Bool {
        if subrole == kAXStandardWindowSubrole { return true }
        return subrole == kAXDialogSubrole && minimized() && role() == kAXWindowRole &&
            modal() == false && canRestore()
    }

    private func canRestoreDocument() -> Bool {
        var writable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(window, kAXMinimizedAttribute as CFString, &writable) == .success,
              writable.boolValue, let button = ZenAX.element(window, kAXMinimizeButtonAttribute) else { return false }
        ZenAX.setTimeout(0.05, on: button)
        return ZenAX.attribute(button, kAXSubroleAttribute) as? String == kAXMinimizeButtonSubrole &&
            ZenAX.attribute(button, kAXEnabledAttribute) as? Bool == true
    }

    /// Keep the usual AX path short. Only inspect the minimize control for a possible document.
    func isHelperWindow() -> Bool {
        Self.helperEligible(subrole: ZenAX.attribute(window, kAXSubroleAttribute) as? String,
                            minimized: ZenAX.attribute(window, kAXMinimizedAttribute) as? Bool == true,
                            role: ZenAX.attribute(window, kAXRoleAttribute) as? String,
                            modal: ZenAX.attribute(window, kAXModalAttribute) as? Bool,
                            canRestore: canRestoreDocument())
    }
}

struct HelperCandidate: Equatable {
    let ref: WindowRef
    let pid: pid_t
    let group: String
    let title: String
    let frame: CGRect
    let minimized: Bool
    let previewID: CGWindowID?
}

/// The identity used for all writes is the exact AX element selected by the user.
/// WindowServer geometry is only used to filter Spaces, order windows and match previews.
struct HelperCatalog {
    struct Application: Sendable {
        let group: String
        let name: String
    }

    struct Surface {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
        let title: String?
    }

    @MainActor static func applications() -> [pid_t: Application] {
        var apps = [pid_t: Application]()
        for app in NSWorkspace.shared.runningApplications
            where !app.isHidden && !app.isTerminated && app.activationPolicy == .regular {
            let pid = app.processIdentifier
            guard pid > 0, pid != getpid() else { continue }
            apps[pid] = Application(group: app.bundleIdentifier ?? String(pid), name: app.localizedName ?? "Window")
        }
        return apps
    }

    static func visible() -> [Surface] {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                               kCGNullWindowID) as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let pid = row[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let id = row[kCGWindowNumber as String] as? CGWindowID,
                  row[kCGWindowLayer as String] as? Int == 0,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.isUsable else { return nil }
            return Surface(id: id, pid: pid, frame: frame, title: row[kCGWindowName as String] as? String)
        }
    }

    static func matches(_ surfaces: [Surface], pid: pid_t, frame: CGRect, title: String?) -> [Surface] {
        let same = surfaces.filter { $0.pid == pid && $0.frame.near(frame) }
        guard let title, !title.isEmpty else { return same }
        return same.filter { $0.title?.isEmpty != false || $0.title == title }
    }

    /// Run only for a chooser or an explicit arrangement. Bound slow apps and stop on cancellation.
    static func read(apps: [pid_t: Application], display: Display, screens: [Display],
                     onScreenOnly: Bool = false, active: () -> Bool) -> [HelperCandidate] {
        guard active(), ZenPermissions.live.isTrusted else { return [] }
        let surfaces = visible()
        let order = Dictionary(uniqueKeysWithValues: surfaces.enumerated().map { ($1.id, $0) })
        let byOwner = Dictionary(grouping: surfaces, by: \.pid)
        let owners = apps.keys.sorted {
            (byOwner[$0]?.first.flatMap { order[$0.id] } ?? Int.max, $0) <
            (byOwner[$1]?.first.flatMap { order[$0.id] } ?? Int.max, $1)
        }
        var result: [(Int, HelperCandidate)] = []
        let limit = ProcessInfo.processInfo.systemUptime + 1.5
        for pid in owners {
            if onScreenOnly && byOwner[pid] == nil { continue }
            let now = ProcessInfo.processInfo.systemUptime
            guard active(), now < limit, let info = apps[pid] else { break }
            let app = AXUIElementCreateApplication(pid)
            ZenAX.setTimeout(0.06, on: app)
            guard let windows = ZenAX.attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            for window in windows {
                guard active(), ProcessInfo.processInfo.systemUptime < now + 0.15 else { break }
                ZenAX.setTimeout(0.05, on: window)
                let ref = WindowRef(app: app, window: window)
                guard ref.isHelperWindow(),
                      ZenAX.attribute(window, "AXFullScreen") as? Bool != true,
                      let frame = try? ref.frame(), Display.containing(frame, in: screens) == display else { continue }
                let minimized = ZenAX.attribute(window, kAXMinimizedAttribute) as? Bool == true
                if onScreenOnly && minimized { continue }
                let title = ZenAX.attribute(window, kAXTitleAttribute) as? String
                let hits = minimized ? [] : matches(byOwner[pid] ?? [], pid: pid, frame: frame, title: title)
                guard minimized || !hits.isEmpty else { continue }
                let candidate = HelperCandidate(ref: ref, pid: pid, group: info.group,
                    title: title.flatMap { $0.isEmpty ? nil : $0 } ?? info.name,
                    frame: frame, minimized: minimized, previewID: hits.count == 1 ? hits[0].id : nil)
                result.append((hits.first.flatMap { order[$0.id] } ?? Int.max, candidate))
            }
        }
        return result.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// Retain the original snap and each explicit choice. Recompute other occupants on
/// every refresh, including immediately before acting on a selection.
struct HelperPlan {
    let layout: HelperLayout
    let anchor: WindowRef
    var placed: [WindowRef: CGRect]
    var completed: Set<Int> = []

    init(layout: HelperLayout, anchor: WindowRef, frame: CGRect) {
        self.layout = layout
        self.anchor = anchor
        placed = [anchor: frame]
    }

    struct Options {
        let slots: [Int]
        let candidates: [HelperCandidate]
    }

    func containsPlacements(in windows: [HelperCandidate]) -> Bool {
        placed.allSatisfy { ref, frame in
            windows.contains { $0.ref == ref && !$0.minimized && $0.frame.near(frame) }
        }
    }

    func options(_ windows: [HelperCandidate], previous: [HelperCandidate]) -> Options? {
        guard containsPlacements(in: windows) else { return nil }
        var occupied = completed.union([layout.anchor])
        var covering = [CGRect]()
        var available = [HelperCandidate]()
        for window in windows where window.ref != anchor {
            if window.minimized { available.append(window); continue }
            let cells = layout.occupied(by: window.frame)
            let retained = placed[window.ref] != nil
            if retained || (!cells.isEmpty && !cells.contains(layout.anchor) &&
                            HelperLayout.exposed(window.frame, behind: covering)) {
                occupied.formUnion(cells)
            } else {
                available.append(window)
            }
            covering.append(window.frame)
        }
        let slots = layout.cells.indices.filter { !occupied.contains($0) }
        guard let next = slots.first, !available.isEmpty else { return nil }
        // Preserve app groups and card order when a refresh changes the window stack.
        var groups = [String]()
        var ordered = [HelperCandidate]()
        for candidate in previous + available where !groups.contains(candidate.group) {
            groups.append(candidate.group)
        }
        for group in groups {
            let live = available.filter { $0.group == group }
            for old in previous where old.group == group {
                if let current = live.first(where: { $0.ref == old.ref }) { ordered.append(current) }
            }
            ordered += live.filter { item in !previous.contains { $0.ref == item.ref } }
        }
        if let index = ordered.firstIndex(where: { !$0.minimized && $0.frame.near(layout.cells[next]) }) {
            ordered.insert(ordered.remove(at: index), at: 0)
        }
        return Options(slots: slots, candidates: ordered)
    }
}
