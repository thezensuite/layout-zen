import AppKit
import LayoutZenCore
import ZenCompatibility

/// Passive observation only. The preview never becomes key and never accepts clicks.
@MainActor
final class EdgeMonitor {
    let engine: WindowEngine
    private let preview: NSPanel
    private var mouse: Any?
    private var escape: Any?
    private var generation = 0
    private var pressed = false
    private var observedDrag = false
    private var confirmed = false
    private var screens = [Display]()
    private var height: CGFloat = 0
    private var lastProbe = -Double.infinity
    private var path = SnapPath()
    private let model: Model

    init(engine: WindowEngine, model: Model) {
        self.engine = engine
        self.model = model
        preview = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        preview.isReleasedWhenClosed = false
        preview.ignoresMouseEvents = true
        preview.level = .floating
        preview.isOpaque = false
        preview.hasShadow = false
        preview.hidesOnDeactivate = false
        preview.backgroundColor = .clear
        preview.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.borderWidth = 2
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
        preview.contentView = view
    }

    func start() {
        guard mouse == nil else { return }
        mouse = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
            [weak self] event in self?.receive(event)
        }
    }

    func stop() {
        if let mouse { NSEvent.removeMonitor(mouse) }
        mouse = nil
        cancel()
    }

    func cancel() {
        generation += 1
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        pressed = false
        observedDrag = false
        confirmed = false
        path = SnapPath()
        preview.orderOut(nil)
        engine.clearDrag()
    }

    private func receive(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            cancel()
            guard let primary = NSScreen.screens.first, ZenPermissions.live.isTrusted else { return }
            screens = Display.connected
            height = primary.frame.maxY
            pressed = true
            lastProbe = -.infinity
            engine.pointerDown(at: event.cgEvent?.location ?? pointer, trackDrag: model.drag,
                               trackResize: model.adjacent.contains(.dragging))
            return
        }
        guard pressed else { return }
        let p = event.cgEvent?.location ?? pointer
        let previous = path
        path.update(p, screens: screens)
        if event.type == .leftMouseUp {
            defer { cancel() }
            guard screens == Display.connected else { return }
            if model.doubleClickTitleBar,
               TitleBarClick.accepts(count: event.clickCount, flags: event.modifierFlags, dragged: observedDrag,
                                     systemActionDisabled: TitleBarClick.systemActionDisabled) {
                engine.perform(.maximize, source: .titleBar(p), model: model) { [weak self] issue in
                    if issue != .focus { self?.model.message = issue?.rawValue }
                }
                return
            }
            guard (model.drag || model.adjacent.contains(.dragging)), observedDrag else { return }
            engine.release(at: p, path: path, model: model) { [weak self] issue in
                self?.model.message = issue?.rawValue
            }
            return
        }
        observedDrag = true
        guard model.drag || model.adjacent.contains(.dragging) else { return }
        if escape == nil {
            escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                if e.keyCode == 53 { self?.cancel() }
            }
        }
        guard model.drag else { return }
        if confirmed {
            if previous.tile != path.tile || previous.screen != path.screen { update() }
            engine.followGrip()
            return
        }
        guard event.timestamp - lastProbe > 0.045 else { return }
        lastProbe = event.timestamp
        let token = generation
        engine.checkDrag(p) { [weak self] moved in
            guard let self, self.generation == token, moved else { return }
            self.confirmed = true
            self.update()
        }
    }

    private var pointer: CGPoint {
        // Quartz uses the same top-left origin as Accessibility.
        CGEvent(source: nil)?.location ?? CGPoint(x: NSEvent.mouseLocation.x, y: height - NSEvent.mouseLocation.y)
    }

    private func update() {
        guard let tile = path.tile, let screen = path.screen,
              let frame = tile.target(in: screen.work, current: screen.work, gap: model.gap) else {
            preview.orderOut(nil)
            return
        }
        preview.setFrame(Display.flip(frame, height: height), display: true)
        preview.orderFrontRegardless()
    }
}
