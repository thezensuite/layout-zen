import SwiftUI
import XCTest
import LayoutZenCore
import ZenSystem
@testable import LayoutZenModule

final class RecorderTests: XCTestCase {
    @MainActor func testRecorderAtBottomOfShortcutList() throws {
        prepareTestApplication()
        let model = Model()
        let services = ZenServices(previewLogin: .off, trusted: true, updates: .unavailable)
        let host = NSHostingView(rootView: ProductSettings(model: model, services: services, initial: .secondary))
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setContentSize(host.fittingSize)
        window.contentView = host
        defer { window.close() }
        func layout() {
            for _ in 0..<3 {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
            }
        }
        func scrollView(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.compactMap { scrollView($0) }.first
        }
        func nodes(_ element: AnyObject, depth: Int = 0) -> [AnyObject] {
            guard depth < 20 else { return [] }
            let children: [Any] = element.accessibilityChildren?() ?? []
            return [element] + children.flatMap { nodes($0 as AnyObject, depth: depth + 1) }
        }
        layout()
        let scroll = try XCTUnwrap(scrollView(host))
        let document = try XCTUnwrap(scroll.documentView)
        document.scrollToVisible(NSRect(x: 0, y: document.isFlipped ? document.bounds.maxY - 1 : 0, width: 1, height: 1))
        layout()
        let viewport = scroll.documentVisibleRect
        func button(_ label: String) throws -> AnyObject {
            try XCTUnwrap(nodes(host).first { $0.accessibilityLabel?() == label })
        }
        func key(_ code: UInt16, flags: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            XCTAssertTrue(model.handleRecording(event))
            layout()
        }
        func check(_ value: String, warning: String? = nil) throws {
            let record = try button("Record Center")
            let exposed: Any? = record.accessibilityValue?()
            XCTAssertEqual(exposed as? String, value)
            XCTAssertEqual(scroll.documentVisibleRect, viewport)
            if let warning {
                XCTAssertEqual(record.accessibilityHelp?(), warning)
                let status = try XCTUnwrap(nodes(host).first { node in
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
        XCTAssertEqual(try button("Record Center").accessibilityPerformPress?(), true)
        layout()
        try check("Recording")
        try key(7) // X without modifiers
        try check("Recording", warning: "Use Control, Option or Command with a supported key.")
        try key(15, flags: [.control, .option])
        try check("Recording", warning: "Already assigned to Center two thirds.")
        try key(53) // Escape
        try check("Control Option C")
        XCTAssertEqual(try button("Clear Center").accessibilityPerformPress?(), true)
        layout()
        try check("Unassigned")
        model.recording = .center
        try key(7)
        try key(7, flags: [.command, .shift])
        try check("Shift Command X")
        let restore: Any? = try button("Record Restore").accessibilityValue?()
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
