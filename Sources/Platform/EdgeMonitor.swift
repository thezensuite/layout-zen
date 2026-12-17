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
    private var confirmed = false
    private var screens = [Display]()
    private var height: CGFloat = 0
    private var lastProbe = -Double.infinity
    private var pending: (Tile, Display)?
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
        confirmed = false
        pending = nil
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
            engine.startDrag(pointer)
            return
        }
        guard pressed else { return }
        let p = pointer
        if event.type == .leftMouseUp {
            defer { cancel() }
            guard let (tile, screen) = zone(p), screens == Display.connected else { return }
            engine.perform(tile, gap: model.gap, cycle: false, drop: (screen, p)) { [weak self] issue in
                self?.model.message = issue?.rawValue
            }
            return
        }
        if escape == nil {
            escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                if e.keyCode == 53 { self?.cancel() }
            }
        }
        if confirmed { update(p); return }
        guard event.timestamp - lastProbe > 0.045 else { return }
        lastProbe = event.timestamp
        let token = generation
        engine.checkDrag(p) { [weak self] moved in
            guard let self, self.generation == token, moved else { return }
            self.confirmed = true
            self.update(self.pointer)
        }
    }

    private var pointer: CGPoint {
        // Quartz uses the same top-left origin as Accessibility.
        CGEvent(source: nil)?.location ?? CGPoint(x: NSEvent.mouseLocation.x, y: height - NSEvent.mouseLocation.y)
    }

    private func zone(_ point: CGPoint) -> (Tile, Display)? {
        for s in screens {
            if let tile = Tile.edge(at: point, screen: s.bounds) { return (tile, s) }
        }
        return nil
    }

    private func update(_ point: CGPoint) {
        guard let (tile, screen) = zone(point) else {
            if pending != nil { preview.orderOut(nil); pending = nil }
            return
        }
        guard pending?.0 != tile || pending?.1 != screen,
              let frame = tile.target(in: screen.work, current: screen.work, gap: model.gap) else { return }
        pending = (tile, screen)
        preview.setFrame(Display.flip(frame, height: height), display: true)
        preview.orderFrontRegardless()
    }
}
