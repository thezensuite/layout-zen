import SwiftUI
import LayoutZenCore
import ZenSystem
import ZenUI

private struct SpacingPreview: View {
    @Environment(\.colorScheme) private var scheme
    let tiles: [Tile]
    let gap: Double
    let adjusting: Bool

    var body: some View {
        Canvas { context, size in
            // Use the same geometry as a drop, on a miniature desktop.
            let scale: CGFloat = 4
            let area = CGRect(origin: .zero, size: size).applying(.init(scaleX: scale, y: scale))
            context.scaleBy(x: 1 / scale, y: 1 / scale)
            for (index, tile) in tiles.enumerated() {
                guard let rect = tile.target(in: area, current: area, gap: gap) else { continue }
                let focused = index == 0
                let color: Color = focused ? (adjusting ? .accentColor : .primary.opacity(0.78)) : .secondary
                let window = Path(roundedRect: rect.insetBy(dx: 2, dy: 2), cornerRadius: 4 * scale)
                let surface = Color(nsColor: .textBackgroundColor)
                context.fill(window, with: .color(surface.opacity(scheme == .dark ? 0.56 : 0.85)))
                if focused {
                    context.fill(window, with: .color(color.opacity(scheme == .dark ? 0.50 : 0.21)))
                }
                let bar = CGRect(x: rect.minX + 2, y: rect.minY + 2, width: rect.width - 4, height: 10 * scale)
                context.drawLayer { layer in
                    layer.clip(to: window)
                    layer.fill(Path(bar), with: .color(color.opacity(focused ? 0.24 : 0.13)))
                }
                context.stroke(window, with: .color(color.opacity(focused ? 0.9 : 0.40)), lineWidth: 3)
                for dot in 0..<3 {
                    let bounds = CGRect(x: rect.minX + CGFloat(4 + 4 * dot) * scale,
                                        y: rect.minY + 4 * scale, width: 2 * scale, height: 2 * scale)
                    context.fill(Path(ellipseIn: bounds), with: .color(color.opacity(0.9)))
                }
            }
        }
        .frame(height: 48)
        .accessibilityHidden(true)
    }
}

extension View {
    func settingsGroup() -> some View {
        padding(.horizontal, 14)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }
}

@MainActor
struct LayoutSettings: View {
    @ObservedObject var model: Model
    @ObservedObject var services: ZenServices
    @State private var offerHelperPreviews = false
    @State private var showSnapHelp = false
    @State private var showTitleHelp = false
    @State private var adjusting = false
    @State private var needsTitleSetup = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                spacing
                snapping
                helper
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .onAppear { checkTitleSetting() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            checkTitleSetting()
        }
        .onChange(of: model.doubleClickTitleBar) { _, _ in
            checkTitleSetting()
            showTitleHelp = needsTitleSetup
        }
    }

    private var spacing: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Window spacing").font(.headline)
                Spacer()
                Text("\(Int(model.gap)) pt").monospacedDigit()
                Stepper("Window gap", value: $model.gap, in: 0...32, step: 1, onEditingChanged: { adjusting = $0 })
                    .labelsHidden().accessibilityValue("\(Int(model.gap)) pt")
            }
            HStack(spacing: 14) {
                SpacingPreview(tiles: [.left, .right], gap: model.gap, adjusting: adjusting)
                SpacingPreview(tiles: [.middleThird, .firstThird, .lastThird], gap: model.gap, adjusting: adjusting)
                SpacingPreview(tiles: [.bottomRight, .topLeft, .topRight, .bottomLeft], gap: model.gap, adjusting: adjusting)
            }
            Slider(value: Binding(get: { model.gap }, set: { model.gap = $0.rounded() }),
                   in: 0...32, onEditingChanged: { adjusting = $0 })
                .accessibilityLabel("Window gap")
                .accessibilityValue("\(Int(model.gap)) pt")
        }
        .padding(.vertical, 8)
        .settingsGroup()
    }

    private var adjacentSummary: String {
        switch model.adjacent {
        case []: "Off"
        case .dragging: "Dragging edges"
        case .resizing: "Larger and Smaller"
        case .cycling: "Cycling sizes"
        case [.dragging, .resizing, .cycling]: "All three"
        default: "Two actions"
        }
    }

    private func option(_ flag: AdjacentOptions) -> Binding<Bool> {
        Binding(get: { model.adjacent.contains(flag) }, set: { enabled in
            if enabled { model.adjacent.insert(flag) } else { model.adjacent.remove(flag) }
        })
    }

    private var adjacent: some View {
        HStack {
            icon("arrow.left.and.right.square")
            Text("Resize adjacent windows")
            Spacer()
            Menu(adjacentSummary) {
                Toggle("After dragging a window edge", isOn: option(.dragging))
                Toggle("When using Larger or Smaller", isOn: option(.resizing))
                Toggle("When cycling half or corner sizes", isOn: option(.cycling))
            }
            .fixedSize()
            .accessibilityLabel("Resize adjacent windows")
            .accessibilityValue(adjacentSummary)
            .accessibilityIdentifier("adjacent")
            .help("Keep neighboring windows aligned when you resize a window.")
        }.frame(minHeight: 30)
    }

    private var snapping: some View {
        VStack(spacing: 0) {
            HStack {
                icon("cursorarrow.motionlines")
                Text("Drag to snap")
                Button { showSnapHelp.toggle() } label: {
                    Image(systemName: "info.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("How to snap windows")
                .popover(isPresented: $showSnapHelp) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Drag to snap").font(.headline)
                        Text("Drag to an edge or corner. For two thirds, slide from an outer third to the middle. Press Esc to cancel.")
                        ZenHint("Seeing two previews? Turn off macOS tiling in Desktop & Dock.")
                    }.fixedSize(horizontal: false, vertical: true).frame(width: 245).padding()
                }
                Spacer()
                Toggle("Drag to snap", isOn: $model.drag).labelsHidden()
            }.frame(minHeight: 30)
            Divider().padding(.leading, 26)
            HStack {
                icon("repeat")
                Text("Repeated shortcuts")
                Spacer()
                Picker("Repeated shortcuts", selection: $model.repeatMode) {
                    ForEach(RepeatMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden().fixedSize().help(model.repeatMode.hint)
                .accessibilityHint(model.repeatMode.hint)
            }.frame(minHeight: 30)
            Divider().padding(.leading, 26)
            adjacent
            Divider().padding(.leading, 26)
            HStack {
                icon("arrow.up.left.and.arrow.down.right")
                Text("Double-click title bar to maximize")
                Button { showTitleHelp.toggle() } label: {
                    Image(systemName: needsTitleSetup ? "exclamationmark.triangle" : "info.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Set up title bar double-click")
                .popover(isPresented: $showTitleHelp) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Maximize and restore").font(.headline)
                        Text("In System Settings → Desktop & Dock, set window title bar double-click to No Action (Do Nothing on older versions).")
                        ZenHint("Double-click an empty part of the title bar to maximize. Double-click again to go back.")
                    }.fixedSize(horizontal: false, vertical: true).frame(width: 260).padding()
                }
                Spacer()
                Toggle("Double-click title bar to maximize", isOn: $model.doubleClickTitleBar)
                    .labelsHidden().accessibilityIdentifier("doubleClickTitleBar")
            }.frame(minHeight: 30)
            Divider().padding(.leading, 26)
            HStack {
                icon("arrow.uturn.backward")
                Text("Repeat Maximize shortcut to restore")
                Spacer()
                Toggle("Repeat Maximize shortcut to restore", isOn: $model.repeatMaximize)
                    .labelsHidden().accessibilityIdentifier("repeatMaximize")
                    .help("Press Maximize again to return to the previous size and position.")
            }.frame(minHeight: 30)
        }.settingsGroup()
    }

    private func checkTitleSetting() {
        needsTitleSetup = model.doubleClickTitleBar && !services.isPreview && !TitleBarClick.systemActionDisabled
    }

    private var helperHint: String {
        model.stageManager ? "Unavailable while Stage Manager is on." : "Pick a window to fill the next open space."
    }

    private var helper: some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(get: { model.layoutHelper }, set: { enabled in
                model.layoutHelper = enabled
                offerHelperPreviews = enabled && !model.helperThumbnails && !services.isPreview
            })) {
                HStack {
                    icon("rectangle.split.2x1")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Layout Helper")
                        ZenHint(helperHint)
                    }
                    Spacer()
                }
            }
            .frame(minHeight: 46)
            .accessibilityLabel("Layout Helper").accessibilityHint(helperHint)
            .accessibilityIdentifier("layoutHelper")
            .disabled(model.stageManager && !model.layoutHelper)
            .alert("Enable window thumbnails?", isPresented: $offerHelperPreviews) {
                Button("Enable Window Thumbnails…") { model.requestThumbnails?() }
                Button("Use Icons and Titles", role: .cancel) {}
            } message: {
                Text("Thumbnails use Screen Recording access. Layout Helper works with icons and titles alone. Images stay in memory only while you choose a window.")
            }
            if model.layoutHelper && !model.stageManager {
                VStack(spacing: 0) {
                    Divider()
                    Toggle(isOn: $model.helperCommands) {
                        Text("Also show for shortcuts and menu commands")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(minHeight: 32)
                    .accessibilityLabel("Also show for shortcuts and menu commands")
                    .accessibilityIdentifier("helperCommands")
                    Divider()
                    Toggle(isOn: Binding(
                        get: { model.helperThumbnails },
                        set: { enabled in
                            if enabled { model.requestThumbnails?() }
                            else { model.helperThumbnails = false }
                        })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Window thumbnails")
                                ZenHint("Requires Screen Recording access.")
                            }
                        }.frame(minHeight: 42)
                    .accessibilityLabel("Window thumbnails").accessibilityHint("Requires Screen Recording access.")
                    .accessibilityIdentifier("helperThumbnails")
                }.padding(.leading, 26)
            }
        }.settingsGroup()
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).frame(width: 18).accessibilityHidden(true)
    }
}
