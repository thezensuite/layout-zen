import XCTest
import LayoutZenCore
import ZenCompatibility
@testable import LayoutZenModule

final class SnapSettlementTests: XCTestCase {
    private let work = CGRect(x: 0, y: 38, width: 1512, height: 944)
    private let half = CGRect(x: 0, y: 38, width: 756, height: 944)
    private let inset = CGRect(x: 7, y: 46, width: 745, height: 929)
    private var screen: Display {
        Display(bounds: CGRect(x: 0, y: 0, width: 1512, height: 982), work: work)
    }

    func testLateNativeTileAfterSuccessfulDrag() throws {
        for version in [15, 26, 27, 28] {
            let check = try XCTUnwrap(SnapSettlement(command: LayoutCommand(.left), display: screen, target: half,
                                                     before: work, drop: true, os: ZenOSVersion(version)))
            XCTAssertEqual(check.step(frame: half, attempt: 0), .finished)
            let moved = CGRect(origin: half.origin, size: inset.size)
            XCTAssertEqual(check.step(frame: inset, attempt: 0), .adjust(moved))
            XCTAssertEqual(check.step(frame: moved, attempt: 1), .adjust(half))
            XCTAssertEqual(check.step(frame: half, attempt: 2), .finished)
        }
    }

    func testShortcutOnNativeTileHandlesClippedIntermediateFrames() throws {
        let check = try XCTUnwrap(SnapSettlement(command: LayoutCommand(.left), display: screen, target: half,
                                                 before: inset, drop: false, os: ZenOSVersion(15)))
        let clipped = CGRect(x: 0, y: 45, width: 745, height: 929)
        XCTAssertEqual(check.step(frame: clipped, attempt: 0),
                       .adjust(CGRect(origin: half.origin, size: clipped.size)))
        let partial = CGRect(x: 0, y: 38, width: 756, height: 939)
        XCTAssertEqual(check.step(frame: partial, attempt: 1), .adjust(half))
        XCTAssertEqual(check.step(frame: partial, attempt: 3), .leaveAlone)
    }

    func testPreserveConfiguredGapsOnRightAndBottomWithOffsetDisplays() throws {
        let bounds = CGRect(x: -1512, y: -100, width: 1512, height: 944)
        let display = Display(bounds: bounds, work: bounds)
        for tile in [Tile.left, .right, .top, .bottom, .topRight, .bottomLeft, .bottomRight, .topLeft] {
            for gap: CGFloat in [0, 4, 8, 16, 32] {
                let native = try XCTUnwrap(tile.target(in: bounds, current: bounds, gap: 8))
                let target = try XCTUnwrap(tile.target(in: bounds, current: bounds, gap: gap))
                let check = try XCTUnwrap(SnapSettlement(command: LayoutCommand(tile), display: display,
                    target: target, before: bounds, drop: true, os: ZenOSVersion(15)))
                var current = native
                for attempt in 0...3 {
                    guard case .adjust(let next) = check.step(frame: current, attempt: attempt) else { break }
                    XCTAssertTrue(current.size == next.size || current.origin == next.origin)
                    XCTAssertTrue(bounds.contains(next))
                    current = next
                }
                XCTAssertEqual(current, target, tile.rawValue)
            }
        }
    }

    func testLeaveOtherSizesAndManualMovesAlone() throws {
        let check = try XCTUnwrap(SnapSettlement(command: LayoutCommand(.left), display: screen, target: half,
                                                 before: work, drop: true, os: ZenOSVersion(15)))
        for rect in [half.offsetBy(dx: 10, dy: 0), half.insetBy(dx: -15, dy: 0),
                     CGRect(x: 0, y: 38, width: 756, height: 880),
                     CGRect(x: 70, y: 150, width: 735, height: 919), .null, .zero] {
            XCTAssertEqual(check.step(frame: rect, attempt: 0), .leaveAlone)
        }
        XCTAssertNil(SnapSettlement(command: LayoutCommand(.left), display: screen, target: half, before: work,
                                    drop: true, os: ZenOSVersion(14)))
        XCTAssertNil(SnapSettlement(command: LayoutCommand(.left), display: screen, target: half, before: work,
                                    drop: false, os: ZenOSVersion(15)))
        XCTAssertNil(SnapSettlement(command: LayoutCommand(.left, split: .twoThirds), display: screen,
                                    target: half, before: work, drop: true, os: ZenOSVersion(15)))
        XCTAssertNil(SnapSettlement(command: LayoutCommand(.restore), display: screen, target: half, before: inset,
                                    drop: true, os: ZenOSVersion(15)))
    }
}
