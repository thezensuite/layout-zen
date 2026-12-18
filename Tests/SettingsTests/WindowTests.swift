import XCTest
import LayoutZenCore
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
        XCTAssertEqual(placements.last(a)?.command.tile, .left)
    }
}
