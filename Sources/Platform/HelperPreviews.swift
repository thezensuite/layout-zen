import AppKit
import ScreenCaptureKit
import ZenCompatibility

/// A user action is the only path to a Screen Recording prompt. A missing or
/// revoked grant leaves every candidate selectable by icon and title.
@MainActor
enum HelperPreviews {
    static func allowed(optedIn: Bool, check: () -> Bool = CGPreflightScreenCaptureAccess) -> Bool {
        optedIn && check()
    }

    static func request() {
        if !CGPreflightScreenCaptureAccess(), !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Capture one small image at a time. Never capture the display, save to disk,
    /// or guess which of several coincident windows belongs to a card.
    static func load(_ items: [HelperCandidate], deliver: @escaping (WindowRef, NSImage) -> Void) async {
        guard !Task.isCancelled, !items.isEmpty, CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        else { return }
        for item in items {
            guard !Task.isCancelled, ZenPermissions.live.isTrusted, CGPreflightScreenCaptureAccess() else { return }
            guard let id = item.previewID,
                  let source = content.windows.first(where: { $0.windowID == id }),
                  source.owningApplication?.processID == item.pid, source.frame.near(item.frame),
                  source.title?.isEmpty != false || source.title == item.title else { continue }
            let filter = SCContentFilter(desktopIndependentWindow: source)
            let config = SCStreamConfiguration()
            let scale = min(1, 720 / max(item.frame.width, item.frame.height))
            config.width = max(1, Int(item.frame.width * scale))
            config.height = max(1, Int(item.frame.height * scale))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            else { continue }
            guard !Task.isCancelled, ZenPermissions.live.isTrusted, CGPreflightScreenCaptureAccess() else { return }
            deliver(item.ref, NSImage(cgImage: image, size: .zero))
        }
    }
}
