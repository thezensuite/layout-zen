import SwiftUI
import XCTest
import LayoutZenCore
import ZenSystem
import ZenUI
@testable import LayoutZenModule

@MainActor
private final class SettingsFixture {
    let model = Model()
    let host: NSHostingView<ProductSettings>
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)

    init(_ tab: ZenSection) {
        let services = ZenServices(previewLogin: .off, trusted: true, updates: .unavailable)
        host = NSHostingView(rootView: ProductSettings(model: model, services: services, initial: tab))
        window.isReleasedWhenClosed = false
        window.setContentSize(host.fittingSize)
        window.contentView = host
        layout()
    }

    func layout() {
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
        }
    }

    func scrollView() throws -> NSScrollView {
        func find(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.compactMap { find($0) }.first
        }
        return try XCTUnwrap(find(host))
    }

    var elements: [AnyObject] {
        func nodes(_ element: AnyObject, depth: Int = 0) -> [AnyObject] {
            guard depth < 20 else { return [] }
            let children: [Any] = element.accessibilityChildren?() ?? []
            return [element] + children.flatMap { nodes($0 as AnyObject, depth: depth + 1) }
        }
        return nodes(host)
    }

    func control(_ label: String) throws -> AnyObject {
        try XCTUnwrap(elements.first { $0.accessibilityLabel?() == label })
    }
}

final class RecorderTests: XCTestCase {
    func testShortcutGroupsCoverEachCommandOnce() {
        XCTAssertEqual(ShortcutGroup.all.flatMap(\.tiles), Tile.allCases)
    }

    @MainActor func testLayoutOptionsFitAndRespectThumbnailConsent() throws {
        prepareTestApplication()
        let ui = SettingsFixture(.primary)
        defer { ui.window.close() }
        let stepper = try XCTUnwrap(ui.elements.first { $0.accessibilityRole?() == .incrementor })
        _ = stepper.accessibilityPerformIncrement?()
        ui.layout()
        XCTAssertEqual(ui.model.gap, 1)
        _ = try ui.control("Double-click title bar to maximize").accessibilityPerformPress?()
        _ = try ui.control("Repeat Maximize shortcut to restore").accessibilityPerformPress?()
        ui.layout()
        XCTAssertTrue(ui.model.doubleClickTitleBar)
        XCTAssertTrue(ui.model.repeatMaximize)
        XCTAssertFalse(ui.model.layoutHelper)
        _ = try ui.control("Layout Helper").accessibilityPerformPress?()
        ui.layout()
        XCTAssertTrue(ui.model.layoutHelper)
        _ = try ui.control("Also show for shortcuts and menu commands").accessibilityPerformPress?()
        ui.layout()
        XCTAssertTrue(ui.model.helperCommands)
        var requested = false
        ui.model.requestThumbnails = { requested = true }
        _ = try ui.control("Window thumbnails").accessibilityPerformPress?()
        ui.layout()
        XCTAssertTrue(requested)
        XCTAssertFalse(ui.model.helperThumbnails)
        let scroll = try ui.scrollView()
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertLessThanOrEqual(document.bounds.height, scroll.documentVisibleRect.height + 1)
        XCTAssertLessThanOrEqual(document.bounds.width, scroll.documentVisibleRect.width + 1)
    }

    @MainActor func testRecorderAtBottomOfShortcutList() throws {
        prepareTestApplication()
        let ui = SettingsFixture(.secondary)
        let model = ui.model
        let window = ui.window
        defer { window.close() }
        let scroll = try ui.scrollView()
        let document = try XCTUnwrap(scroll.documentView)
        document.scrollToVisible(NSRect(x: 0, y: document.isFlipped ? document.bounds.maxY - 1 : 0, width: 1, height: 1))
        ui.layout()
        let viewport = scroll.documentVisibleRect
        func key(_ code: UInt16, flags: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            XCTAssertTrue(model.handleRecording(event))
            ui.layout()
        }
        func check(_ value: String, warning: String? = nil) throws {
            let record = try ui.control("Record Center")
            let exposed: Any? = record.accessibilityValue?()
            XCTAssertEqual(exposed as? String, value)
            XCTAssertEqual(scroll.documentVisibleRect, viewport)
            if let warning {
                XCTAssertEqual(record.accessibilityHelp?(), warning)
                let status = try XCTUnwrap(ui.elements.first { node in
                    let text: Any? = node.accessibilityValue?()
                    return (text as? String) == warning || node.accessibilityLabel?() == warning
                })
                let footerFrame = try XCTUnwrap(status.accessibilityFrame?())
                let listFrame = scroll.accessibilityFrame()
                XCTAssertLessThanOrEqual(footerFrame.maxY, listFrame.minY + 1)
                XCTAssertTrue(window.frame.contains(footerFrame))
            } else {
                XCTAssertNil(model.shortcutWarning)
            }
        }
        try check("Control Option C")
        XCTAssertEqual(try ui.control("Record Center").accessibilityPerformPress?(), true)
        ui.layout()
        try check("Recording")
        try key(7) // X without modifiers
        try check("Recording", warning: "Use Control, Option or Command with a supported key.")
        try key(15, flags: [.control, .option])
        try check("Recording", warning: "Already assigned to Center two thirds.")
        try key(53) // Escape
        try check("Control Option C")
        XCTAssertEqual(try ui.control("Clear Center").accessibilityPerformPress?(), true)
        ui.layout()
        try check("Unassigned")
        model.recording = .center
        try key(7)
        try key(7, flags: [.command, .shift])
        try check("Shift Command X")
        let restore: Any? = try ui.control("Record Restore").accessibilityValue?()
        XCTAssertEqual(restore as? String, "Control Option Delete")
    }
}

extension XCTestCase {
    /// Initialize AX before any synthetic view mounts its AppKit controls, regardless of test order.
    @MainActor func prepareTestApplication() {
        _ = NSApplication.shared
        if !NSRunningApplication.current.isFinishedLaunching {
            NSApp.setActivationPolicy(.prohibited)
            NSApp.finishLaunching()
        }
        // Activate the test process's own accessibility tree, without inspecting other apps.
        var role: CFTypeRef?
        let app = AXUIElementCreateApplication(getpid())
        XCTAssertEqual(AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &role), .success)
    }
}
