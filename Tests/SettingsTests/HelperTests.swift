import AppKit
import LayoutZenCore
import SwiftUI
import XCTest
import ZenSystem
@testable import LayoutZenModule

final class HelperTests: XCTestCase {
    let bounds = CGRect(x: 0, y: 0, width: 1600, height: 900)
    let floating = CGRect(x: 305, y: 288, width: 610, height: 470)

    // Inert identifiers only. No test reads or writes another process's AX tree.
    private func candidate(_ number: Int32, frame: CGRect? = nil, minimized: Bool = false,
                           group: String? = nil, title: String? = nil) -> HelperCandidate {
        let pid = 300_000 + number
        let handle = AXUIElementCreateApplication(pid)
        return HelperCandidate(ref: WindowRef(app: handle, window: handle), pid: pid,
                               group: group ?? String(number), title: title ?? "Document \(number)",
                               frame: frame ?? floating, minimized: minimized, previewID: nil)
    }

    func testBatchPutsFocusedDocumentFirstAndUsesStackingOrderWithoutSubstitutions() throws {
        let display = Display(bounds: bounds, work: bounds)
        let first = candidate(1, group: "Editor"), second = candidate(2, group: "Editor")
        let fixed = candidate(3), third = candidate(4), extra = candidate(5)
        let windows = [candidate(6, minimized: true), fixed, second, first, second, third, extra]
        let batch = WindowBatch(anchor: first.ref, display: display, candidates: windows)
        let pair = try batch.layout(.leftAndRight, gap: 11) { $0 != fixed.ref }
        XCTAssertEqual(pair.map(\.window), [first.ref, second.ref])
        XCTAssertEqual(pair.map(\.target), Tile.leftAndRight.groupTargets(in: bounds, gap: 11))
        let three = try batch.layout(.rightAndQuarters, gap: 0) { $0 != fixed.ref }
        XCTAssertEqual(three.map(\.window), [first.ref, second.ref, third.ref])
        XCTAssertThrowsError(try batch.layout(.sixthsTiles, gap: 0) { _ in true }) {
            XCTAssertEqual($0 as? WindowIssue, .insufficient)
        }
        XCTAssertThrowsError(try batch.layout(.topAndBottom, gap: 0) { $0 != first.ref }) {
            XCTAssertEqual($0 as? WindowIssue, .fixed)
        }
        let gone = WindowBatch(anchor: first.ref, display: display, candidates: [second, third])
        XCTAssertThrowsError(try gone.layout(.leftAndRight, gap: 0) { _ in true }) {
            XCTAssertEqual($0 as? WindowIssue, .focus)
        }
    }

    func testOverlappingWindowsOfOneAppRequireVisiblePeers() throws {
        let display = Display(bounds: bounds, work: bounds)
        let a = candidate(1)
        func sibling(_ number: Int32) -> HelperCandidate {
            HelperCandidate(ref: candidate(number).ref, pid: a.pid, group: a.group, title: a.title,
                            frame: a.frame, minimized: false, previewID: nil)
        }
        let b = sibling(2)
        let batch = WindowBatch(anchor: a.ref, display: display, candidates: [a, b])
        let visible = [1, 2].map { HelperCatalog.Surface(id: CGWindowID($0), pid: a.pid, frame: a.frame, title: nil) }
        XCTAssertEqual(try batch.surfaceIDs(for: b.ref, visible: visible), [1, 2])
        XCTAssertThrowsError(try batch.surfaceIDs(for: b.ref, visible: [visible[0]]))
        let ambiguous = WindowBatch(anchor: a.ref, display: display, candidates: [a, b, sibling(3)])
        XCTAssertThrowsError(try ambiguous.surfaceIDs(for: b.ref, visible: visible))
    }

    func testBatchResizeDefendsAgainstStackedAndMinimizedNeighbors() throws {
        let display = Display(bounds: bounds, work: bounds)
        let cells = Tile.leftAndQuarters.groupTargets(in: bounds, gap: 9)
        let before = cells[0]
        var after = before
        after.size.width += 94
        let anchor = candidate(1, frame: after)
        let upper = candidate(2, frame: cells[1]), lower = candidate(3, frame: cells[2])
        let windows = [anchor, candidate(4, frame: cells[2], minimized: true), upper, lower, candidate(5, frame: cells[1])]
        let batch = WindowBatch(anchor: anchor.ref, display: display, candidates: windows)
        let resize = try XCTUnwrap(AdjacentResize(original: before, result: after, work: bounds, gap: 9))
        let moves = batch.adjacent(resize)
        XCTAssertEqual(moves.map(\.window), [upper.ref, lower.ref])
        XCTAssertTrue(moves.allSatisfy { $0.target.minX == after.maxX + 9 })
    }

    @MainActor func testHelperIsOptInPerSourceAndRespectsStageManager() throws {
        let domain = "test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let model = Model(defaults: defaults)
        XCTAssertFalse(model.layoutHelper)
        XCTAssertFalse(model.helperCommands)
        XCTAssertFalse(model.helperThumbnails)
        for source: WindowSource in [.drag, .shortcut, .menu] {
            XCTAssertFalse(model.allowsHelper(source))
        }
        model.layoutHelper = true
        XCTAssertTrue(model.allowsHelper(.drag))
        XCTAssertFalse(model.allowsHelper(.shortcut))
        XCTAssertFalse(model.allowsHelper(.menu))
        model.helperCommands = true
        model.drag = false
        let next = Model(defaults: defaults)
        XCTAssertFalse(next.allowsHelper(.drag))
        XCTAssertTrue(next.allowsHelper(.menu))
        XCTAssertTrue(next.allowsHelper(.shortcut))
        next.stageManager = true
        XCTAssertFalse(next.allowsHelper(.menu))
        next.stageManager = false
        next.recording = .left
        XCTAssertFalse(next.allowsHelper(.shortcut))
        next.recording = nil
        next.layoutHelper = false
        XCTAssertFalse(next.allowsHelper(.shortcut))
        XCTAssertTrue(Model(defaults: defaults).helperCommands)
    }

    func testOnlyRestorableMinimizedDocumentsMayHaveATransientDialogSubrole() {
        func eligible(_ subrole: String? = kAXDialogSubrole, minimized: Bool = true,
                      role: String? = kAXWindowRole, modal: Bool? = false, restore: Bool = true) -> Bool {
            WindowRef.helperEligible(subrole: subrole, minimized: minimized, role: role, modal: modal,
                                     canRestore: restore)
        }
        XCTAssertTrue(eligible(kAXStandardWindowSubrole, minimized: false, restore: false))
        XCTAssertTrue(eligible(kAXStandardWindowSubrole))
        XCTAssertTrue(eligible())
        XCTAssertFalse(eligible(minimized: false))
        XCTAssertFalse(eligible(role: kAXSheetRole))
        XCTAssertFalse(eligible(role: nil))
        XCTAssertFalse(eligible(modal: true))
        XCTAssertFalse(eligible(modal: nil))
        XCTAssertFalse(eligible(restore: false))
        XCTAssertFalse(eligible(kAXSystemDialogSubrole))
        XCTAssertFalse(eligible(kAXFloatingWindowSubrole))
        XCTAssertFalse(eligible(nil))
    }

    @MainActor func testPermissionChecksAndRevocation() {
        XCTAssertFalse(HelperPreviews.allowed(optedIn: false) { XCTFail("Unexpected preflight"); return true })
        for grant in [false, true, false] {
            XCTAssertEqual(HelperPreviews.allowed(optedIn: true) { grant }, grant)
        }
        XCTAssertTrue(HelperCatalog.read(apps: [:], display: Display(bounds: bounds, work: bounds),
                                          screens: [], active: { false }).isEmpty)
    }

    func testOccupantsAreSkippedAndMissingOrMovedAnchorsCancel() throws {
        let screen = Display(bounds: bounds, work: bounds)
        let frame = try XCTUnwrap(Tile.topLeft.target(in: bounds, current: bounds, gap: 0))
        let layout = try XCTUnwrap(HelperLayout(tile: .topLeft, achieved: frame, display: screen, gap: 0))
        let a = candidate(1, frame: frame)
        let b = candidate(2, frame: layout.cells[1].union(layout.cells[3]))
        let c = candidate(3, minimized: true), d = candidate(4)
        var plan = HelperPlan(layout: layout, anchor: a.ref, frame: frame)
        XCTAssertNil(plan.options([b, c], previous: []))
        XCTAssertNil(plan.options([candidate(1), b, c], previous: []))
        XCTAssertNil(plan.options([a, b], previous: []))
        XCTAssertNil(plan.options([a, b, candidate(5, frame: layout.cells[2]), c], previous: []))
        let available = try XCTUnwrap(plan.options([a, b, c, d], previous: []))
        XCTAssertEqual(available.slots, [2])
        XCTAssertEqual(available.candidates, [c, d])
        let covered = try XCTUnwrap(plan.options([a, candidate(6, frame: bounds), b, c], previous: []))
        XCTAssertEqual(covered.slots, [1, 2, 3])
        XCTAssertTrue(covered.candidates.contains(b))
        plan.completed.insert(1)
        plan.placed[c.ref] = layout.cells[1]
        let placed = candidate(3, frame: layout.cells[1])
        XCTAssertTrue(plan.containsPlacements(in: [placed, a]))
        XCTAssertFalse(plan.containsPlacements(in: [placed, candidate(1)]))
        XCTAssertFalse(plan.containsPlacements(in: [placed, candidate(1, frame: frame, minimized: true)]))
        XCTAssertEqual(plan.anchor, a.ref)
        let next = try XCTUnwrap(plan.options([placed, a, d], previous: available.candidates))
        XCTAssertEqual(next.slots, [2, 3])
        XCTAssertEqual(next.candidates, [d])
        XCTAssertNil(plan.options([a, d], previous: next.candidates))
    }

    func testGroupsStayStableAcrossRefreshAndTitlesDisambiguateThumbnails() throws {
        let screen = Display(bounds: bounds, work: bounds)
        let a = candidate(1, frame: try XCTUnwrap(Tile.left.target(in: bounds, current: bounds, gap: 0)))
        let layout = try XCTUnwrap(HelperLayout(tile: .left, achieved: a.frame, display: screen, gap: 0))
        let plan = HelperPlan(layout: layout, anchor: a.ref, frame: a.frame)
        let b = candidate(2, group: "Editor"), c = candidate(3), d = candidate(4, group: "Editor")
        let first = try XCTUnwrap(plan.options([a, b, c, d], previous: []))
        XCTAssertEqual(first.candidates, [b, d, c])
        XCTAssertEqual(plan.options([a, c, d, b], previous: first.candidates)?.candidates, first.candidates)
        let surfaces = [HelperCatalog.Surface(id: 1, pid: 25, frame: floating, title: "One"),
                        HelperCatalog.Surface(id: 2, pid: 25, frame: floating, title: "Two")]
        XCTAssertEqual(HelperCatalog.matches(surfaces, pid: 25, frame: floating, title: "Two").map(\.id), [2])
        XCTAssertEqual(HelperCatalog.matches(surfaces, pid: 25, frame: floating, title: nil).count, 2)
        XCTAssertTrue(HelperCatalog.matches(surfaces, pid: 28, frame: floating, title: "One").isEmpty)
    }

    @MainActor func testMaximizeActionNeverSelectsTheHighlightedCandidate() {
        let picker = HelperPicker()
        var requests = 0
        picker.maximize = { requests += 1 }
        picker.choose = { _ in XCTFail("A maximize request must not place a candidate") }
        picker.maximizeOriginal()
        XCTAssertEqual(requests, 0)
        let item = HelperPicker.Item(candidate: candidate(1), icon: nil, current: false)
        picker.configure([item], size: bounds.size, offerPermission: false, keyboard: true)
        XCTAssertEqual(picker.focused, item.id)
        picker.maximizeOriginal()
        XCTAssertEqual(requests, 1)
        picker.busy = true
        picker.maximizeOriginal()
        XCTAssertEqual(requests, 1)
    }

    @MainActor func testKeyboardEntryNavigationActivationAndDismissal() {
        let picker = HelperPicker()
        let items = (1...4).map { HelperPicker.Item(candidate: candidate(Int32($0)), icon: nil, current: false) }
        let size = CGSize(width: 498, height: 512)
        var choices = [HelperPicker.Item.ID]()
        var dismissed = false
        picker.choose = { choices.append($0) }
        picker.dismiss = { dismissed = true }
        picker.configure(items, size: size, offerPermission: true, keyboard: false)
        XCTAssertNil(picker.focused)
        XCTAssertTrue(picker.key(124))
        XCTAssertEqual(picker.focused, items[0].id)
        XCTAssertTrue(picker.key(125))
        XCTAssertEqual(picker.focused, items[2].id)
        XCTAssertTrue(picker.key(126))
        XCTAssertTrue(picker.key(123))
        XCTAssertEqual(picker.focused, items[3].id)
        XCTAssertTrue(picker.key(48))
        XCTAssertTrue(picker.key(48, shift: true))
        XCTAssertTrue(picker.key(36))
        XCTAssertEqual(choices, [items[3].id])
        picker.select(items[0].id, mouse: true)
        XCTAssertNil(picker.focused)
        XCTAssertTrue(picker.key(49))
        picker.configure(items, size: size, offerPermission: false, keyboard: true)
        XCTAssertEqual(picker.focused, items[0].id)
        XCTAssertTrue(picker.key(76))
        picker.busy = true
        picker.select(items[1].id, mouse: true)
        XCTAssertFalse(picker.key(36))
        XCTAssertEqual(choices, [items[3].id, items[0].id, items[0].id, items[0].id])
        XCTAssertTrue(picker.key(53))
        XCTAssertTrue(dismissed)
    }

    func testFixedSizePlacementAndCancellationBeforeActivation() throws {
        let target = try XCTUnwrap(Tile.bottomRight.target(in: bounds, current: bounds, gap: 8))
        let rect = WindowRef.aligned(floating.size, in: target, area: bounds)
        XCTAssertEqual(rect.maxX, target.maxX)
        XCTAssertEqual(rect.maxY, target.maxY)
        XCTAssertEqual(rect.size, floating.size)
        XCTAssertThrowsError(try candidate(1).ref.focusForHelper(minimized: true, active: { false })) {
            XCTAssertEqual($0 as? WindowIssue, .focus)
        }
    }

    @MainActor func testChangedCandidatesAndRevocationDiscardPreviousImages() {
        let picker = HelperPicker()
        let size = CGSize(width: 580, height: 360)
        let a = HelperPicker.Item(candidate: candidate(1), icon: nil, current: false)
        let b = HelperPicker.Item(candidate: candidate(2), icon: nil, current: false)
        let renamed = HelperPicker.Item(candidate: candidate(1, title: "New title"), icon: nil, current: false)
        picker.configure([a, b], size: size, offerPermission: false, keyboard: true)
        picker.images = [a.id: NSImage(size: size), b.id: NSImage(size: size)]
        picker.configure([renamed, b], size: size, offerPermission: false, keyboard: true)
        XCTAssertNil(picker.images[a.id])
        XCTAssertNotNil(picker.images[b.id])
        picker.configure([renamed, b], size: size, offerPermission: true, keyboard: true)
        XCTAssertTrue(picker.images.isEmpty)
    }

    @MainActor func testLongChooserScrollsToKeyboardSelection() throws {
        prepareTestApplication()
        let picker = HelperPicker()
        let size = CGSize(width: 462, height: 378)
        let items = (1...26).map { HelperPicker.Item(candidate: candidate(Int32($0)), icon: nil, current: false) }
        var visible = [HelperCandidate]()
        picker.visibleChanged = { visible = $0 }
        picker.configure(items, size: size, offerPermission: false, keyboard: true)
        let host = NSHostingView(rootView: HelperPickerView(picker: picker, size: size))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func layout() {
            for _ in 0..<3 {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
            }
        }
        func scrollView(_ view: NSView) -> NSScrollView? {
            if let value = view as? NSScrollView { return value }
            return view.subviews.compactMap { scrollView($0) }.first
        }
        layout()
        let scroll = try XCTUnwrap(scrollView(host))
        let start = scroll.documentVisibleRect
        XCTAssertEqual(visible.first, items.first?.candidate)
        XCTAssertLessThan(visible.count, items.count)
        XCTAssertGreaterThan(picker.documentHeight, 2 * size.height)
        XCTAssertTrue(picker.key(123))
        layout()
        XCTAssertEqual(picker.focused, items.last?.id)
        XCTAssertGreaterThan(abs(scroll.documentVisibleRect.minY - start.minY), size.height)
        XCTAssertEqual(visible.last, items.last?.candidate)
        XCTAssertTrue(picker.key(124))
        layout()
        XCTAssertEqual(picker.focused, items.first?.id)
        XCTAssertEqual(scroll.documentVisibleRect.minY, start.minY, accuracy: 56)
        XCTAssertEqual(visible.first, items.first?.candidate)
        picker.configure(items, size: size, offerPermission: true, keyboard: true)
        XCTAssertTrue(visible.isEmpty)
    }

    @MainActor func testChooserAndEnabledSettingsInBothAppearances() throws {
        prepareTestApplication()
        let model = Model()
        model.layoutHelper = true
        model.gap = 16
        model.adjacent = [.dragging, .resizing, .cycling]
        let services = ZenServices(previewLogin: .off, trusted: true, updates: .unavailable)
        let settings = ProductSettings(model: model, services: services)
        let picker = HelperPicker()
        let size = CGSize(width: 520, height: 440)
        let items = ["Notes", "Project plan", "Budget", "Design review"].enumerated().map { index, title in
            HelperPicker.Item(candidate: candidate(Int32(index), minimized: index == 2, title: title),
                              icon: NSImage(systemSymbolName: ["note.text", "doc.text", "tablecells", "photo"][index],
                                            accessibilityDescription: nil), current: false)
        }
        picker.configure(items, size: size, offerPermission: true, keyboard: true)
        let view = HelperPickerView(picker: picker, size: size)
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("References")
        check(view, name: "helper", directory: dir)
        check(settings, name: "helper-settings", directory: dir)
    }
}
