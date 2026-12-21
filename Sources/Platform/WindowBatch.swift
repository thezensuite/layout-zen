import AppKit
import LayoutZenCore
import ZenCompatibility

struct WindowMove<Window: ArrangedWindow> {
    let window: Window
    let original: CGRect
    let target: CGRect
}

extension Placements {
    /// Preflight the entire selection. Keep per-window history even if cancellation
    /// prevents undoing a partial batch. Never undo a subsequent user move.
    mutating func applyBatch(_ moves: [WindowMove<Window>],
                             check: (Window) throws -> Void,
                             write: (Window, CGRect, CGRect) throws -> CGRect) throws {
        func verify(_ move: WindowMove<Window>) throws {
            try check(move.window)
            guard try move.window.frame() == move.original else { throw WindowIssue.focus }
        }
        for move in moves { try verify(move) }
        var changed = [(move: WindowMove<Window>, frame: CGRect)]()
        defer {
            for (move, frame) in changed where frame != move.original {
                recordPlacement(move.window, original: move.original, result: frame)
            }
        }
        do {
            for move in moves where move.original != move.target {
                try verify(move)
                let result: CGRect
                do {
                    result = try write(move.window, move.target, move.original)
                } catch {
                    // A failed second AX write can leave just the size or position changed.
                    if let partial = try? move.window.frame(),
                       (partial.origin == move.target.origin && partial.size == move.original.size ||
                        partial.size == move.target.size && partial.origin == move.original.origin) {
                        changed.append((move, partial))
                    }
                    throw error
                }
                changed.append((move, result))
                guard result.near(move.target) else { throw WindowIssue.constrained }
            }
        } catch {
            for i in changed.indices.reversed() {
                let (move, frame) = changed[i]
                guard (try? check(move.window)) != nil, (try? move.window.frame()) == frame,
                      let restored = try? write(move.window, move.original, frame) else { continue }
                changed[i].frame = restored
            }
            throw error
        }
    }
}

/// The catalog is in WindowServer stacking order, with exact AX identities for writes.
/// Never activate an app or change focus just to resize its background window.
struct WindowBatch {
    let anchor: WindowRef
    let display: Display
    let windows: [HelperCandidate]

    init(anchor: WindowRef, display: Display, candidates: [HelperCandidate]) {
        self.anchor = anchor
        self.display = display
        var seen = Set<WindowRef>()
        windows = candidates.filter { !$0.minimized && display.bounds.intersects($0.frame) && seen.insert($0.ref).inserted }
    }

    func layout(_ action: Tile, gap: CGFloat, eligible: (WindowRef) -> Bool) throws -> [WindowMove<WindowRef>] {
        let cells = action.groupTargets(in: display.work, gap: gap)
        guard !cells.isEmpty, let first = windows.first(where: { $0.ref == anchor }) else {
            throw WindowIssue.focus
        }
        guard eligible(anchor) else { throw WindowIssue.fixed }
        var targets = [first]
        for candidate in windows where targets.count < cells.count && candidate.ref != anchor {
            if eligible(candidate.ref) { targets.append(candidate) }
        }
        guard targets.count == cells.count else { throw WindowIssue.insufficient }
        return zip(targets, cells).map { WindowMove(window: $0.ref, original: $0.frame, target: $1) }
    }

    func adjacent(_ resize: AdjacentResize) -> [WindowMove<WindowRef>] {
        let others = windows.filter { $0.ref != anchor }
        let changes = resize.targets(others.map(\.frame))
        return others.enumerated().compactMap { index, candidate in
            guard let target = changes[index] else { return nil }
            return WindowMove(window: candidate.ref, original: candidate.frame, target: target)
        }
    }

    /// Never guess which document is in this Space. With two identical windows
    /// of one app, the focused AX reference disambiguates its single sibling.
    func surfaceIDs(for ref: WindowRef, visible: [HelperCatalog.Surface]) throws -> Set<CGWindowID> {
        guard let item = windows.first(where: { $0.ref == ref }) else { throw WindowIssue.focus }
        if let id = item.previewID {
            guard windows.filter({ $0.previewID == id }).count == 1,
                  visible.contains(where: { $0.id == id && $0.pid == item.pid && $0.frame.near(item.frame) })
            else { throw WindowIssue.focus }
            return [id]
        }
        let peers = windows.filter { $0.pid == item.pid && $0.frame.near(item.frame) }
        let ids = Set(HelperCatalog.matches(visible, pid: item.pid, frame: item.frame, title: nil).map(\.id))
        guard ids.count == 2, peers.count == 2, peers.contains(where: { $0.ref == anchor })
        else { throw WindowIssue.focus }
        return ids
    }

    func perform(_ moves: [WindowMove<WindowRef>], placements: inout Placements<WindowRef>,
                 active: () -> Bool) throws {
        guard !moves.isEmpty else { return }
        let visible = HelperCatalog.visible()
        var ids = [WindowRef: Set<CGWindowID>]()
        for move in moves where move.window != anchor {
            ids[move.window] = try surfaceIDs(for: move.window, visible: visible)
        }
        func check(_ ref: WindowRef) throws {
            guard active() else { throw WindowIssue.focus }
            try anchor.validate()
            if ref != anchor {
                try ref.validateStandard()
                guard ZenAX.attribute(ref.app, kAXHiddenAttribute) as? Bool != true,
                      let expected = ids[ref], expected.isSubset(of: HelperCatalog.visible().map(\.id))
                else { throw WindowIssue.focus }
            }
            guard active() else { throw WindowIssue.focus }
        }
        try placements.applyBatch(moves, check: { ref in
            try check(ref)
            guard ref.canTile else { throw WindowIssue.fixed }
        }, write: { ref, target, current in
            try ref.writeFrame(target, current: current) { try check(ref) }
        })
    }
}

extension WindowRef {
    var canTile: Bool { supports(kAXPositionAttribute as CFString) && supports(kAXSizeAttribute as CFString) }
}
