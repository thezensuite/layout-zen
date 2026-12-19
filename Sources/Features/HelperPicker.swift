import SwiftUI
import LayoutZenCore

@MainActor
final class HelperPicker: ObservableObject {
    struct Item: Identifiable {
        let candidate: HelperCandidate
        let icon: NSImage?
        let current: Bool
        var id: WindowRef { candidate.ref }
    }

    @Published private(set) var items = [Item]()
    @Published private(set) var frames = [CGRect]()
    @Published private(set) var documentHeight: CGFloat = 0
    @Published private(set) var focused: WindowRef?
    @Published var images = [WindowRef: NSImage]()
    @Published var message: String?
    @Published var offerPermission = true
    @Published var busy = false
    var choose: ((WindowRef) -> Void)?
    var dismiss: (() -> Void)?
    var maximize: (() -> Void)?
    var enablePreviews: (() -> Void)?
    var visibleChanged: (([HelperCandidate]) -> Void)?
    private var viewport = CGRect.zero
    private var visible = [HelperCandidate]()
    private var keyboard = false

    func configure(_ items: [Item], size: CGSize, offerPermission: Bool, keyboard: Bool) {
        // A minimized or retitled document must not inherit its last thumbnail.
        if !images.isEmpty {
            let unchanged = Set(items.compactMap { item in
                self.items.contains { $0.candidate == item.candidate } ? item.id : nil
            })
            images = offerPermission ? [:] : images.filter { unchanged.contains($0.key) }
        }
        self.items = items
        self.offerPermission = offerPermission
        self.keyboard = keyboard
        let margin = HelperCards.inset(for: size)
        let horizontal = min(24, size.width / 8)
        let height = size.height - 2 * margin - (offerPermission ? 48 : 0)
        let width = max(1, size.width - 2 * (margin + horizontal))
        let result = HelperCards.arrange(sizes: items.map(\.candidate.frame.size),
            in: CGSize(width: width, height: max(1, height - 68)), compact: offerPermission,
            expandedCards: items.map { $0.candidate.minimized || $0.candidate.previewID == nil })
        frames = result.frames.map { $0.offsetBy(dx: horizontal, dy: 44) }
        documentHeight = result.height + 68
        updateViewport(viewport)
        if !keyboard { focused = nil }
        else if !items.contains(where: { $0.id == focused }) { focused = items.first?.id }
    }

    /// Request only cards that are actually inside the scrolling viewport.
    func updateViewport(_ bounds: CGRect) {
        viewport = bounds
        let next = offerPermission ? [] : zip(items, frames).compactMap { item, frame in
            frame.intersects(bounds) ? item.candidate : nil
        }
        guard next != visible else { return }
        visible = next
        visibleChanged?(next)
    }

    var usesKeyboard: Bool { keyboard }

    func maximizeOriginal() {
        guard !busy, !items.isEmpty else { return }
        maximize?()
    }

    func select(_ ref: WindowRef, mouse: Bool) {
        guard !busy, items.contains(where: { $0.id == ref }) else { return }
        if mouse { keyboard = false; focused = nil }
        choose?(ref)
    }

    /// Like Rectangle, a first arrow or Tab after a drag reveals focus without moving it.
    func key(_ code: UInt16, shift: Bool = false) -> Bool {
        if code == 53 { dismiss?(); return true }
        guard !busy, let first = items.first else { return false }
        let activation = [36, 49, 76].contains(code)
        guard activation || [48, 123, 124, 125, 126].contains(code) else { return false }
        keyboard = true
        if activation { select(focused ?? first.id, mouse: false); return true }
        guard let index = items.firstIndex(where: { $0.id == focused }) else {
            focused = first.id
            return true
        }
        if code == 125 || code == 126 {
            let origin = frames[index]
            let candidates = frames.indices.filter {
                code == 125 ? frames[$0].midY > origin.midY + 1 : frames[$0].midY < origin.midY - 1
            }
            func distance(_ i: Int) -> CGFloat {
                2 * abs(frames[i].midY - origin.midY) + abs(frames[i].midX - origin.midX)
            }
            if let next = candidates.min(by: { distance($0) < distance($1) }) { focused = items[next].id }
        } else {
            let backward = code == 123 || (code == 48 && shift)
            focused = items[(index + (backward ? -1 : 1) + items.count) % items.count].id
        }
        return true
    }
}

/// Give each card a real document frame so keyboard focus scrolls to its visible position.
private struct CardLayout: Layout {
    let frames: [CGRect]
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}

@MainActor
struct HelperPickerView: View {
    @ObservedObject var picker: HelperPicker
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        CardLayout(frames: picker.frames, height: picker.documentHeight) {
                            ForEach(picker.items) { item in
                                HelperCard(item: item, image: picker.images[item.id],
                                           focused: picker.focused == item.id) {
                                    picker.select(item.id, mouse: true)
                                }
                                .id(item.id)
                            }
                        }
                        .background {
                            GeometryReader { document in
                                let y = document.frame(in: .named("helperViewport")).minY
                                let height = size.height - 2 * HelperCards.inset(for: size) - (picker.offerPermission ? 48 : 0)
                                Color.clear.contentShape(Rectangle()).onTapGesture { picker.dismiss?() }
                                    .onChange(of: CGRect(x: 0, y: -y, width: size.width, height: max(1, height)),
                                              initial: true) { _, bounds in picker.updateViewport(bounds) }
                            }
                        }
                    }
                    .coordinateSpace(name: "helperViewport")
                    .onChange(of: picker.focused) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
                if picker.offerPermission {
                    Button("Enable Window Thumbnails…") { picker.enablePreviews?() }
                        .lineLimit(1).frame(height: 48)
                        .help("Thumbnails need Screen Recording access. Icons and titles work without it.")
                }
            }
            .disabled(picker.busy)
            if let message = picker.message {
                Text(message).font(.callout).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 18).padding(.trailing, 88).padding(.top, 12)
            }
            HStack(spacing: 6) {
                if picker.busy { ProgressView().controlSize(.small) }
                Button { picker.maximizeOriginal() } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 28, height: 28).background(.thinMaterial, in: Circle())
                }
                .disabled(picker.busy)
                .accessibilityLabel("Maximize the first window")
                .accessibilityIdentifier("helper.maximize")
                .help("Maximize the first window and close Layout Helper")
                Button { picker.dismiss?() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 28, height: 28).background(.thinMaterial, in: Circle())
                }.accessibilityLabel("Dismiss Layout Helper").help("Dismiss (Escape)")
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).padding(9)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.12)))
        .padding(HelperCards.inset(for: size))
        .frame(width: size.width, height: size.height)
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { picker.dismiss?() })
    }
}

private struct HelperCard: View {
    let item: HelperPicker.Item
    let image: NSImage?
    let focused: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        let status = item.candidate.minimized ? "Minimized" : item.current ? "Current window" : ""
        let highlighted = focused || hovering
        Button(action: select) {
            VStack(spacing: 0) {
                ZStack {
                    if let image {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else if let icon = item.icon {
                        Image(nsImage: icon).resizable().scaledToFit().frame(maxWidth: 64, maxHeight: 64)
                    } else {
                        Image(systemName: "macwindow").font(.system(size: 34)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if !status.isEmpty {
                        Text(status).font(.caption.weight(.medium)).padding(.horizontal, 9).padding(.vertical, 4)
                            .background(.regularMaterial, in: Capsule()).padding(.bottom, 5)
                    }
                }
                HStack(spacing: 7) {
                    if image != nil, let icon = item.icon {
                        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                    }
                    Text(item.candidate.title).font(.system(size: 13, weight: .medium))
                        .lineLimit(1).truncationMode(.middle)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity).frame(height: HelperCards.titleHeight)
                .background(.primary.opacity(0.045))
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.85))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(highlighted ? Color.accentColor : .primary.opacity(0.12), lineWidth: highlighted ? 3 : 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).focusable(false)
            .onHover { hovering = $0 }
            .help(item.candidate.title)
            .accessibilityLabel(item.candidate.title)
            .accessibilityValue(status)
            .accessibilityAddTraits(focused ? .isSelected : [])
    }
}
