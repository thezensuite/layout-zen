import XCTest
import LayoutZenCore

final class MultipleWindowTests: XCTestCase {
    private let work = CGRect(x: 0, y: 0, width: 1200, height: 800)

    func testEveryLayoutTilesOddDisplaysWithExactlyOneGap() throws {
        let counts: [Tile: Int] = [.leftAndRight: 2, .topAndBottom: 2, .leftAndQuarters: 3, .rightAndQuarters: 3,
                                   .cornerTiles: 4, .thirdsTiles: 3, .fourthsTiles: 4, .sixthsTiles: 6]
        XCTAssertEqual(Set(Tile.multipleWindows), Set(counts.keys))
        for area in [CGRect(x: -1751, y: -702, width: 1751, height: 791),
                     CGRect(x: 1120, y: 42, width: 903, height: 1511)] {
            for gap: CGFloat in [0, 1, 7, 32] {
                for (tile, count) in counts {
                    let cells = tile.groupTargets(in: area, gap: gap)
                    XCTAssertEqual(cells.count, count, tile.title)
                    XCTAssertNil(tile.target(in: area, current: area, gap: gap))
                    XCTAssertFalse(HelperLayout.supports(tile))
                    XCTAssertEqual(cells.reduce(CGRect.null) { $0.union($1) }, area.insetBy(dx: gap, dy: gap))
                    let filled = cells.map { $0.insetBy(dx: -gap/2, dy: -gap/2) }
                    for (i, part) in filled.enumerated() {
                        for other in filled.dropFirst(i+1) { XCTAssertTrue(part.intersection(other).isEmpty) }
                    }
                    XCTAssertEqual(filled.reduce(0) { $0 + $1.width * $1.height },
                                   (area.width - gap) * (area.height - gap))
                }
            }
        }
    }

    func testFocusedCellAndReadingOrder() {
        for (tile, singles) in [(Tile.leftAndRight, [Tile.left, .right]),
                                (.topAndBottom, [.top, .bottom]),
                                (.leftAndQuarters, [.left, .topRight, .bottomRight]),
                                (.rightAndQuarters, [.right, .topLeft, .bottomLeft]),
                                (.cornerTiles, [.topLeft, .topRight, .bottomLeft, .bottomRight]),
                                (.thirdsTiles, [.firstThird, .middleThird, .lastThird])] {
            XCTAssertEqual(tile.groupTargets(in: work, gap: 9),
                           singles.compactMap { $0.target(in: work, current: work, gap: 9) })
        }
        let six = Tile.sixthsTiles.groupTargets(in: work, gap: 0)
        XCTAssertEqual(six.map(\.minX), [0,400,800,0,400,800])
        XCTAssertEqual(six.map(\.minY), [0,0,0,400,400,400])
        let portrait = CGRect(x: -800, y: -100, width: 800, height: 1200)
        XCTAssertEqual(Tile.sixthsTiles.groupTargets(in: portrait, gap: 0).map(\.minY), [-100,-100,300,300,700,700])
        XCTAssertEqual(Tile.fourthsTiles.groupTargets(in: portrait, gap: 0).map(\.height), [300,300,300,300])
        XCTAssertTrue(Tile.leftAndRight.groupTargets(in: .zero, gap: 0).isEmpty)
        XCTAssertTrue(Tile.sixthsTiles.groupTargets(in: work, gap: .nan).isEmpty)
    }

    func testDraggingOrShrinkingAnySharedBorderPreservesTheActualGap() throws {
        for gap: CGFloat in [0, 7, 32] {
            for pair in [Tile.leftAndRight, .topAndBottom] {
                let cells = pair.groupTargets(in: work, gap: gap)
                for index in [0, 1] {
                    for action in [Tile.larger, .smaller] {
                        let original = cells[index], neighbor = cells[1-index]
                        let result = try XCTUnwrap(action.target(in: work, current: original, gap: gap))
                        let resize = try XCTUnwrap(AdjacentResize(original: original, result: result, work: work, gap: gap))
                        let adjusted = try XCTUnwrap(resize.targets([neighbor])[0])
                        XCTAssertEqual(adjusted.union(result), work.insetBy(dx: gap, dy: gap))
                        XCTAssertTrue(adjusted.intersection(result).isEmpty)
                        if pair == .leftAndRight {
                            XCTAssertEqual(adjusted.width + result.width, work.width - 3*gap)
                        } else {
                            XCTAssertEqual(adjusted.height + result.height, work.height - 3*gap)
                        }
                    }
                }
            }
        }
    }

    func testResizeAffectsAllExposedNeighborsOnly() throws {
        let cells = Tile.leftAndQuarters.groupTargets(in: work, gap: 8)
        let a = cells[0], result = CGRect(x: a.minX, y: a.minY, width: a.width + 95, height: a.height)
        let resize = try XCTUnwrap(AdjacentResize(original: a, result: result, work: work, gap: 8,
                                                 drag: (CGPoint(x: a.maxX + 4, y: a.midY),
                                                        CGPoint(x: result.maxX + 4, y: a.midY))))
        let neighbors = [cells[1], cells[2], cells[1], cells[1].offsetBy(dx: 33, dy: 0),
                         cells[1].offsetBy(dx: work.width, dy: 0)]
        let changed = resize.targets(neighbors)
        XCTAssertEqual(Set(changed.keys), [0, 1])
        for i in 0...1 {
            let moved = try XCTUnwrap(changed[i])
            XCTAssertEqual(moved.minX, result.maxX + 8)
            XCTAssertEqual(moved.maxX, neighbors[i].maxX)
            XCTAssertEqual(moved.height, neighbors[i].height)
        }
        XCTAssertTrue(resize.targets([work, cells[1]]).isEmpty)
    }

    func testShortSideOfATJunctionKeepsTheEntireSeamAligned() throws {
        let cells = Tile.rightAndQuarters.groupTargets(in: work, gap: 7)
        var after = cells[1]
        after.size.width -= 75
        let seam = try XCTUnwrap(AdjacentResize(original: cells[1], result: after, work: work, gap: 7))
        let updates = seam.targets([cells[0], cells[2]])
        XCTAssertEqual(updates[0]?.minX, after.maxX + 7)
        XCTAssertEqual(updates[1]?.maxX, after.maxX)
        XCTAssertEqual(updates[1]?.minY, cells[2].minY)
        XCTAssertTrue(seam.targets([cells[2]]).isEmpty)
    }

    func testCornerDragKeepsTheFourWayJunctionAndSingleEdgeLeavesOtherRowAlone() throws {
        let quarter = Tile.cornerTiles.groupTargets(in: work, gap: 0)
        let start = quarter[0], rest = Array(quarter.dropFirst())
        let target = CGRect(x: 0, y: 0, width: 750, height: 350)
        let both = try XCTUnwrap(AdjacentResize(original: start, result: target, work: work, gap: 0,
                                                 drag: (CGPoint(x: 600, y: 400), CGPoint(x: 750, y: 350))))
        let updates = both.targets(rest)
        XCTAssertEqual(updates[0], CGRect(x: 750, y: 0, width: 450, height: 350))
        XCTAssertEqual(updates[1], CGRect(x: 0, y: 350, width: 750, height: 450))
        XCTAssertEqual(updates[2], CGRect(x: 750, y: 350, width: 450, height: 450))
        var oneEdge = start
        oneEdge.size.width += 150
        let right = try XCTUnwrap(AdjacentResize(original: start, result: oneEdge, work: work, gap: 0))
        XCTAssertEqual(Set(right.targets(rest).keys), [0])
    }

    func testIgnoreMovesInteriorDragsUnrelatedEdgesAndDifferentDisplays() {
        let a = CGRect(x: 0, y: 0, width: 600, height: 800)
        let b = CGRect(x: 0, y: 0, width: 740, height: 800)
        let end = CGPoint(x: 740, y: 210)
        XCTAssertNil(AdjacentResize(original: a, result: a.offsetBy(dx: 50, dy: 0), work: work, gap: 0))
        XCTAssertNil(AdjacentResize(original: a, result: b, work: work, gap: 0, drag: (CGPoint(x: 390, y: 210), end)))
        XCTAssertNil(AdjacentResize(original: a, result: b, work: work, gap: 0, drag: (CGPoint(x: 0, y: 210), end)))
        XCTAssertNil(AdjacentResize(original: a, result: b.offsetBy(dx: 1200, dy: 0), work: work, gap: 0))
        XCTAssertNil(AdjacentResize(original: a, result: .null, work: work, gap: 0))
    }

    func testOnlyExplicitlyEnabledSizeAndRepeatActionsParticipate() {
        let a = CGRect(x: 0, y: 0, width: 600, height: 800)
        let left = Arrangement(original: work, result: a, command: LayoutCommand(.left))
        let options: AdjacentOptions = [.resizing, .cycling]
        XCTAssertFalse(AdjacentOptions.dragging.follows(.larger, previous: nil, current: a))
        XCTAssertTrue(options.follows(.smaller, previous: nil, current: a))
        XCTAssertTrue(options.follows(.left, previous: left, current: a))
        XCTAssertFalse(options.follows(.right, previous: left, current: a))
        XCTAssertFalse(options.follows(.left, previous: left, current: work))
        XCTAssertFalse(options.follows(.left, previous: nil, current: a))
    }
}
