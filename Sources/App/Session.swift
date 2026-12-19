import ZenModule
import LayoutZenCore
import ZenCompatibility
import SwiftUI
import ZenUI
import ZenSystem

@MainActor
final class Controller: NSObject, ZenSession, NSWindowDelegate {
    private let model: Model
    private let context: ZenModuleContext
    private let engine = WindowEngine()
    private let shortcuts = Shortcuts()
    private lazy var edges = EdgeMonitor(engine: engine, model: model)
    private var refresh: Timer?
    private var enabled = false
    private var configuredTrust = false
    private let panel = ZenPanel()
    private var status: NSStatusItem?
    private var window: NSWindow?
    private var monitor: Any?
    private let product = "LayoutZen"

    init(context: ZenModuleContext) {
        self.context = context
        model = Model(defaults: context.defaults)
    }

    func start() {
        enabled = true
        panel.delegate = self
        if context.standalone {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            status = item
            ZenStatusMenu.configure(item, product: product, fallback: "rectangle.split.2x1",
                                    target: self, action: #selector(clicked))
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.model.handleRecording(event) { return nil }
            guard self.panel.isKeyWindow else { return event }
            if event.keyCode == 53 { self.dismiss(); return nil }
            if ZenStatusMenu.isSettingsShortcut(event) { self.settings(); return nil }
            return event
        }
        if context.standalone && ProcessInfo.processInfo.arguments.contains("--smoke") {
            // Run only on a dedicated test desktop.
            // Let AppKit enter termination outside a main-queue callback so
            // the delegate's async shutdown can drain on the main actor.
            perform(#selector(smokeTest), with: nil, afterDelay: 0)
            return
        }
        model.dismissHelper = { [weak self] in self?.engine.cancelHelper() }
        model.requestThumbnails = { [weak self] in
            guard let self, self.enabled, !self.context.services.isPreview else { return }
            self.model.helperThumbnails = true
            HelperPreviews.request()
        }
        if !context.services.isPreview { model.stageManager = HelperSession.stageManager }
        model.reconfigure = { [weak self] in self?.configure() }
        configure()
        refresh = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.enabled else { return }
                self.context.services.refresh()
                if !self.context.services.isPreview {
                    let stage = HelperSession.stageManager
                    if self.model.stageManager != stage {
                        self.model.stageManager = stage
                        self.engine.cancelHelper()
                    }
                }
                if self.configuredTrust != self.context.services.trusted { self.configure() }
            }
        }
    }

    private func configure() {
        engine.batches.invalidate()
        engine.cancelHelper()
        edges.stop()
        shortcuts.stop()
        configuredTrust = !context.services.isPreview && ZenPermissions.live.isTrusted
        guard enabled, configuredTrust, model.recording == nil else { return }
        shortcuts.register(model: model) { [weak self] tile in self?.run(tile, source: .shortcut) }
        if model.drag || model.doubleClickTitleBar || model.adjacent.contains(.dragging) { edges.start() }
    }

    private func run(_ tile: Tile, source: WindowSource = .menu) {
        guard enabled else { return }
        edges.cancel()
        dismiss()
        engine.perform(tile, source: source, model: model) { [weak self] issue in
            guard let self, self.enabled else { return }
            self.model.message = issue?.rawValue
            self.status?.button?.toolTip = issue?.rawValue ?? self.product
            if issue != nil { NSSound.beep() }
        }
    }

    @objc private func restore() { run(.restore) }

    @objc private func smokeTest() {
        // The standalone host starts Sparkle after activating this session.
        precondition(context.services.updates != .unavailable, "Sparkle failed to start")
        if ProcessInfo.processInfo.environment["ZEN_TEST_UPDATES"] == "1" {
            // Exercise the real updater only on a fresh CI runner.
            precondition(context.services.updates == .automatic)
            context.services.setAutomaticUpdates(false)
            precondition(context.services.updates == .manual)
            context.services.setAutomaticUpdates(true)
            precondition(context.services.updates == .automatic)
        }
        present()
        precondition(panel.isVisible)
        settings()
        precondition(!panel.isVisible && window?.isVisible == true)
        window?.close()
        NSApp.terminate(nil)
    }

    func stop() async {
        enabled = false
        refresh?.invalidate()
        refresh = nil
        model.reconfigure = nil
        model.dismissHelper = nil
        model.requestThumbnails = nil
        edges.stop()
        shortcuts.stop()
        await engine.stop()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        dismiss()
        panel.delegate = nil
        panel.contentView = nil
        window?.close()
        window = nil
        if let status { NSStatusBar.system.removeStatusItem(status) }
        status = nil
    }

    func presentFeature() { present() }

    func settingsView() -> AnyView {
        context.settings(ProductSettings(model: model, services: context.services))
    }

    @objc func clicked() {
        guard let status else { return }
        if ZenStatusMenu.isSecondaryClick(NSApp.currentEvent) {
            dismiss()
            let menu = NSMenu()
            let item = menu.addItem(withTitle: "Restore Window", action: #selector(restore), keyEquivalent: "")
            item.target = self
            menu.addItem(.separator())
            ZenStatusMenu.append(to: menu, product: product, target: self, settings: #selector(settings))
            ZenStatusMenu.present(menu, on: status)
        } else if panel.isVisible {
            dismiss()
        } else {
            present()
        }
    }

    private func present() {
        engine.cancelHelper()
        let anchor = status?.button?.window
        guard let screen = anchor?.screen ?? NSScreen.main else { return }
        context.services.refresh()
        let host = NSHostingView(rootView: PrimaryPanel(model: model, services: context.services,
                                            perform: { [weak self] in self?.run($0) }, settings: { [weak self] in self?.settings() }))
        panel.contentView = host
        panel.setFrame(Placement.panel(host.fittingSize, anchor: anchor?.frame.midX ?? screen.visibleFrame.midX,
                                       area: screen.visibleFrame), display: true)
        panel.makeKeyAndOrderFront(nil)
        status?.button?.highlight(true)
    }

    private func dismiss() {
        panel.orderOut(nil)
        status?.button?.highlight(false)
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === window { model.recording = nil }
        if panel.isVisible { dismiss() }
    }

    @objc func settings() {
        engine.cancelHelper()
        dismiss()
        if let request = context.requestSettings { request(); return }
        window?.close()
        let next = ZenSettingsWindow.make(product: product, delegate: self) { settingsView() }
        window = next
        ZenSettingsWindow.show(next)
    }
}
