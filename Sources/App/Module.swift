import Foundation
import ZenModule
import ZenSystem

@MainActor
public struct LayoutZenModule: ZenModule {
    public let id = "com.thezensuite.LayoutZen"
    public let name = "LayoutZen"

    public init() {}

    public func makeSession(in context: ZenModuleContext) -> any ZenSession {
        Controller(context: context)
    }
}
