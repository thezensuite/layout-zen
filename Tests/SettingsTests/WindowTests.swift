import XCTest
import LayoutZenCore
import ZenCompatibility
@testable import LayoutZenModule

private final class Fixture: ArrangedWindow {
    static func == (lhs: Fixture, rhs: Fixture) -> Bool { lhs === rhs }
    var rect = CGRect(x: 55, y: 150, width: 460, height: 320)
    var issue: WindowIssue?
    var minimumWidth: CGFloat = 0
    var writes = 0

    func validate() throws {
        if let issue { throw issue }
    }

    func frame() throws -> CGRect { rect }

    func apply(_ target: CGRect, current: CGRect) throws -> CGRect {
        XCTAssertEqual(current, rect)
        writes += 1
        rect = target
        rect.size.width = max(minimumWidth, target.width)
        return rect
    }
}

final class WindowTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private var screen: Display { Display(bounds: bounds, work: bounds.insetBy(dx: 0, dy: 20)) }

    func testWindowHistoriesAreIndependentAndRestoreIsConsumed() throws {
        let a = Fixture(), b = Fixture()
        var state = Placements<Fixture>()
        let initial = a.rect
        func run(_ tile: Tile, _ window: Fixture) throws {
            let issue = try state.arrange(tile, window: window, screens: [screen], gap: 0, mode: .sizes)
            XCTAssertNil(issue)
        }
        try run(.left, a)
        XCTAssertEqual(a.rect.width, 600)
        try run(.right, b)
        try run(.left, a)
        XCTAssertEqual(a.rect.width, 800)
        try run(.restore, a)
        XCTAssertEqual(a.rect, initial)
        XCTAssertEqual(b.rect.minX, 600)
        XCTAssertThrowsError(try run(.restore, a)) { XCTAssertEqual($0 as? WindowIssue, .missing) }
        try run(.restore, b)
        XCTAssertEqual(b.rect, initial)
    }

    func testHelperKeepsIndependentRestoreFramesWithoutStartingARepeat() throws {
        let a = Fixture(), b = Fixture()
        var state = Placements<Fixture>()
        let original = b.rect
        _ = try state.arrange(.left, window: a, screens: [screen], gap: 8, mode: .sizes)
        _ = try state.arrange(.bottom, window: b, screens: [screen], gap: 8, mode: .sizes)
        let beforePicker = b.rect
        b.rect = try XCTUnwrap(Tile.right.target(in: screen.work, current: b.rect, gap: 8))
        state.recordPlacement(b, original: beforePicker, result: b.rect)
        XCTAssertNil(state.last(b)?.command)
        let result = b.rect
        _ = try state.arrange(.right, window: b, screens: [screen], gap: 8, mode: .sizes)
        XCTAssertEqual(b.rect, result)
        _ = try state.arrange(.restore, window: b, screens: [screen], gap: 8, mode: .sizes)
        XCTAssertEqual(b.rect, original)
        XCTAssertEqual(state.last(a)?.result, a.rect)
    }

    func testNativeTileShortcutAndDropConfirmBeforeHelperAndRestore() throws {
        let work = CGRect(x: 0, y: 38, width: 1512, height: 944)
        let display = Display(bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), work: work)
        let native = CGRect(x: 7, y: 46, width: 745, height: 929)
        let target = CGRect(x: 0, y: 38, width: 756, height: 944)
        for drop in [true, false] {
            let window = Fixture()
            window.rect = drop ? work : native
            let original = window.rect
            var state = Placements<Fixture>()
            _ = try state.arrange(.left, window: window, screens: [display], destination: drop ? display : nil,
                                  gap: 0, mode: .stay, os: ZenOSVersion(15))
            let snap = try XCTUnwrap(state.snap(window))
            let check = try XCTUnwrap(snap.check)
            if drop {
                XCTAssertEqual(window.rect, target)
                window.rect = native
            } else {
                XCTAssertEqual(window.rect, CGRect(origin: target.origin, size: native.size))
            }
            for attempt in 0...3 {
                guard case .adjust(let next) = check.step(frame: window.rect, attempt: attempt) else { break }
                _ = try window.apply(next, current: window.rect)
            }
            let saved = try XCTUnwrap(state.confirmSnap(snap, frame: window.rect))
            XCTAssertEqual(saved.result, target)
            let plan = try XCTUnwrap(HelperLayout(tile: .left, achieved: saved.result, display: display, gap: 0))
            XCTAssertEqual(plan.cells[1], CGRect(x: 756, y: 38, width: 756, height: 944))
            XCTAssertNil(try state.arrange(.restore, window: window, screens: [display], gap: 0, mode: .stay))
            XCTAssertEqual(window.rect, original)
            XCTAssertNil(state.confirmSnap(snap, frame: target))
        }
    }

    func testDeniedOrStaleWindowAndMissingDisplayDoNotWrite() {
        let a = Fixture()
        var state = Placements<Fixture>()
        for error in [WindowIssue.permission, .focus, .fixed, .unavailable, .single] {
            a.issue = error == .single ? nil : error
            XCTAssertThrowsError(try state.arrange(.next, window: a, screens: [screen], gap: 0, mode: .stay)) {
                XCTAssertEqual($0 as? WindowIssue, error)
            }
        }
        XCTAssertEqual(a.writes, 0)
    }

    func testConstrainedDragRestoresFrameFromBeforeMouseDown() throws {
        var state = Placements<Fixture>()
        let a = Fixture()
        let original = a.rect
        a.rect.origin.x = 900
        a.minimumWidth = 450
        let issue = try state.arrange(.lastThird, window: a, screens: [screen], destination: screen,
                                      original: original, gap: 0, mode: .stay)
        XCTAssertEqual(issue, .constrained)
        XCTAssertNil(try state.arrange(.restore, window: a, screens: [screen], gap: 0, mode: .stay))
        XCTAssertEqual(a.rect, original)
    }
}

extension WindowTests {
    func testAdjacentDisplayWrapAndManualReset() throws {
        var state = Placements<Fixture>()
        let a = Fixture()
        let other = Display(bounds: bounds.offsetBy(dx: 1200, dy: 0), work: screen.work.offsetBy(dx: 1200, dy: 0))
        let initial = a.rect
        func right(_ screens: [Display]) throws {
            XCTAssertNil(try state.arrange(.right, window: a, screens: screens, gap: 0, mode: .adjacent))
        }
        try right([screen])
        try right([screen])
        XCTAssertEqual(a.writes, 1)
        for expected: CGFloat in [1200, 1800, 0, 600] {
            try right([screen, other])
            XCTAssertEqual(a.rect.minX, expected)
        }
        XCTAssertNil(try state.arrange(.restore, window: a, screens: [screen, other], gap: 0, mode: .adjacent))
        XCTAssertEqual(a.rect, initial)
        try right([screen])
        a.rect.origin.x -= 32
        let manual = a.rect
        try right([screen, other])
        XCTAssertEqual(a.rect.minX, 600)
        XCTAssertEqual(state.last(a)?.original, manual)
    }

    func testSizeCycleNeedsSameCommandAndUnmovedFrame() throws {
        var state = Placements<Fixture>()
        let a = Fixture()
        func press(_ tile: Tile) throws {
            XCTAssertNil(try state.arrange(tile, window: a, screens: [screen], gap: 0, mode: .sizes))
        }
        try press(.firstTwo)
        for width: CGFloat in [600, 800, 400, 600] {
            try press(.left)
            XCTAssertEqual(a.rect.width, width)
        }
        a.rect.origin.y += 10
        try press(.left)
        XCTAssertEqual(a.rect.width, 600)
        for width: CGFloat in [600, 800, 400] {
            try press(.bottomRight)
            XCTAssertEqual(a.rect.width, width)
            XCTAssertEqual(a.rect.height, 380)
            XCTAssertEqual(a.rect.maxX, 1200)
        }
        try press(.top)
        try press(.top)
        XCTAssertEqual(a.rect.height, 507)
        XCTAssertEqual(a.rect.width, 1200)
    }

    func testThirdsAdvanceAndExplicitDropAlwaysWins() throws {
        var state = Placements<Fixture>()
        let a = Fixture()
        for (key, origins) in [(Tile.firstThird, [0, 400, 800, 0]), (.lastThird, [800, 400, 0, 800]),
                               (.firstTwo, [0, 400, 0]), (.lastTwo, [400, 0, 400])] {
            for x in origins {
                XCTAssertNil(try state.arrange(key, window: a, screens: [screen], gap: 0, mode: .adjacent))
                XCTAssertEqual(a.rect.minX, CGFloat(x))
            }
        }
        XCTAssertNil(try state.arrange(.lastTwo, window: a, screens: [screen], destination: screen, gap: 0, mode: .sizes))
        XCTAssertNil(try state.arrange(.lastTwo, window: a, screens: [screen], gap: 0, mode: .stay))
        XCTAssertEqual(a.rect.minX, 400)
    }

    func testPullAwayRestoresSizeOnceAndPreservesRightGrab() throws {
        var state = Placements<Fixture>()
        let a = Fixture()
        let original = a.rect
        XCTAssertNil(try state.arrange(.maximize, window: a, screens: [screen], gap: 0, mode: .adjacent))
        let intent = DragIntent(original: a.rect, start: CGPoint(x: 1090, y: 35))
        a.rect.origin = CGPoint(x: -110, y: 110)
        try state.detach(a, intent: intent, whileActive: { false })
        XCTAssertEqual(a.writes, 1)
        a.issue = .permission
        XCTAssertThrowsError(try state.detach(a, intent: intent, whileActive: { true }))
        a.issue = nil
        try state.detach(a, intent: intent, whileActive: { true })
        XCTAssertEqual(a.rect.size, original.size)
        XCTAssertEqual(a.rect.minY, 110)
        XCTAssertEqual(a.rect.maxX, 1012)
        XCTAssertNil(state.last(a))
        try state.detach(a, intent: intent, whileActive: { true })
        XCTAssertEqual(a.writes, 2)
        XCTAssertNil(try state.arrange(.firstTwo, window: a, screens: [screen], destination: screen,
                                      original: original, gap: 0, mode: .stay))
        XCTAssertNil(try state.arrange(.restore, window: a, screens: [screen], gap: 0, mode: .adjacent))
        XCTAssertEqual(a.rect, original)
    }
}

extension WindowTests {
    private func topDrag(_ window: Fixture) throws -> Placements<Fixture> {
        var placements = Placements<Fixture>()
        window.rect = CGRect(x: 170, y: 476, width: 570, height: 424)
        let original = window.rect
        window.rect.origin = CGPoint(x: 700, y: 30)
        XCTAssertNil(try placements.arrange(.maximize, window: window, screens: [desktop], destination: desktop,
                                             original: original, gap: 0, mode: .stay, now: 10))
        return placements
    }

    private var desktop: Display {
        Display(bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                work: CGRect(x: 0, y: 30, width: 1920, height: 1050))
    }

    func testTopDragRestoreKeepsOriginalWhenNativeTilingWinsLate() throws {
        let a = Fixture()
        var placements = try topDrag(a)
        let initial = try XCTUnwrap(placements.last(a)).original
        XCTAssertNil(try placements.arrange(.restore, window: a, screens: [desktop], gap: 0, mode: .stay, now: 10.55))
        XCTAssertEqual(a.rect, initial)
        // The first AX read agreed with Restore. A later native frame overwrites it.
        a.rect = desktop.work
        XCTAssertEqual(placements.last(a)?.original, initial)
        XCTAssertEqual(try XCTUnwrap(placements.restoreDelay), 0.55, accuracy: 0.01)
        XCTAssertNil(try placements.verifyRestore(retry: true) { true })
        XCTAssertEqual(a.rect, initial)
        XCTAssertNotNil(placements.last(a))
        XCTAssertNil(try placements.verifyRestore(retry: false) { true })
        XCTAssertNil(placements.last(a))
        XCTAssertNil(placements.restoreDelay)
    }

    func testTopDragRestoreCanBeRetriedAndLateRestoreConsumesOnlyOnce() throws {
        let a = Fixture()
        var placements = try topDrag(a)
        let initial = try XCTUnwrap(placements.last(a)).original
        XCTAssertNil(try placements.arrange(.restore, window: a, screens: [desktop], gap: 0, mode: .stay, now: 10.55))
        XCTAssertNil(try placements.verifyRestore(retry: true) { true })
        a.rect = desktop.work
        XCTAssertEqual(try placements.verifyRestore(retry: false) { true }, .constrained)
        XCTAssertEqual(placements.last(a)?.original, initial)
        XCTAssertNil(try placements.arrange(.restore, window: a, screens: [desktop], gap: 0, mode: .stay, now: 12.55))
        XCTAssertEqual(a.rect, initial)
        XCTAssertNil(placements.last(a))
        XCTAssertNil(placements.restoreDelay)
    }

    func testPendingRestoreRespectsManualMovesCancellationAndFocusLoss() throws {
        let a = Fixture()
        var placements = try topDrag(a)
        XCTAssertNil(try placements.arrange(.restore, window: a, screens: [desktop], gap: 0, mode: .stay, now: 10.55))
        let writes = a.writes
        a.rect = desktop.work
        XCTAssertNil(try placements.verifyRestore(retry: true) { false })
        a.issue = .focus
        XCTAssertThrowsError(try placements.verifyRestore(retry: true) { true })
        a.issue = nil
        a.rect = CGRect(x: 400, y: 130, width: 580, height: 420)
        XCTAssertNil(try placements.verifyRestore(retry: true) { true })
        XCTAssertEqual(a.writes, writes)
        XCTAssertNil(try placements.arrange(.left, window: a, screens: [desktop], gap: 0, mode: .stay))
        XCTAssertNil(placements.restoreDelay)
        XCTAssertNil(try placements.verifyRestore(retry: false) { true })
        XCTAssertEqual(placements.last(a)?.command?.tile, .left)
    }
}

extension WindowTests {
    func testFarRightPullDuringMotionAndAtPause() throws {
        // Window positions and grip offsets from the macOS 27 report, in AX coordinates.
        for (start, edge) in [(916, 1057), (928, 1050), (916, 1046), (928, 1053), (916, 1061)] {
            let a = Fixture()
            a.rect = CGRect(x: 170, y: 476, width: 570, height: 424)
            let size = a.rect.size
            var state = Placements<Fixture>()
            XCTAssertNil(try state.arrange(.left, window: a, screens: [desktop], gap: 0, mode: .stay))
            let intent = DragIntent(original: a.rect, start: CGPoint(x: start, y: 44))
            a.rect.origin = CGPoint(x: 40, y: 110)
            let grip = try XCTUnwrap(state.detach(a, intent: intent, pointer: { CGPoint(x: 1000, y: 124) },
                                                 whileActive: { true }))
            XCTAssertEqual(a.rect.maxX, 1032)
            // AppKit continues moving the resized window after the initial AX placement.
            a.rect.origin = CGPoint(x: edge - 600, y: 170)
            let moving = CGPoint(x: 1030, y: 184)
            try grip.correct(pointer: { moving }, whileActive: { true })
            XCTAssertTrue(a.rect.contains(moving))
            a.rect.origin = CGPoint(x: edge - 570, y: 206)
            let pointer = CGPoint(x: 1060, y: 220)
            try grip.correct(pointer: { pointer }, whileActive: { true })
            XCTAssertTrue(a.rect.contains(pointer))
            XCTAssertEqual(a.rect.maxX - pointer.x, 32)
            XCTAssertEqual(a.rect.minY, 206)
            XCTAssertEqual(a.rect.size, size)
            let writes = a.writes
            try grip.correct(pointer: { pointer }, whileActive: { true })
            XCTAssertEqual(a.writes, writes)
        }
    }

    func testReleaseAfterTheFirstResizeFinishesOnlyTheCurrentGesture() {
        let release = DragRelease()
        let end = CGPoint(x: 1060, y: 220)
        XCTAssertTrue(release.canFinish(10, current: 10, held: true))
        XCTAssertFalse(release.canFinish(10, current: 10, held: false)) // Cancel without mouse-up.
        XCTAssertNil(release.point(for: 10))
        release.finish(10, at: end)
        XCTAssertTrue(release.canFinish(10, current: 10, held: false))
        XCTAssertEqual(release.point(for: 10), end)
        XCTAssertNil(release.point(for: 11))
        XCTAssertFalse(release.canFinish(10, current: 11, held: false))
        XCTAssertFalse(release.canFinish(10, current: 11, held: true))
        XCTAssertFalse(release.canFinish(11, current: 11, held: false))
    }

    func testReleaseBeforeFirstAccessibilityMoveNeedsRealWindowMotion() throws {
        let a = Fixture()
        a.rect = CGRect(x: 170, y: 476, width: 570, height: 424)
        var state = Placements<Fixture>()
        XCTAssertNil(try state.arrange(.left, window: a, screens: [desktop], gap: 0, mode: .stay))
        let intent = DragIntent(original: a.rect, start: CGPoint(x: 120, y: 44))
        let end = CGPoint(x: 1060, y: 220)
        let writes = a.writes
        func retry(active: Bool = true) throws {
            try state.detach(a, intent: intent, pointer: { end }, confirmMovementAt: end, whileActive: { active })
        }
        try retry() // Selecting text leaves the window in place.
        a.rect.origin.x = 1400
        a.rect.size.width += 8
        try retry() // A resize is not a pull.
        a.rect.size.width -= 8
        try retry(active: false)
        a.issue = .focus
        XCTAssertThrowsError(try retry())
        XCTAssertEqual(a.writes, writes)
        a.issue = nil
        try retry()
        XCTAssertEqual(a.rect, CGRect(x: 940, y: 206, width: 570, height: 424))
        try retry()
        XCTAssertEqual(a.writes, writes + 1)
    }

    func testVerticalSlipWithAStableHorizontalGrip() throws {
        let pointer = CGPoint(x: 1060, y: 220)
        for startX: CGFloat in [916, 928] {
            for startY: CGFloat in [38, 44, 51] {
                let a = Fixture()
                a.rect = CGRect(x: 170, y: 476, width: 570, height: 424)
                var state = Placements<Fixture>()
                XCTAssertNil(try state.arrange(.left, window: a, screens: [desktop], gap: 0, mode: .stay))
                let intent = DragIntent(original: a.rect, start: CGPoint(x: startX, y: startY))
                let expectedY = pointer.y - (startY - a.rect.minY)
                // A fast release can be the first sample that actually restores the size.
                a.rect.origin = CGPoint(x: 120, y: 248)
                let grip = try XCTUnwrap(state.detach(a, intent: intent, pointer: { pointer }, whileActive: { true }))
                let expected = CGRect(x: 522, y: expectedY, width: 570, height: 424)
                XCTAssertEqual(a.rect, expected)
                // Reported miss, then real drags that landed in the document body,
                // plus an overshoot in the other direction.
                for slippedY: CGFloat in [248, 127, 165, pointer.y - 424, -260] {
                    a.rect.origin.y = slippedY
                    try grip.correct(pointer: { pointer }, whileActive: { true })
                    XCTAssertEqual(a.rect, expected)
                    XCTAssertTrue(a.rect.contains(pointer))
                    let writes = a.writes
                    try grip.correct(pointer: { pointer }, whileActive: { true })
                    XCTAssertEqual(a.writes, writes)
                }
                // Preserve a safe horizontal position, even when y still needs correction.
                a.rect.origin = CGPoint(x: 523, y: 248)
                var active = true
                try grip.correct(pointer: { active = false; return pointer }, whileActive: { active })
                XCTAssertEqual(a.rect.minY, 248)
                try grip.correct(pointer: { pointer }, whileActive: { true })
                XCTAssertEqual(a.rect.minY, expectedY)
                XCTAssertEqual(a.rect.minX, 523)
                a.rect.origin.y += 2
                let writes = a.writes
                try grip.correct(pointer: { pointer }, whileActive: { true })
                XCTAssertEqual(a.writes, writes)
                a.rect.origin = CGPoint(x: 546, y: 127)
                try grip.correct(pointer: { pointer }, whileActive: { true })
                XCTAssertEqual(a.rect, expected)
            }
        }
    }

    func testLeftAndMiddleGrabsSurviveFastMotionAndLeaveCancelledOrResizedWindowsAlone() throws {
        for x: CGFloat in [120, 480, 928] {
            let a = Fixture()
            a.rect = CGRect(x: 170, y: 476, width: 570, height: 424)
            var state = Placements<Fixture>()
            XCTAssertNil(try state.arrange(.left, window: a, screens: [desktop], gap: 0, mode: .stay))
            let intent = DragIntent(original: a.rect, start: CGPoint(x: x, y: 44))
            a.rect.origin = CGPoint(x: 40, y: 110)
            let grip = try state.detach(a, intent: intent, pointer: { CGPoint(x: x + 75, y: 124) },
                                        whileActive: { true })
            let follow = try XCTUnwrap(grip)
            if x <= 480 {
                XCTAssertEqual(a.rect.minX, 75)
                let end = CGPoint(x: 1060, y: 220)
                // macOS 27 left-grab control: AppKit kept the origin from an earlier sample.
                a.rect.origin = CGPoint(x: 444, y: 107)
                try follow.correct(pointer: { end }, whileActive: { true })
                XCTAssertEqual(a.rect.minX, end.x - x)
                XCTAssertEqual(a.rect.minY, end.y - 14)
                XCTAssertTrue(a.rect.contains(end))
            }
            let writes = a.writes
            let point = CGPoint(x: a.rect.maxX + 5, y: 124)
            try follow.correct(pointer: { point }, whileActive: { false })
            a.issue = .permission
            XCTAssertThrowsError(try follow.correct(pointer: { point }, whileActive: { true }))
            a.issue = nil
            a.rect.size.width -= 20
            try follow.correct(pointer: { point }, whileActive: { true })
            XCTAssertEqual(a.writes, writes)
        }
    }
}

extension WindowTests {
    func testToggleReturnsToSplitAndExplicitRestoreStillGoesHome() throws {
        let a = Fixture(), b = Fixture(), initial = a.rect
        var state = Placements<Fixture>()
        func run(_ action: Tile, _ window: Fixture, toggle: Bool = false) throws {
            let issue = try state.arrange(action, window: window, screens: [screen], gap: 8,
                                          mode: .sizes, toggleMaximize: toggle)
            XCTAssertNil(issue)
        }
        try run(.left, a)
        try run(.left, a)
        let split = a.rect
        try run(.right, b)
        let neighbor = b.rect
        try run(.maximize, a)
        try run(.maximize, a)
        XCTAssertEqual(a.rect, screen.work.insetBy(dx: 8, dy: 8))
        try run(.maximize, a, toggle: true)
        XCTAssertEqual(a.rect, split)
        XCTAssertEqual(state.last(a)?.command?.tile, .left)
        XCTAssertEqual(state.last(a)?.command?.split, .twoThirds)
        XCTAssertEqual(b.rect, neighbor)
        try run(.maximize, a, toggle: true)
        try run(.restore, a)
        XCTAssertEqual(a.rect, initial)
        XCTAssertEqual(b.rect, neighbor)
        try run(.restore, b)
        XCTAssertEqual(b.rect, initial)
    }

    func testHelperPlacementAndManualMoveAreDifferentReturnPoints() throws {
        let window = Fixture(), original = window.rect
        var state = Placements<Fixture>()
        window.rect = try XCTUnwrap(Tile.right.target(in: screen.work, current: window.rect, gap: 0))
        let half = window.rect
        state.recordPlacement(window, original: original, result: half)
        func toggle() throws {
            XCTAssertNil(try state.arrange(.maximize, window: window, screens: [screen], gap: 0,
                                           mode: .adjacent, toggleMaximize: true))
        }
        try toggle()
        try toggle()
        XCTAssertEqual(window.rect, half)
        XCTAssertNil(state.last(window)?.command)
        XCTAssertNil(try state.arrange(.restore, window: window, screens: [screen], gap: 0, mode: .stay))
        XCTAssertEqual(window.rect, original)
        try toggle()
        let manual = CGRect(x: 141, y: 123, width: 700, height: 450)
        window.rect = manual
        try toggle()
        XCTAssertEqual(window.rect, screen.work)
        try toggle()
        XCTAssertEqual(window.rect, manual)
        XCTAssertNil(state.last(window))
    }

    func testDragMaximizeRestoresPreDragSplitAfterLateNativeFill() throws {
        let window = Fixture(), original = window.rect
        var state = Placements<Fixture>()
        XCTAssertNil(try state.arrange(.left, window: window, screens: [desktop], gap: 0, mode: .stay))
        let half = window.rect
        let prior = try XCTUnwrap(state.last(window))
        let intent = DragIntent(original: half, start: CGPoint(x: 300, y: 45))
        window.rect.origin.x += 60
        try state.detach(window, intent: intent, whileActive: { true })
        XCTAssertNil(state.last(window))
        XCTAssertNil(try state.arrange(.maximize, window: window, screens: [desktop], destination: desktop,
                                        original: half, prior: prior, gap: 0, mode: .stay, now: 10))
        XCTAssertNil(try state.arrange(.maximize, window: window, screens: [desktop], gap: 0, mode: .stay,
                                        now: 10.5, toggleMaximize: true))
        XCTAssertEqual(window.rect, half)
        window.rect = desktop.work
        XCTAssertNil(try state.verifyRestore(retry: true) { true })
        XCTAssertNil(try state.verifyRestore(retry: false) { true })
        XCTAssertEqual(window.rect, half)
        XCTAssertNil(try state.arrange(.restore, window: window, screens: [desktop], gap: 0, mode: .stay))
        XCTAssertEqual(window.rect, original)
    }

    func testManualFillAfterNativeDropSettlesStartsANewSequence() throws {
        let window = Fixture()
        var state = Placements<Fixture>()
        XCTAssertNil(try state.arrange(.maximize, window: window, screens: [desktop], destination: desktop,
                                        gap: 8, mode: .stay, now: 10))
        window.rect = desktop.work
        XCTAssertNil(try state.arrange(.maximize, window: window, screens: [desktop], gap: 8, mode: .stay,
                                        now: 15, toggleMaximize: true))
        XCTAssertEqual(window.rect, desktop.work.insetBy(dx: 8, dy: 8))
        XCTAssertNil(try state.arrange(.maximize, window: window, screens: [desktop], gap: 8, mode: .stay,
                                        now: 16, toggleMaximize: true))
        XCTAssertEqual(window.rect, desktop.work)
    }

    func testCancelledMaximizeWritesNothingAndKeepsHistory() throws {
        let window = Fixture()
        var state = Placements<Fixture>()
        XCTAssertNil(try state.arrange(.topRight, window: window, screens: [screen], gap: 0, mode: .stay))
        let split = window.rect
        XCTAssertThrowsError(try state.arrange(.maximize, window: window, screens: [screen], gap: 0,
                                                mode: .stay, whileActive: { false }))
        XCTAssertEqual(window.writes, 1)
        XCTAssertEqual(window.rect, split)
        XCTAssertEqual(state.last(window)?.command?.tile, .topRight)
    }
}

extension WindowTests {
    private func group(_ a: Fixture, _ b: Fixture, gap: CGFloat = 8) -> [WindowMove<Fixture>] {
        zip([a, b], Tile.leftAndRight.groupTargets(in: screen.work, gap: gap))
            .map { WindowMove(window: $0, original: $0.rect, target: $1) }
    }

    func testPairThenAdjacentResizeThenRestoreEachOriginal() throws {
        let a = Fixture(), b = Fixture()
        b.rect.origin.x = 629
        let originals = [a.rect, b.rect]
        var state = Placements<Fixture>()
        let pair = group(a, b)
        try state.applyBatch(pair, check: { try $0.validate() }) { try $0.apply($1, current: $2) }
        XCTAssertEqual(a.rect, pair[0].target)
        XCTAssertEqual(b.rect, pair[1].target)
        XCTAssertEqual(state.last(a)?.original, originals[0])
        XCTAssertEqual(state.last(b)?.original, originals[1])
        for action in [Tile.larger, .larger, .smaller] {
            let original = a.rect
            XCTAssertNil(try state.arrange(action, window: a, screens: [screen], gap: 8, mode: .stay))
            let resize = try XCTUnwrap(AdjacentResize(original: original, result: a.rect, work: screen.work, gap: 8))
            let next = try XCTUnwrap(resize.targets([b.rect])[0])
            let move = WindowMove(window: b, original: b.rect, target: next)
            try state.applyBatch([move], check: { try $0.validate() }) { try $0.apply($1, current: $2) }
            XCTAssertEqual(b.rect.minX, a.rect.maxX + 8)
        }
        let right = b.rect
        XCTAssertNil(try state.arrange(.restore, window: a, screens: [screen], gap: 8, mode: .stay))
        XCTAssertEqual(a.rect, originals[0])
        XCTAssertEqual(b.rect, right)
        XCTAssertNil(try state.arrange(.restore, window: b, screens: [screen], gap: 8, mode: .stay))
        XCTAssertEqual(b.rect, originals[1])
    }

    func testBatchPreflightRejectsMissingPermissionStaleOrFixedBeforeMovingAnything() {
        for failure in [WindowIssue.permission, .fixed, .unavailable, .focus] {
            let a = Fixture(), b = Fixture(), moves = group(a, b)
            var state = Placements<Fixture>()
            if failure == .focus { b.rect.origin.y += 1 } else { b.issue = failure }
            XCTAssertThrowsError(try state.applyBatch(moves, check: { try $0.validate() }) {
                try $0.apply($1, current: $2)
            }) { XCTAssertEqual($0 as? WindowIssue, failure) }
            XCTAssertEqual(a.writes + b.writes, 0)
            XCTAssertNil(state.last(a))
        }
    }

    func testBatchRestoresEarlierWritesOnMinimumSizeOrPartialWrite() throws {
        for partial in [false, true] {
            let a = Fixture(), b = Fixture()
            var state = Placements<Fixture>()
            XCTAssertNil(try state.arrange(.top, window: a, screens: [screen], gap: 8, mode: .stay))
            let pair = group(a, b)
            var fail = true
            XCTAssertThrowsError(try state.applyBatch(pair, check: { try $0.validate() }) { window, target, current in
                if window == b, fail {
                    fail = false
                    if partial {
                        b.rect.size = target.size
                        throw WindowIssue.unavailable
                    }
                    b.minimumWidth = 800
                    defer { b.minimumWidth = 0 }
                    return try b.apply(target, current: current)
                }
                return try window.apply(target, current: current)
            }) { XCTAssertEqual($0 as? WindowIssue, partial ? .unavailable : .constrained) }
            XCTAssertEqual(a.rect, pair[0].original)
            XCTAssertEqual(b.rect, pair[1].original)
            XCTAssertEqual(state.last(a)?.command?.tile, .top)
            XCTAssertNil(state.last(b))
        }
    }

    func testCancelledBatchNeverOverwritesSubsequentInput() {
        let a = Fixture(), b = Fixture()
        var state = Placements<Fixture>()
        let pair = group(a, b)
        var active = true
        XCTAssertThrowsError(try state.applyBatch(pair, check: { _ in
            if !active { throw WindowIssue.focus }
        }) { window, target, current in
            let final = try window.apply(target, current: current)
            active = false
            return final
        })
        XCTAssertEqual(a.writes, 1)
        XCTAssertEqual(b.writes, 0)
        XCTAssertEqual(state.last(a)?.original, pair[0].original)
    }
}
