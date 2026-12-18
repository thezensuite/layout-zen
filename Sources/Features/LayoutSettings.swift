import SwiftUI
import LayoutZenCore
import ZenSystem
import ZenUI

private struct SpacingPreview: View {
    @Environment(\.colorScheme) private var scheme
    let tiles: [Tile]
    let gap: Double

    var body: some View {
        Canvas { context, size in
            // Use the same geometry as a drop, on a miniature desktop.
            let scale: CGFloat = 4
            let area = CGRect(origin: .zero, size: size).applying(.init(scaleX: scale, y: scale))
            context.scaleBy(x: 1 / scale, y: 1 / scale)
            for (index, tile) in tiles.enumerated() {
                guard let rect = tile.target(in: area, current: area, gap: gap) else { continue }
                let focused = index == 0
                let color = focused ? Color.accentColor : Color.secondary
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
        .frame(height: 62)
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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                spacing
                snapping
                helper
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
    }

    private var spacing: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Window spacing").font(.headline)
                Spacer()
                Text("\(Int(model.gap)) pt").monospacedDigit()
                Stepper("Window gap", value: $model.gap, in: 0...32, step: 1)
                    .labelsHidden().accessibilityValue("\(Int(model.gap)) pt")
            }
            HStack(spacing: 14) {
                SpacingPreview(tiles: [.left, .right], gap: model.gap)
                SpacingPreview(tiles: [.middleThird, .firstThird, .lastThird], gap: model.gap)
                SpacingPreview(tiles: [.bottomRight, .topLeft, .topRight, .bottomLeft], gap: model.gap)
            }
            Slider(value: Binding(get: { model.gap }, set: { model.gap = $0.rounded() }), in: 0...32)
                .accessibilityLabel("Window gap")
                .accessibilityValue("\(Int(model.gap)) pt")
        }
        .padding(.vertical, 12)
        .settingsGroup()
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
            }.frame(minHeight: 42)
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
            }.frame(minHeight: 42)
        }.settingsGroup()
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
            .frame(minHeight: 56)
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
                    }.frame(minHeight: 36)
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
                        }.frame(minHeight: 50)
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
