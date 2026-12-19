import SwiftUI
import LayoutZenCore
import ZenSystem
import ZenUI

private struct Diagram: View {
    let tile: Tile
    var highlighted = false
    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            let rim = Path(roundedRect: box, cornerRadius: 4)
            context.stroke(rim, with: .color(.secondary.opacity(0.65)), lineWidth: 1.25)
            let content = box.insetBy(dx: 2, dy: 2)
            if Tile.multipleWindows.contains(tile) {
                let scale: CGFloat = 4
                let area = CGRect(x: 0, y: 0, width: content.width * scale, height: content.height * scale)
                for (index, cell) in tile.groupTargets(in: area, gap: 0).enumerated() {
                    let rect = CGRect(x: content.minX + cell.minX / scale, y: content.minY + cell.minY / scale,
                                      width: cell.width / scale, height: cell.height / scale)
                    let tint: Color = highlighted ? .accentColor : .primary
                    context.fill(Path(roundedRect: rect.insetBy(dx: 0.6, dy: 0.6), cornerRadius: 1),
                                 with: .color(tint.opacity(index == 0 ? 0.8 : 0.36)))
                }
            } else if let r = tile.target(in: content, current: content.insetBy(dx: 6, dy: 4), gap: 0) {
                context.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(highlighted ? .accentColor : .primary.opacity(0.7)))
            }
        }
        .accessibilityHidden(true)
    }
}

struct ShortcutGroup {
    let title: String
    let tiles: [Tile]

    static let placements = [
        ShortcutGroup(title: "Halves", tiles: [.left, .right, .top, .bottom]),
        ShortcutGroup(title: "Corners", tiles: [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        ShortcutGroup(title: "Thirds", tiles: [.firstThird, .middleThird, .lastThird, .firstTwo, .middleTwo, .lastTwo])
    ]
    static let all = placements + [
        ShortcutGroup(title: "Multiple windows", tiles: Tile.multipleWindows),
        ShortcutGroup(title: "Size and position", tiles: [.maximize, .maximizeHeight, .larger, .smaller, .center, .restore]),
        ShortcutGroup(title: "Displays", tiles: [.previous, .next])
    ]
}

private extension Tile {
    @ViewBuilder var icon: some View {
        switch self {
        case .smaller: Image(systemName: "minus")
        case .larger: Image(systemName: "plus")
        case .maximizeHeight: Image(systemName: "arrow.up.and.down")
        case .maximize: Image(systemName: "arrow.up.left.and.arrow.down.right")
        case .center: Image(systemName: "rectangle.center.inset.filled")
        case .restore: Image(systemName: "arrow.uturn.backward")
        case .previous: Image(systemName: "chevron.left")
        case .next: Image(systemName: "chevron.right")
        default: Diagram(tile: self).frame(width: 26, height: 18)
        }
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
                Diagram(tile: tile, highlighted: hovered).frame(width: 37, height: 25)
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
    @State private var hoveredGroup: Tile?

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
                ForEach(ShortcutGroup.placements, id: \.title) { group in
                    HStack(spacing: 6) {
                        ForEach(group.tiles, id: \.self) { tile in
                            TileButton(tile: tile, shortcut: model.conflicts.contains(tile) ? nil : model.keys[tile]?.label,
                                       perform: perform)
                        }
                    }
                }
                multipleWindows
                HStack {
                    action(.smaller)
                    action(.larger)
                    action(.maximizeHeight)
                }
                HStack {
                    action(.maximize)
                    action(.center)
                    action(.restore)
                }
                Divider()
                HStack {
                    action(.previous)
                    Spacer()
                    action(.next)
                }
                if let message = model.message { ZenHint(message) }
            }
        }.padding(15).frame(width: 356).zenPanelStyle()
    }

    private var multipleWindows: some View {
        VStack(spacing: 5) {
            HStack {
                Text("Multiple windows").fontWeight(.medium)
                Spacer()
                if let tile = hoveredGroup {
                    Text(tile.title)
                    if let key = model.keys[tile], !model.conflicts.contains(tile) {
                        Text(key.label)
                    }
                }
            }.font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(Tile.multipleWindows, id: \.self) { tile in
                    let active = hoveredGroup == tile
                    Button { perform(tile) } label: {
                        Diagram(tile: tile, highlighted: active)
                            .frame(width: 31, height: 22)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(active ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.055),
                                        in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tile.title).accessibilityIdentifier("tile." + tile.rawValue)
                    .help(tile.title + " — arrange the frontmost windows on this display")
                    .onHover { entered in
                        if entered { hoveredGroup = tile } else if active { hoveredGroup = nil }
                    }
                }
            }
        }
    }

    private func action(_ tile: Tile) -> some View {
        Button { perform(tile) } label: { Label { Text(tile.title) } icon: { tile.icon } }
            .controlSize(.small).help(model.keys[tile]?.label ?? tile.title)
            .accessibilityIdentifier("tile." + tile.rawValue)
    }
}

@MainActor
struct ProductSettings: View {
    @ObservedObject var model: Model
    @ObservedObject var services: ZenServices
    var initial: ZenSection = .primary

    var body: some View {
        ZenSettings(tabs: ZenTabs("Layouts", "Shortcuts"), services: services, height: 526,
                    accessibilityHint: "Allow LayoutZen to move and resize the focused window.", initial: initial) { tab in
            if tab == .primary { LayoutSettings(model: model, services: services) } else { shortcuts }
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

    private var shortcuts: some View {
        let inset: CGFloat = 20
        return VStack(spacing: 0) {
            HStack {
                ZenHint("Click a shortcut to change it.")
                Button("Reset All") { model.reset() }.controlSize(.small)
            }.padding(.horizontal, inset).padding(.vertical, 8)
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(ShortcutGroup.all, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.title).font(.headline).accessibilityAddTraits(.isHeader)
                            VStack(spacing: 0) {
                                ForEach(group.tiles, id: \.self) { tile in
                                    if tile != group.tiles.first { Divider().padding(.leading, 36) }
                                    shortcutRow(tile)
                                }
                            }.settingsGroup()
                        }
                    }
                }
                // Keep the cards aligned with Reset All when macOS reserves a scrollbar gutter.
                .frame(width: ZenMetrics.settingsWidth - 2 * inset)
                .padding(.leading, inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        }
        .onChange(of: model.shortcutWarning) { _, warning in
            if let warning, model.recording != nil, !services.isPreview {
                AccessibilityNotification.Announcement(warning).post()
            }
        }
        .onDisappear { model.recording = nil }
    }

    private func shortcutRow(_ tile: Tile) -> some View {
        HStack(spacing: 10) {
            tile.icon.frame(width: 26).accessibilityHidden(true)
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
                    .font(.system(size: 13, weight: .medium)).frame(minWidth: 76)
            }
            .tint(model.recording == tile ? Color.accentColor : nil)
            .accessibilityLabel("Record " + tile.title)
            .accessibilityValue(model.recording == tile ? "Recording"
                                : model.keys[tile]?.accessibilityLabel ?? "Unassigned")
            .accessibilityHint(model.recording == tile
                ? model.shortcutWarning ?? "Press keys or Escape to cancel." : "")
            Button { model.assign(nil, to: tile) } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }.buttonStyle(.plain).disabled(model.keys[tile] == nil).accessibilityLabel("Clear " + tile.title)
        }.frame(minHeight: 38)
    }
}
