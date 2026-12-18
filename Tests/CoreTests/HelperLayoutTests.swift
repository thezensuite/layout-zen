import XCTest
import LayoutZenCore

final class HelperLayoutTests: XCTestCase {
    private let work = CGRect(x: -1619, y: -821, width: 1619, height: 797)

    func testAllSupportedCommandsFillTheRemainingWorkArea() throws {
        for bounds in [work, CGRect(x: 117, y: -103, width: 769, height: 1313)] {
            let screen = Display(bounds: bounds, work: bounds)
            for tile in Tile.allCases {
                let expected: Int
                switch tile {
                case .left, .right, .top, .bottom, .firstTwo, .lastTwo: expected = 2
                case .topLeft, .topRight, .bottomLeft, .bottomRight: expected = 4
                case .firstThird, .middleThird, .lastThird, .middleTwo: expected = 3
                default: expected = 0
                }
                XCTAssertEqual(HelperLayout.supports(tile), expected != 0)
                for gap: CGFloat in [0, 7, 32] {
                    for split: Split in [.half, .third, .twoThirds] {
                        let frame = tile.target(in: bounds, current: bounds, gap: gap, split: split) ?? bounds
                        let layout = HelperLayout(tile: tile, achieved: frame, display: screen, gap: gap)
                        if expected == 0 { XCTAssertNil(layout); continue }
                        let plan = try XCTUnwrap(layout, tile.rawValue)
                        XCTAssertEqual(plan.cells.count, expected)
                        XCTAssertEqual(plan.cells[plan.anchor], frame)
                        XCTAssertEqual(plan.cells.reduce(CGRect.null) { $0.union($1) }, bounds.insetBy(dx: gap, dy: gap))
                        for (i, cell) in plan.cells.enumerated() {
                            XCTAssertEqual(plan.occupied(by: cell), [i])
                            for other in plan.cells.dropFirst(i + 1) {
                                XCTAssertTrue(cell.maxX + gap <= other.minX || cell.maxY + gap <= other.minY)
                            }
                        }
                    }
                }
            }
        }
    }

    func testAchievedFrameControlsComplementAndRejectsBadSnaps() throws {
        let screen = Display(bounds: work, work: work)
        var frame = try XCTUnwrap(Tile.left.target(in: work, current: work, gap: 11))
        frame.size.width += 83
        let plan = try XCTUnwrap(HelperLayout(tile: .left, achieved: frame, display: screen, gap: 11))
        XCTAssertEqual(plan.cells[1].minX, frame.maxX + 11)
        for invalid in [CGRect.null, .infinite, .zero, work, frame.offsetBy(dx: 0, dy: 22)] {
            XCTAssertNil(HelperLayout(tile: .left, achieved: invalid, display: screen, gap: 11))
        }
    }

    func testSpanningWindowsAndStackedOcclusion() throws {
        let screen = Display(bounds: work, work: work)
        let frame = try XCTUnwrap(Tile.topLeft.target(in: work, current: work, gap: 7))
        let plan = try XCTUnwrap(HelperLayout(tile: .topLeft, achieved: frame, display: screen, gap: 7))
        let right = plan.cells[1].union(plan.cells[3])
        XCTAssertEqual(plan.occupied(by: right), [1, 3])
        XCTAssertTrue(plan.occupied(by: right.offsetBy(dx: -30, dy: 0)).isEmpty)
        XCTAssertTrue(HelperLayout.exposed(right, behind: [plan.cells[1]]))
        let halves = right.divided(atDistance: 200, from: .minYEdge)
        XCTAssertFalse(HelperLayout.exposed(right, behind: [halves.slice, halves.remainder]))
    }

    func testCardPackingKeepsNarrowSlotsScrollable() {
        let sizes = Array(repeating: CGSize(width: 800, height: 600), count: 18)
        for compact in [true, false] {
            let result = HelperCards.arrange(sizes: sizes, in: CGSize(width: 153, height: 360), compact: compact)
            XCTAssertEqual(result.frames.count, sizes.count)
            XCTAssertGreaterThan(result.height, 360)
            for frame in result.frames {
                XCTAssertTrue(frame.isUsable)
                XCTAssertGreaterThanOrEqual(frame.minX, 0)
                XCTAssertLessThanOrEqual(frame.maxX, 153)
                XCTAssertLessThanOrEqual(frame.maxY, result.height)
            }
        }
    }
}
