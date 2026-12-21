import AppKit
import XCTest
@testable import LayoutZenModule

final class TitleBarTests: XCTestCase {
    func testOnlyPlainDoubleClicksWithNoSystemActionQualify() {
        func accepts(_ count: Int = 2, _ flags: NSEvent.ModifierFlags = [],
                     drag: Bool = false, systemDisabled: Bool = true) -> Bool {
            TitleBarClick.accepts(count: count, flags: flags, dragged: drag, systemActionDisabled: systemDisabled)
        }
        XCTAssertTrue(accepts())
        XCTAssertFalse(accepts(1))
        XCTAssertFalse(accepts(3))
        XCTAssertFalse(accepts(drag: true))
        XCTAssertFalse(accepts(systemDisabled: false))
        for flag: NSEvent.ModifierFlags in [.option, .command, .control, .shift, .function] {
            XCTAssertFalse(accepts(2, flag))
        }
    }

    func testTitleBarRejectsButtonsTabsTextAndDocumentContent() {
        let window = CGRect(x: -960, y: 50, width: 810, height: 540)
        let close = CGRect(x: -950, y: 58, width: 14, height: 14)
        func hit(_ role: String, x: CGFloat = -400, y: CGFloat = 63, title: Bool = false) -> Bool {
            TitleBarClick.contains(CGPoint(x: x, y: y), window: window, close: close, role: role, isTitle: title)
        }
        XCTAssertTrue(hit(kAXWindowRole))
        XCTAssertTrue(hit(kAXToolbarRole))
        XCTAssertTrue(hit(kAXStaticTextRole, title: true))
        for role in [kAXButtonRole, kAXRadioButtonRole, kAXTextFieldRole, kAXStaticTextRole, kAXTabGroupRole] {
            XCTAssertFalse(hit(role))
        }
        XCTAssertFalse(hit(kAXWindowRole, x: -940))
        XCTAssertFalse(hit(kAXWindowRole, x: -100))
        XCTAssertFalse(hit(kAXWindowRole, y: 90))
        XCTAssertFalse(TitleBarClick.contains(CGPoint(x: -400, y: 60), window: window, close: nil,
                                              role: kAXWindowRole, isTitle: false))
    }

    @MainActor func testMaximizeOptionsDefaultOffAndPersistIndependentlyOfDrag() throws {
        let name = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = Model(defaults: defaults)
        XCTAssertFalse(model.doubleClickTitleBar)
        XCTAssertFalse(model.repeatMaximize)
        var changes = 0
        model.reconfigure = { changes += 1 }
        model.drag = false
        model.doubleClickTitleBar = true
        XCTAssertEqual(changes, 2)
        XCTAssertFalse(Model(defaults: defaults).repeatMaximize)
        model.repeatMaximize = true
        let restored = Model(defaults: defaults)
        XCTAssertTrue(restored.doubleClickTitleBar)
        XCTAssertTrue(restored.repeatMaximize)
        XCTAssertFalse(restored.drag)
        restored.helperCommands = true
        restored.layoutHelper = true
        XCTAssertFalse(restored.allowsHelper(.titleBar(.zero)))
    }
}
