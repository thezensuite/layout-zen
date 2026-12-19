import SwiftUI
import LayoutZenCore
import ZenUI
import ZenCompatibility
import os

enum WindowSource: Equatable, Sendable {
    case drag, shortcut, menu, titleBar(CGPoint)
}

/// One snap owns one short-lived picker, including the input that cancels a
/// pending scan. All AX reads and writes share the arrangement queue.
@MainActor
final class HelperSession {
    private let source: WindowSource
    private let model: Model
    private let worker: DispatchQueue
    private let state: WindowState
    private let active = OSAllocatedUnfairLock(initialState: true)
    private var plan: HelperPlan?
    private var slots = [Int]()
    private var candidates = [HelperCandidate]()
    private let picker = HelperPicker()
    private var panel: ZenPanel?
    private var backdrops = [NSPanel]()
    private var monitors = [Any]()
    private var observers = [(NotificationCenter, NSObjectProtocol)]()
    private var refresh: Timer?
    private var scanning = false
    private var previews: Task<Void, Never>?

    init(source: WindowSource, model: Model, worker: DispatchQueue, state: WindowState) {
        self.source = source
        self.model = model
        self.worker = worker
        self.state = state
    }

    static var stageManager: Bool {
        UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") == true
    }

    private var valid: Bool {
        active.withLock { $0 } && model.allowsHelper(source) && ZenPermissions.live.isTrusted &&
            !Self.stageManager && (plan.map { Display.connected.contains($0.layout.display) } ?? true)
    }

    func watch() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            if event.type != .keyDown || event.keyCode == 53 || self?.picker.busy == true { self?.cancel() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.cancel(); return nil }
                if let panel = self.panel, event.window === panel,
                   event.modifierFlags.intersection([.control, .option, .command]).isEmpty,
                   self.picker.key(event.keyCode, shift: event.modifierFlags.contains(.shift)) { return nil }
            } else if self.backdrops.contains(where: { $0 === event.window }) {
                self.cancel()
                return nil
            } else if self.panel == nil || event.window !== self.panel {
                self.cancel()
            }
            return event
        }) { monitors.append(local) }
        let workspace = NSWorkspace.shared.notificationCenter
        let changes = [(workspace, NSWorkspace.activeSpaceDidChangeNotification),
                       (workspace, NSWorkspace.sessionDidResignActiveNotification),
                       (workspace, NSWorkspace.screensDidSleepNotification),
                       (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")),
                       (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)]
        for (center, name) in changes {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.cancel() }
            }
            observers.append((center, token))
        }
        picker.choose = { [weak self] ref in self?.select(ref) }
        picker.dismiss = { [weak self] in self?.cancel() }
        picker.maximize = { [weak self] in self?.maximizeAnchor() }
        picker.enablePreviews = { [weak self] in self?.model.requestThumbnails?() }
        picker.visibleChanged = { [weak self] items in self?.loadPreviews(items) }
    }

    func cancel() {
        active.withLock { $0 = false }
        refresh?.invalidate()
        refresh = nil
        previews?.cancel()
        previews = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
        hide()
        picker.images = [:]
        picker.configure([], size: .zero, offerPermission: false, keyboard: false)
        plan = nil
        candidates = []
        slots = []
    }

    private func hide() {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        backdrops.forEach { $0.orderOut(nil) }
        backdrops = []
    }

    func begin(window: WindowRef, saved: Arrangement?, screens: [Display], gap: CGFloat) {
        guard valid, let saved, let command = saved.command,
              let screen = Display.containing(saved.result, in: screens),
              let layout = HelperLayout(tile: command.tile, achieved: saved.result, display: screen, gap: gap)
        else { cancel(); return }
        plan = HelperPlan(layout: layout, anchor: window, frame: saved.result)
        DispatchQueue.main.asyncAfter(deadline: .now() + (source == .drag ? 0.05 : 0.08)) { [weak self] in
            guard let self, self.valid else { self?.cancel(); return }
            self.refresh = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.scan() }
            }
            self.scan()
        }
    }

    private func scan() {
        guard valid, let plan else { cancel(); return }
        guard !scanning, !picker.busy else { return }
        scanning = true
        let previous = candidates, apps = HelperCatalog.applications(), screens = Display.connected
        worker.async { [self, active] in
            let windows = HelperCatalog.read(apps: apps, display: plan.layout.display, screens: screens,
                                            active: { active.withLock { $0 } })
            let options = plan.options(windows, previous: previous)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scanning = false
                guard !self.picker.busy else { return }
                guard self.valid, let options else { self.cancel(); return }
                self.show(options)
            }
        }
    }

    private func show(_ options: HelperPlan.Options) {
        guard let layout = plan?.layout, let next = options.slots.first,
              let height = NSScreen.screens.first?.frame.maxY else { cancel(); return }
        let offer = !HelperPreviews.allowed(optedIn: model.helperThumbnails)
        if panel != nil, slots == options.slots, candidates == options.candidates,
           picker.offerPermission == offer { return }
        let keyboard = slots.isEmpty ? source == .shortcut : picker.usesKeyboard
        let reset = slots != options.slots || panel == nil
        slots = options.slots
        candidates = options.candidates
        let frame = Display.flip(layout.cells[next], height: height)
        let items = candidates.map { candidate in
            HelperPicker.Item(candidate: candidate, icon: NSRunningApplication(processIdentifier: candidate.pid)?.icon,
                              current: !candidate.minimized && candidate.frame.near(layout.cells[next]))
        }
        picker.configure(items, size: frame.size, offerPermission: offer, keyboard: keyboard)
        if reset {
            hide()
            for index in slots.dropFirst() {
                let bounds = Display.flip(layout.cells[index], height: height)
                let backdrop = surface(bounds)
                backdrop.contentView = NSHostingView(rootView:
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.regularMaterial)
                        .padding(HelperCards.inset(for: bounds.size)).frame(width: bounds.width, height: bounds.height))
                backdrop.orderFrontRegardless()
                backdrops.append(backdrop)
            }
            let panel = surface(frame)
            panel.contentView = NSHostingView(rootView: HelperPickerView(picker: picker, size: frame.size))
            self.panel = panel
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func loadPreviews(_ items: [HelperCandidate]) {
        previews?.cancel()
        guard !items.isEmpty, !picker.busy, model.helperThumbnails, valid else {
            picker.images = [:]
            return
        }
        let visible = Set(items.map(\.ref))
        picker.images = picker.images.filter { visible.contains($0.key) }
        let pending = items.filter { $0.previewID != nil && picker.images[$0.ref] == nil }
        guard !pending.isEmpty else { return }
        previews = Task { [weak self] in
            // Coalesce scrolling without capturing windows that already left the viewport.
            try? await Task.sleep(for: .milliseconds(75))
            guard !Task.isCancelled else { return }
            await HelperPreviews.load(pending) { ref, image in
                self?.picker.images[ref] = image
            }
        }
    }

    private func surface(_ frame: CGRect) -> ZenPanel {
        let panel = ZenPanel()
        panel.title = "Layout Helper"
        panel.setAccessibilityLabel(panel.title)
        panel.animationBehavior = .none
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle]
        panel.level = .floating
        panel.setFrame(frame, display: false)
        return panel
    }

    /// Both the button and the Maximize shortcut target the first snapped window.
    /// Never fall through to a different focused document while this panel is visible.
    @discardableResult
    func maximizeAnchor() -> Bool {
        guard panel != nil else { return false }
        guard valid, let plan, let expected = plan.placed[plan.anchor] else { cancel(); return true }
        guard !picker.busy else { return true }
        picker.busy = true
        previews?.cancel()
        let apps = HelperCatalog.applications(), screens = Display.connected, gap = model.gap
        worker.async { [self, state, active] in
            let live = { active.withLock { $0 } }
            let windows = HelperCatalog.read(apps: apps, display: plan.layout.display, screens: screens, active: live)
            guard live(), plan.containsPlacements(in: windows) else {
                DispatchQueue.main.async { self.cancel() }
                return
            }
            let anchor = plan.anchor
            do {
                try anchor.focusForHelper(minimized: false, active: live)
                guard live(), try anchor.frame().near(expected) else { throw WindowIssue.focus }
                let issue = try state.placements.arrange(.maximize, window: anchor, screens: screens,
                                                         gap: gap, mode: .stay, whileActive: live)
                DispatchQueue.main.async {
                    guard live() else { return }
                    self.model.message = issue?.rawValue
                    self.cancel()
                }
            } catch {
                DispatchQueue.main.async { self.retry() }
            }
        }
        return true
    }

    private func select(_ ref: WindowRef) {
        guard valid, let plan, let slot = slots.first, !picker.busy,
              let item = candidates.first(where: { $0.ref == ref }) else { cancel(); return }
        picker.busy = true
        picker.message = nil
        previews?.cancel()
        let apps = HelperCatalog.applications(), screens = Display.connected
        worker.async { [self, state, active] in
            let live = { active.withLock { $0 } }
            let windows = HelperCatalog.read(apps: apps, display: plan.layout.display, screens: screens, active: live)
            let options = plan.options(windows, previous: [])
            guard live(), options?.slots.first == slot, options?.candidates.contains(item) == true else {
                DispatchQueue.main.async { [weak self] in self?.retry() }
                return
            }
            let target = plan.layout.cells[slot]
            let retained = {
                live() && plan.placed.allSatisfy { ref, frame in (try? ref.frame().near(frame)) == true }
            }
            do {
                guard retained() else { throw WindowIssue.focus }
                try ref.focusForHelper(minimized: item.minimized, active: live)
                let current = try ref.frame()
                guard retained(), current.near(item.frame) else { throw WindowIssue.focus }
                let requested = try ref.helperTarget(target, in: plan.layout.display.work, current: current)
                let result = try ref.apply(requested, current: current, whileActive: retained)
                state.placements.recordPlacement(ref, original: item.frame, result: result)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.valid else { self?.cancel(); return }
                    self.plan?.completed.insert(slot)
                    self.plan?.placed[ref] = result
                    self.picker.busy = false
                    self.hide()
                    if self.slots.count <= 1 || self.candidates.count <= 1 { self.cancel() }
                    else { self.scan() }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.retry() }
            }
        }
    }

    private func retry() {
        guard valid else { cancel(); return }
        picker.busy = false
        picker.message = "That window could not be placed. Try again."
        scan()
    }
}
