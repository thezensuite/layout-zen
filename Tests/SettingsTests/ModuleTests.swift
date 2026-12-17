import XCTest
import ZenModule
import ZenSystem
import LayoutZenModule

final class ModuleTests: XCTestCase {
    @MainActor func testInertRegistration() async throws {
        let module = LayoutZenModule()
        let services = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
        let host = try ZenModuleHost(modules: [module], services: services)
        XCTAssertEqual(module.id, "com.thezensuite.LayoutZen")
        XCTAssertEqual(module.name, "LayoutZen")
        XCTAssertFalse(host.isEnabled(module.id))
        XCTAssertNil(host.settingsView(for: module.id))
        try await host.disable(module.id)
        await host.shutdown()
    }
}
