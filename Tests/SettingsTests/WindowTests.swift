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
            let issue = try state.arrange(tile, window: window, screens: [screen], gap: 0, cycle: true)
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
            XCTAssertThrowsError(try state.arrange(.next, window: a, screens: [screen], gap: 0, cycle: false)) {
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
                                      original: original, gap: 0, cycle: false)
        XCTAssertEqual(issue, .constrained)
        XCTAssertNil(try state.arrange(.restore, window: a, screens: [screen], gap: 0, cycle: false))
        XCTAssertEqual(a.rect, original)
    }
}
