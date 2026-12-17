import CoreGraphics
import XCTest
import LayoutZenCore

final class LayoutTests: XCTestCase {
    let area = CGRect(x: -1460, y: -810, width: 1441, height: 793)
    let small = CGRect(x: -1120, y: -621, width: 514, height: 400)

    func testGridHasSingleInteriorGapsEvenAtOddResolutions() throws {
        for width in [801, 1280, 1441, 3440] {
            let box = CGRect(x: -690, y: 24, width: CGFloat(width), height: 741)
            for gap: CGFloat in [0, 1, 7, 32] {
                func frame(_ tile: Tile) throws -> CGRect {
                    try XCTUnwrap(tile.target(in: box, current: small, gap: gap))
                }
                for row in [[Tile.left, .right], [.topLeft, .topRight], [.bottomLeft, .bottomRight],
                            [.firstThird, .middleThird, .lastThird], [.firstTwo, .lastThird], [.firstThird, .lastTwo]] {
                    let tiles = try row.map(frame)
                    XCTAssertEqual(tiles.first?.minX, box.minX + gap)
                    XCTAssertEqual(tiles.last?.maxX, box.maxX - gap)
                    for (l, r) in zip(tiles, tiles.dropFirst()) { XCTAssertEqual(r.minX-l.maxX, gap) }
                }
                XCTAssertEqual(try frame(.bottomLeft).minY - frame(.topLeft).maxY, gap)
                XCTAssertEqual(try frame(.bottom).minY - frame(.top).maxY, gap)
                XCTAssertEqual(try frame(.maximize), box.insetBy(dx: gap, dy: gap))
                for action in Tile.allCases {
                    if let target = action.target(in: box, current: small, gap: gap) {
                        XCTAssertTrue(box.contains(target))
                        XCTAssertFalse(target.isEmpty)
                    }
                }
            }
        }
    }

    func testCenterDoesNotEnlargeAndFitsOversizedWindows() throws {
        let centered = try XCTUnwrap(Tile.center.target(in: area, current: small, gap: 8))
        XCTAssertEqual(centered.size, small.size)
        XCTAssertEqual(centered.midX, area.midX, accuracy: 0.5)
        XCTAssertEqual(centered.midY, area.midY, accuracy: 0.5)
        XCTAssertEqual(Tile.center.target(in: area, current: area, gap: 8), area.insetBy(dx: 8, dy: 8))
    }

    func testRepeatedShortcuts() {
        for (tile, two, one) in [(Tile.left, Tile.firstTwo, Tile.firstThird), (.right, .lastTwo, .lastThird)] {
            XCTAssertEqual(tile.cycled(after: nil), tile)
            XCTAssertEqual(tile.cycled(after: tile), two)
            XCTAssertEqual(tile.cycled(after: two), one)
            XCTAssertEqual(tile.cycled(after: one), tile)
            XCTAssertEqual(tile.cycled(after: .maximize), tile)
        }
    }

    func testScreenEdgesAndCornerPriority() {
        let cases: [(CGFloat, CGFloat, Tile?)] = [
            (0, 0, .topLeft), (1440, 0, .topRight), (0, 792, .bottomLeft), (1440, 792, .bottomRight),
            (720, 3, .maximize), (0, 300, .left), (1436, 300, .right),
            (200, 790, .firstThird), (560, 790, .middleThird), (1200, 790, .lastThird),
            (300, 300, nil), (1441, 300, nil), (-1, 300, nil)
        ]
        for (x, y, expected) in cases {
            XCTAssertEqual(Tile.edge(at: CGPoint(x: area.minX+x, y: area.minY+y), screen: area), expected)
        }
    }

    func testDisplayWrapAndNegativeOrigins() {
        let left = Display(bounds: area, work: area.insetBy(dx: 8, dy: 10))
        let other = CGRect(x: 0, y: 25, width: 480, height: 810)
        let right = Display(bounds: other, work: other)
        XCTAssertNil(left.neighbor(in: [left], forward: true))
        XCTAssertEqual(right.neighbor(in: [left, right], forward: true), left)
        XCTAssertEqual(left.neighbor(in: [left, right], forward: false), right)
        XCTAssertEqual(Display.containing(small, in: [left, right]), left)
        XCTAssertNil(Display.containing(CGRect(x: 5000, y: 5000, width: 100, height: 30), in: [left, right]))
        let moved = left.moved(small, to: right)
        XCTAssertTrue(other.contains(moved))
        XCTAssertEqual(moved.width, 480)
        XCTAssertEqual(moved.height, small.height)
        XCTAssertEqual(Display.flip(Display.flip(area, height: 900), height: 900), area)
    }

    func testDragRequiresWindowMotion() {
        let gesture = DragIntent(original: small, start: CGPoint(x: 110, y: 140))
        let pointer = CGPoint(x: 0, y: 0)
        XCTAssertFalse(gesture.movedWindow(small, pointer: pointer))
        XCTAssertFalse(gesture.movedWindow(small.insetBy(dx: 20, dy: 10), pointer: pointer))
        XCTAssertFalse(gesture.movedWindow(small.offsetBy(dx: 1, dy: 1), pointer: pointer))
        XCTAssertTrue(gesture.movedWindow(small.offsetBy(dx: 30, dy: 80), pointer: pointer))
    }

    func testCycleExpiresAndManualMovementResetsBaseline() {
        let first = Arrangement(original: small, result: area, action: .left, timestamp: 21)
        XCTAssertEqual(first.repeatKey(.left, frame: area, now: 22), .firstTwo)
        XCTAssertEqual(first.repeatKey(.left, frame: area, now: 22.5), .left)
        XCTAssertEqual(first.baseline(before: area), small)
        let manual = area.offsetBy(dx: -2, dy: 5)
        XCTAssertEqual(first.repeatKey(.left, frame: manual, now: 22), .left)
        XCTAssertEqual(first.baseline(before: manual), manual)
    }

    func testRestoreAfterUnplugAndDockChange() {
        let saved = Arrangement(original: small, result: area, action: .left, timestamp: 50)
        let current = Display(bounds: area, work: area)
        let external = Display(bounds: CGRect(x: 0, y: 0, width: 900, height: 700),
                               work: CGRect(x: 0, y: 20, width: 900, height: 600))
        XCTAssertEqual(saved.restored(on: [external, current], fallback: external), small)
        let recovered = saved.restored(on: [external], fallback: external)
        XCTAssertTrue(external.work.contains(recovered))
        XCTAssertEqual(recovered.size, small.size)
        let changed = Display(bounds: area, work: area.insetBy(dx: 360, dy: 230))
        XCTAssertTrue(changed.work.contains(saved.restored(on: [changed], fallback: changed)))
    }
}
