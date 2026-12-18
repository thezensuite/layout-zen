import CoreGraphics
import XCTest
import LayoutZenCore

final class RepeatTests: XCTestCase {
    private func screen(_ x: CGFloat, _ y: CGFloat, width: CGFloat = 1200, height: CGFloat = 900) -> Display {
        let rect = CGRect(x: x, y: y, width: width, height: height)
        return Display(bounds: rect, work: rect)
    }

    func testStackedDisplaysUseFacingHalvesAndHorizontalOverlap() {
        let main = screen(0, 0), above = screen(0, -900), side = screen(1200, 0)
        let screens = Display.ordered([side, main, above])
        XCTAssertEqual(screens, [above, main, side])
        let top = LayoutCommand(.top)
        let moved = top.repeated(.top, mode: .adjacent, on: main, among: screens)
        XCTAssertEqual(moved.0, LayoutCommand(.bottom))
        XCTAssertEqual(moved.1, above)
        XCTAssertEqual(top.repeated(.top, mode: .adjacent, on: above, among: screens).1, main)
        XCTAssertEqual(top.repeated(.top, mode: .adjacent, on: side, among: screens).1, side)
        XCTAssertEqual(top.repeated(.top, mode: .adjacentThenSizes, on: above, among: screens).0.split, .twoThirds)
    }

    func testRepeatPoliciesAtDisplayBoundary() {
        let first = screen(0, 0), second = screen(1200, 0)
        let screens = [first, second]
        let left = LayoutCommand(.left)
        let across = left.repeated(.left, mode: .adjacentThenSizes, on: second, among: screens)
        XCTAssertEqual(across.0.tile, .right)
        XCTAssertEqual(across.1, first)
        let limit = left.repeated(.left, mode: .adjacentThenSizes, on: first, among: screens)
        XCTAssertEqual(limit.0.split, .twoThirds)
        XCTAssertEqual(limit.1, first)
        let switched = left.repeated(.left, mode: .opposite, on: first, among: screens)
        XCTAssertEqual(switched.0.tile, .right)
        XCTAssertEqual(switched.1, first)
        XCTAssertEqual(switched.0.repeated(.left, mode: .opposite, on: first, among: screens).0, left)
        let cycle = left.repeated(.left, mode: .displays, on: first, among: screens)
        XCTAssertEqual(cycle.0.tile, .left)
        XCTAssertEqual(cycle.1, second)
        XCTAssertEqual(LayoutCommand(.larger).repeated(.larger, mode: .displays, on: first, among: screens).1, first)
        XCTAssertEqual(left.repeated(.left, mode: .stay, on: first, among: screens).1, first)
    }

    func testCornerOrderAndSizeCycleAreIndependent() {
        let main = screen(0, 0)
        var command = LayoutCommand(.topLeft)
        for expected in [Tile.topRight, .bottomLeft, .bottomRight, .topLeft] {
            command = command.repeated(.topLeft, mode: .corners, on: main, among: [main]).0
            XCTAssertEqual(command.tile, expected)
            XCTAssertEqual(command.split, .half)
        }
        let repeated = LayoutCommand(.bottom).repeated(.bottom, mode: .corners, on: main, among: [main])
        XCTAssertEqual(repeated.0.split, .twoThirds)
    }

    func testDisplayTransferKeepsPinnedEdgesAndChangesOrientation() {
        let main = screen(0, 0), other = screen(1200, 0, width: 1800, height: 1000)
        let portrait = screen(-900, 0, width: 900, height: 1500)
        let half = CGRect(x: 0, y: 0, width: 600, height: 900)
        XCTAssertEqual(main.moved(half, to: other), CGRect(x: 1200, y: 0, width: 600, height: 1000))
        XCTAssertEqual(main.moved(half, to: portrait), CGRect(x: -900, y: 300, width: 600, height: 900))
        XCTAssertEqual(main.moved(main.work.insetBy(dx: 9, dy: 9), to: other, gap: 9),
                       other.work.insetBy(dx: 9, dy: 9))
        let floating = CGRect(x: 180, y: 300, width: 240, height: 300)
        XCTAssertEqual(main.moved(floating, to: other), CGRect(x: 1530, y: 350, width: 240, height: 300))
    }
}
