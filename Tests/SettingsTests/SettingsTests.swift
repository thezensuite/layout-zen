import LayoutZenCore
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
            check(view, name: tab.rawValue, directory: dir)
        }
    }

    @MainActor func testAutomaticAndManualUpdateControlsInBothAppearances() throws {
        let model = Model()
        for dark in [false, true] {
            func render(_ state: ZenUpdateState) throws -> Data {
                let services = ZenServices(previewLogin: .off, trusted: false, updates: state)
                let view = ProductSettings(model: model, services: services, initial: .system)
                return try ZenSnapshot.render(view, dark: dark)
            }
            let automatic = try render(.automatic)
            let manual = try render(.manual)
            XCTAssertNotEqual(automatic, manual)
            XCTAssertNotEqual(manual, try render(.unavailable))
            if let output = ProcessInfo.processInfo.environment["ZEN_SNAPSHOT_OUTPUT"], !output.isEmpty {
                let dir = URL(fileURLWithPath: output)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let style = dark ? "dark" : "light"
                try automatic.write(to: dir.appendingPathComponent("updates-\(style).png"))
                try manual.write(to: dir.appendingPathComponent("manual-\(style).png"))
            }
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
                .frame(minHeight: enabled ? 360 : 112, alignment: .top)
            check(view, name: enabled ? "panel" : "permission", directory: dir)
        }
    }

    @MainActor func testKeysPersistAndRejectConflicts() throws {
        let domain = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let model = Model(defaults: defaults)
        XCTAssertEqual(model.keys.count, 22)
        XCTAssertEqual(Set(model.keys.values).count, 22)
        XCTAssertTrue(model.keys.values.allSatisfy { $0.valid })
        let first = model.keys[.left]
        model.assign(model.keys[.right], to: .left)
        XCTAssertNotNil(model.shortcutWarning)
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

final class ShortcutTests: XCTestCase {
    @MainActor func testAllRecommendedShortcuts() {
        let expected: [Tile: String] = [
            .left:"⌃⌥←", .right:"⌃⌥→", .top:"⌃⌥↑", .bottom:"⌃⌥↓",
            .topLeft:"⌃⌥U", .topRight:"⌃⌥I", .bottomLeft:"⌃⌥J", .bottomRight:"⌃⌥K",
            .firstThird:"⌃⌥D", .middleThird:"⌃⌥F", .lastThird:"⌃⌥G",
            .firstTwo:"⌃⌥E", .middleTwo:"⌃⌥R", .lastTwo:"⌃⌥T",
            .center:"⌃⌥C", .restore:"⌃⌥⌫", .larger:"⌃⌥=", .smaller:"⌃⌥−",
            .maximize:"⌃⌥↩", .maximizeHeight:"⌃⌥⇧↑", .previous:"⌃⌥⌘←", .next:"⌃⌥⌘→"
        ]
        let model = Model()
        XCTAssertEqual(model.keys.mapValues(\.label), expected)
        XCTAssertEqual(model.repeatMode, .adjacent)
    }

    @MainActor func testUpgradeRespectsExplicitKeysClearsAndConflicts() throws {
        let domain = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let old: [Tile: BindingKey] = [
            .topLeft: BindingKey(code: 12, modifiers: BindingKey.standard),
            .bottomRight: BindingKey(code: 8, modifiers: BindingKey.standard),
            .restore: BindingKey(code: 15, modifiers: BindingKey.standard),
            .left: BindingKey(code: 32, modifiers: BindingKey.standard),
            .center: BindingKey(code: 24, modifiers: BindingKey.standard)
        ]
        defaults.set(try JSONEncoder().encode(old), forKey: "bindings")
        defaults.set(true, forKey: "cycle")
        let model = Model(defaults: defaults)
        XCTAssertEqual(model.repeatMode, .sizes)
        XCTAssertEqual(model.keys[.left]?.label, "⌃⌥U")
        XCTAssertNil(model.keys[.topLeft])
        XCTAssertNil(model.keys[.topRight])
        XCTAssertNil(model.keys[.larger])
        XCTAssertEqual(model.keys[.bottomRight]?.label, "⌃⌥K")
        XCTAssertEqual(model.keys[.restore]?.label, "⌃⌥⌫")
        XCTAssertEqual(model.keys[.middleTwo]?.label, "⌃⌥R")
        XCTAssertEqual(Set(model.keys.values).count, model.keys.count)
        model.assign(nil, to: .middleTwo)
        model.assign(old[.topLeft], to: .topLeft)
        model.repeatMode = .opposite
        let reopened = Model(defaults: defaults)
        XCTAssertEqual(reopened.keys, model.keys)
        XCTAssertEqual(reopened.repeatMode, .opposite)
        reopened.reset()
        XCTAssertEqual(Model(defaults: defaults).keys, BindingKey.defaults)
    }

    @MainActor func testLegacyRepeatOffAndAllPreferencesRoundTrip() throws {
        let domain = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(false, forKey: "cycle")
        let model = Model(defaults: defaults)
        XCTAssertEqual(model.repeatMode, .stay)
        for mode in RepeatMode.allCases {
            model.repeatMode = mode
            XCTAssertEqual(Model(defaults: defaults).repeatMode, mode)
        }
    }
}

extension XCTestCase {
    // Report every mismatched view in a single run. If the light comparison stopped
    // early, also include the dark render for review without changing the reference.
    @MainActor func check(_ view: some View, name: String, directory: URL) {
        let env = ProcessInfo.processInfo.environment
        do {
            try ZenSnapshot.verify(view, name: name, directory: directory, record: env["ZEN_RECORD_SNAPSHOTS"] == "1")
        } catch {
            XCTFail("\(name): \(error)")
            if let output = env["ZEN_SNAPSHOT_OUTPUT"], !output.isEmpty {
                let file = URL(fileURLWithPath: output).appendingPathComponent(name + "-dark.png")
                XCTAssertNoThrow(try ZenSnapshot.render(view, dark: true).write(to: file))
            }
        }
    }
}
