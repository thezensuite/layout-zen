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

    func testScreenEdgesAndCornerPriority() {
        let cases: [(CGFloat, CGFloat, Tile?)] = [
            (0, 0, .topLeft), (1440, 0, .topRight), (0, 792, .bottomLeft), (1440, 792, .bottomRight),
            (720, 3, .maximize), (0, 300, .left), (1436, 300, nil), (1437, 300, .right),
            (200, 790, .firstThird), (560, 790, .middleThird), (1200, 790, .lastThird),
            (300, 300, nil), (1441, 300, .right), (1442, 300, nil), (-1, 300, nil)
        ]
        for (x, y, expected) in cases {
            var path = SnapPath()
            path.update(CGPoint(x: area.minX+x, y: area.minY+y), screens: [Display(bounds: area, work: area)])
            XCTAssertEqual(path.tile, expected)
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

    func testRestoreAfterUnplugAndDockChange() {
        let saved = Arrangement(original: small, result: area, command: LayoutCommand(.left))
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

final class SnapTests: XCTestCase {
    private let wide = CGRect(x: -1200, y: 0, width: 1200, height: 900)
    private let tall = CGRect(x: 0, y: -300, width: 900, height: 1500)

    private func route(_ positions: [(Int, Int)], on area: CGRect, expected: [Tile?],
                       file: StaticString = #filePath, line: UInt = #line) {
        var path = SnapPath()
        let screen = Display(bounds: area, work: area.insetBy(dx: 0, dy: 22))
        let tiles = positions.map { x, y -> Tile? in
            path.update(CGPoint(x: area.minX + CGFloat(x), y: area.minY + CGFloat(y)), screens: [screen])
            XCTAssertEqual(path.screen, path.tile == nil ? nil : screen, file: file, line: line)
            return path.tile
        }
        XCTAssertEqual(tiles, expected, file: file, line: line)
    }

    func testCornerAndShortEdgeBoundaries() {
        route([(24, 25), (25, 25), (4, 26), (0, 150), (0, 151), (1199, 750), (1199, 874), (1199, 875)],
              on: wide, expected: [.topLeft, nil, .top, .top, .left, .bottom, .bottom, .bottomRight])
        route([(600, 5), (600, 4), (600, 895), (600, 896)], on: wide,
              expected: [nil, .maximize, nil, .middleThird])
    }

    func testSlidingThroughThirdsAndRelease() {
        route([(600, 900), (200, 899), (600, 899), (601, 899), (900, 899), (610, 899),
               (601, 820), (600, 899)], on: wide,
              expected: [.middleThird, .firstThird, .firstTwo, .firstTwo, .lastThird, .lastTwo, nil, .middleThird])
    }

    func testPortraitEdgesAndChangingSides() {
        route([(0, 50), (1, 250), (1, 740), (899, 740), (899, 1200), (899, 800), (899, 1390),
               (150, 1499), (740, 1499), (450, 0)], on: tall,
              expected: [.top, .firstThird, .firstTwo, .middleThird, .lastThird, .lastTwo, .bottom, .left, .right, .maximize])
    }

    func testRouteCannotCarryAcrossDisplays() {
        let screens = [wide, tall].map { Display(bounds: $0, work: $0) }
        var path = SnapPath()
        path.update(CGPoint(x: -200, y: 899), screens: screens)
        XCTAssertEqual(path.tile, .lastThird)
        path.update(CGPoint(x: 1, y: 400), screens: screens)
        XCTAssertEqual(path.tile, .middleThird)
    }

    func testPortraitThirdsMatchWorkArea() throws {
        let box = tall.insetBy(dx: 0, dy: 30)
        for (key, offset, height) in [(Tile.firstThird, 0, 480), (.middleThird, 480, 480), (.lastThird, 960, 480),
                                      (.firstTwo, 0, 960), (.middleTwo, 240, 960), (.lastTwo, 480, 960)] {
            XCTAssertEqual(key.target(in: box, current: box, gap: 0),
                           CGRect(x: 0, y: box.minY + CGFloat(offset), width: 900, height: CGFloat(height)))
        }
        let top = try XCTUnwrap(Tile.firstThird.target(in: box, current: box, gap: 9))
        let lower = try XCTUnwrap(Tile.lastTwo.target(in: box, current: box, gap: 9))
        XCTAssertEqual(lower.minY - top.maxY, 9)
        XCTAssertEqual(lower.maxY, box.maxY - 9)
    }
}

final class SizeTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 20, width: 1200, height: 900)
    private let window = CGRect(x: 660, y: 125, width: 500, height: 360)

    func testCenterTwoThirdsAndMaximizeHeight() {
        XCTAssertEqual(Tile.middleTwo.target(in: screen, current: window, gap: 0),
                       CGRect(x: 200, y: 20, width: 800, height: 900))
        XCTAssertEqual(Tile.maximizeHeight.target(in: screen, current: window, gap: 10),
                       CGRect(x: 660, y: 30, width: 500, height: 880))
    }

    func testIncrementAndPinnedEdges() throws {
        let grown = try XCTUnwrap(Tile.larger.target(in: screen, current: window, gap: 0))
        XCTAssertEqual(grown, window.insetBy(dx: -15, dy: -15))
        XCTAssertEqual(Tile.smaller.target(in: screen, current: grown, gap: 0), window)
        let right = try XCTUnwrap(Tile.right.target(in: screen, current: window, gap: 8))
        let smaller = try XCTUnwrap(Tile.smaller.target(in: screen, current: right, gap: 8))
        XCTAssertEqual(smaller.maxX, right.maxX)
        XCTAssertEqual(smaller.height, right.height)
        XCTAssertEqual(smaller.width, right.width - 30)
        XCTAssertEqual(Tile.smaller.target(in: screen, current: screen, gap: 0), screen.insetBy(dx: 15, dy: 15))
        let narrow = CGRect(x: 100, y: 120, width: 310, height: 250)
        XCTAssertEqual(Tile.smaller.target(in: screen, current: narrow, gap: 0), narrow)
    }
}
