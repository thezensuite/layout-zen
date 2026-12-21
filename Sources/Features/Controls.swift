import SwiftUI
import LayoutZenCore
import ZenSystem
import ZenUI

private struct Diagram: View {
    let tile: Tile
    var body: some View {
        // Static paths also render in hosts without a Metal device.
        GeometryReader { geometry in
            let box = CGRect(origin: .zero, size: geometry.size).insetBy(dx: 1, dy: 1)
            Path(roundedRect: box, cornerRadius: 4)
                .stroke(Color.secondary.opacity(0.65), lineWidth: 1.25)
            let content = box.insetBy(dx: 2, dy: 2)
            if let r = tile.target(in: content, current: content.insetBy(dx: 6, dy: 4), gap: 0) {
                Path(roundedRect: r, cornerRadius: 2).fill(Color.accentColor)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct TileButton: View {
    let tile: Tile
    let shortcut: String?
    let perform: (Tile) -> Void
    @State private var hovered = false
    var body: some View {
        Button { perform(tile) } label: {
            VStack(spacing: 5) {
                Diagram(tile: tile).frame(width: 37, height: 25)
                Text(shortcut ?? "—").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 59)
            .background(hovered ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(tile.title).accessibilityIdentifier("tile." + tile.rawValue)
            .help(tile.title).onHover { hovered = $0 }
    }
}

@MainActor
struct PrimaryPanel: View {
    @ObservedObject var model: Model
    @ObservedObject var services: ZenServices
    let perform: (Tile) -> Void
    let settings: () -> Void

    var body: some View {
        VStack(spacing: 11) {
            HStack {
                Text("LayoutZen").font(.headline)
                Spacer()
                ZenSettingsButton(action: settings)
            }
            if !services.trusted {
                ZenHint("Allow Accessibility to move and resize windows.")
                Button("Enable Accessibility…") { ZenAccessibility.openSettings() }
                    .buttonStyle(.borderedProminent)
            } else {
                ForEach([[Tile.left, .right, .top, .bottom],
                         [.topLeft, .topRight, .bottomLeft, .bottomRight],
                         [.firstThird, .middleThird, .lastThird, .firstTwo, .middleTwo, .lastTwo]], id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { tile in
                            TileButton(tile: tile, shortcut: model.conflicts.contains(tile) ? nil : model.keys[tile]?.label,
                                       perform: perform)
                        }
                    }
                }
                HStack {
                    action(.smaller, "minus")
                    action(.larger, "plus")
                    action(.maximizeHeight, "arrow.up.and.down")
                }
                HStack {
                    action(.maximize, "arrow.up.left.and.arrow.down.right")
                    action(.center, "rectangle.center.inset.filled")
                    action(.restore, "arrow.uturn.backward")
                }
                Divider()
                HStack {
                    action(.previous, "chevron.left")
                    Spacer()
                    action(.next, "chevron.right")
                }
                if let message = model.message { ZenHint(message) }
            }
        }.padding(15).frame(width: 356).zenPanelStyle()
    }

    private func action(_ tile: Tile, _ symbol: String) -> some View {
        Button { perform(tile) } label: { Label(tile.title, systemImage: symbol) }
            .controlSize(.small).help(model.keys[tile]?.label ?? tile.title)
            .accessibilityIdentifier("tile." + tile.rawValue)
    }
}

@MainActor
struct ProductSettings: View {
    @ObservedObject var model: Model
    @ObservedObject var services: ZenServices
    var initial: ZenSection = .primary
    @State private var offerHelperPreviews = false

    var body: some View {
        ZenSettings(tabs: ZenTabs("Layouts", "Shortcuts"), services: services, height: 526,
                    accessibilityHint: "Allow LayoutZen to move and resize the focused window.", initial: initial) { tab in
            if tab == .primary { layouts } else { shortcuts }
        } footer: {
            if model.recording != nil {
                if let warning = model.shortcutWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("shortcut.warning")
                } else {
                    Label("Press keys or Esc to cancel", systemImage: "keyboard")
                }
            } else if !services.trusted {
                Button { if !services.isPreview { ZenAccessibility.openSettings() } } label: {
                    Label("Enable Accessibility…", systemImage: "hand.raised")
                }.foregroundStyle(Color.accentColor)
            } else if !model.conflicts.isEmpty {
                Label("Shortcut conflicts: " + String(model.conflicts.count), systemImage: "exclamationmark.triangle")
            } else {
                Label("Ready", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
        }
    }

    private var layouts: some View {
        Form {
            Section("Window spacing") {
                HStack(spacing: 17) {
                    HStack(spacing: 2 + model.gap/5) {
                        RoundedRectangle(cornerRadius: 3).fill(.tint)
                        VStack(spacing: 2 + model.gap/5) {
                            ForEach(0..<2, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.38))
                            }
                        }
                    }.padding(3 + model.gap/5).frame(width: 94, height: 62)
                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                        .accessibilityHidden(true)
                    VStack {
                        HStack {
                            Text("Gap")
                            Spacer()
                            Text(String(Int(model.gap)) + " pt").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: Binding(get: { model.gap }, set: { model.gap = $0.rounded() }), in: 0...32)
                            .labelsHidden()
                            .accessibilityLabel("Window gap")
                    }
                }.padding(.vertical, 5)
            }
            Section("Window controls") {
                Toggle("Drag windows to snap", isOn: $model.drag)
                if model.drag {
                    ZenHint("Drag to edges or corners. Slide from an outer third to the middle for ⅔. Esc cancels. For duplicate previews, turn off macOS tiling in Desktop & Dock.")
                }
                Toggle(isOn: Binding(get: { model.layoutHelper }, set: { enabled in
                    model.layoutHelper = enabled
                    offerHelperPreviews = enabled && !model.helperThumbnails && !services.isPreview
                })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Layout Helper")
                        Text(model.stageManager ? "Unavailable while Stage Manager is on."
                             : "Choose windows to fill empty spaces after snapping.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("layoutHelper")
                .disabled(model.stageManager && !model.layoutHelper)
                .alert("Enable window thumbnails?", isPresented: $offerHelperPreviews) {
                    Button("Enable Window Thumbnails…") { model.requestThumbnails?() }
                    Button("Use Icons and Titles", role: .cancel) {}
                } message: {
                    Text("Thumbnails use Screen Recording access. Layout Helper works with icons and titles alone. Images stay in memory only while you choose a window.")
                }
                if model.layoutHelper && !model.stageManager {
                    Toggle("Also show for shortcuts and menu commands", isOn: $model.helperCommands)
                        .accessibilityIdentifier("helperCommands")
                    Toggle("Window thumbnails", isOn: Binding(
                        get: { model.helperThumbnails },
                        set: { enabled in
                            if enabled { model.requestThumbnails?() }
                            else { model.helperThumbnails = false }
                        }))
                        .accessibilityIdentifier("helperThumbnails")
                    ZenHint("Thumbnails need Screen Recording access. Icons and titles work without it.")
                }
                Picker("Repeated shortcuts", selection: $model.repeatMode) {
                    ForEach(RepeatMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                ZenHint(model.repeatMode.hint)
            }
        }
    }

    private var shortcuts: some View {
        Form {
            Section {
                HStack {
                    Text("Keyboard shortcuts")
                    Spacer()
                    Button("Reset All") { model.reset() }.controlSize(.small)
                }
            }
            Section("Arrange the focused window") {
                ForEach(Tile.allCases, id: \.self) { tile in
                    HStack {
                        Text(tile.title)
                        Spacer()
                        if model.conflicts.contains(tile) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .help("Unavailable. Choose another shortcut.")
                        }
                        Button {
                            model.recording = model.recording == tile ? nil : tile
                        } label: {
                            Text(model.recording == tile ? "Type keys…" : model.keys[tile]?.label ?? "Record")
                                .frame(minWidth: 84)
                        }.accessibilityLabel("Record " + tile.title)
                            .accessibilityValue(model.recording == tile ? "Recording"
                                                : model.keys[tile]?.accessibilityLabel ?? "Unassigned")
                            .accessibilityHint(model.recording == tile
                                ? model.shortcutWarning ?? "Press keys or Escape to cancel." : "")
                        Button { model.assign(nil, to: tile) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }.buttonStyle(.plain).disabled(model.keys[tile] == nil).accessibilityLabel("Clear " + tile.title)
                    }
                }
            }
        }
        .onChange(of: model.shortcutWarning) { _, warning in
            if let warning, model.recording != nil, !services.isPreview {
                AccessibilityNotification.Announcement(warning).post()
            }
        }
        .onDisappear { model.recording = nil }
    }
}
