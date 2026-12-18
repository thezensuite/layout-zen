import AppKit
import ZenModule
import LayoutZenModule

MainActor.assumeIsolated {
    ZenApplication.run(LayoutZenModule())
}
