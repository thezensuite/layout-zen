import ZenCompatibility
import SwiftUI
import XCTest
import ZenSystem
import ZenUI
import ZenSnapshots
@testable import LayoutZenModule

final class SettingsTests: XCTestCase {
    func testPermissionPolicy() {
        var granted = false
        let permissions = ZenPermissions(check: { granted }, prompt: { XCTFail("Unexpected prompt") },
                                         open: { _ in XCTFail("Unexpected settings navigation") })
        for major in [14, 15, 26, 27, 28] {
            granted = true
            XCTAssertNoThrow(try WindowRef.authorized(permissions: permissions, os: ZenOSVersion(major)))
            granted = false
            XCTAssertThrowsError(try WindowRef.authorized(permissions: permissions, os: ZenOSVersion(major))) {
                XCTAssertEqual($0 as? WindowIssue, .permission)
            }
        }
    }

    @MainActor func testSettingsInBothAppearances() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("References")
        let model = Model()
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
        for tab in [ZenSection.primary, .secondary, .system] {
            let view = ProductSettings(model: model, services: services, initial: tab)
            try ZenSnapshot.verify(view, name: tab.rawValue, directory: dir,
                                   record: ProcessInfo.processInfo.environment["ZEN_RECORD_SNAPSHOTS"] == "1")
        }
    }

    @MainActor func testPanelWithAndWithoutPermission() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("References")
        for enabled in [true, false] {
            let services = ZenServices(previewLogin: .off, trusted: enabled, updates: .unavailable)
            // macOS 15 reports a 1 pt difference in fitting height on CI.
            // Pad the test canvas and let taller panels keep their natural height.
            let view = PrimaryPanel(model: Model(), services: services, perform: { _ in }, settings: {})
                .frame(minHeight: enabled ? 332 : 112, alignment: .top)
            try ZenSnapshot.verify(view, name: enabled ? "panel" : "permission", directory: dir,
                                   record: ProcessInfo.processInfo.environment["ZEN_RECORD_SNAPSHOTS"] == "1")
        }
    }

    @MainActor func testKeysPersistAndRejectConflicts() throws {
        let domain = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let model = Model(defaults: defaults)
        XCTAssertEqual(model.keys.count, 18)
        XCTAssertEqual(Set(model.keys.values).count, 18)
        XCTAssertTrue(model.keys.values.allSatisfy { $0.valid })
        let first = model.keys[.left]
        model.assign(model.keys[.right], to: .left)
        XCTAssertNotNil(model.message)
        XCTAssertEqual(model.keys[.left], first)
        model.assign(BindingKey(code: 0, modifiers: 0), to: .left)
        XCTAssertEqual(model.keys[.left], first)
        model.assign(nil, to: .left)
        model.assign(first, to: .center)
        model.gap = 13
        model.drag = false
        let next = Model(defaults: defaults)
        XCTAssertNil(next.keys[.left])
        XCTAssertEqual(next.keys[.center], first)
        XCTAssertEqual(next.gap, 13)
        XCTAssertFalse(next.drag)
        next.reset()
        XCTAssertEqual(next.keys, BindingKey.defaults)
    }

    @MainActor func testNoAutomaticUpdaterWithoutCredentials() {
        let services = ZenServices()
        services.start()
        XCTAssertEqual(services.updates, .unavailable)
    }

    func testPlacementNearScreenEdges() {
        let screen = CGRect(x: -900, y: 10, width: 900, height: 700)
        for x: CGFloat in [-900, -450, 0] {
            let frame = Placement.panel(CGSize(width: 310, height: 120), anchor: x, area: screen)
            XCTAssertTrue(screen.contains(frame))
        }
    }
}
