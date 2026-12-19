import AppKit
import Carbon.HIToolbox
import LayoutZenCore
import ZenSystem

struct BindingKey: Codable, Hashable {
    let code: Int
    let modifiers: UInt32
    static let standard = UInt32(controlKey | optionKey)
    static let names: [Int: String] = [
        0:"A", 1:"S", 2:"D", 3:"F", 4:"H", 5:"G", 6:"Z", 7:"X", 8:"C", 9:"V", 11:"B",
        12:"Q", 13:"W", 14:"E", 15:"R", 16:"Y", 17:"T", 18:"1", 19:"2", 20:"3", 21:"4",
        22:"6", 23:"5", 24:"=", 25:"9", 26:"7", 27:"−", 28:"8", 29:"0", 30:"]", 31:"O",
        32:"U", 33:"[", 34:"I", 35:"P", 36:"↩", 37:"L", 38:"J", 39:"'", 40:"K", 41:";",
        42:"\\", 43:",", 44:"/", 45:"N", 46:"M", 47:".", 49:"Space", 50:"`", 51:"⌫",
        123:"←", 124:"→", 125:"↓", 126:"↑"
    ]
    static let defaults: [Tile: BindingKey] = {
        let codes: [Tile: Int] = [
            .left:kVK_LeftArrow, .right:kVK_RightArrow, .top:kVK_UpArrow, .bottom:kVK_DownArrow,
            .topLeft:kVK_ANSI_U, .topRight:kVK_ANSI_I, .bottomLeft:kVK_ANSI_J, .bottomRight:kVK_ANSI_K,
            .firstThird:kVK_ANSI_D, .middleThird:kVK_ANSI_F, .lastThird:kVK_ANSI_G,
            .firstTwo:kVK_ANSI_E, .middleTwo:kVK_ANSI_R, .lastTwo:kVK_ANSI_T,
            .maximize:kVK_Return, .maximizeHeight:kVK_UpArrow, .larger:kVK_ANSI_Equal, .smaller:kVK_ANSI_Minus,
            .center:kVK_ANSI_C, .restore:kVK_Delete, .previous:kVK_LeftArrow, .next:kVK_RightArrow
        ]
        return Dictionary(uniqueKeysWithValues: codes.map { tile, code in
            let extra = (tile == .previous || tile == .next) ? UInt32(cmdKey)
                : tile == .maximizeHeight ? UInt32(shiftKey) : 0
            return (tile, BindingKey(code: code, modifiers: standard | extra))
        })
    }()

    // The first preview stored a complete map, with cleared actions omitted.
    // Migrate only unchanged defaults. Explicit assignments always win a collision.
    static func upgraded(_ stored: [Tile: BindingKey]) -> [Tile: BindingKey] {
        let legacy: [Tile: Int] = [.topLeft:12, .topRight:14, .bottomLeft:6, .bottomRight:8,
                                  .firstThird:18, .middleThird:19, .lastThird:20,
                                  .firstTwo:21, .lastTwo:23, .center:7, .restore:15]
        var result = stored
        for (tile, code) in legacy where stored[tile] == BindingKey(code: code, modifiers: standard) {
            result[tile] = nil
        }
        for tile in Tile.allCases where result[tile] == nil {
            let added = [Tile.middleTwo, .maximizeHeight, .larger, .smaller].contains(tile)
            guard added || stored[tile] != nil, let key = defaults[tile], !result.values.contains(key) else { continue }
            result[tile] = key
        }
        return result
    }

    var valid: Bool {
        Self.names[code] != nil && modifiers & UInt32(optionKey | controlKey | cmdKey) != 0 &&
            modifiers & ~UInt32(optionKey | controlKey | cmdKey | shiftKey) == 0
    }
    var label: String { description(spoken: false) }
    var accessibilityLabel: String { description(spoken: true) }

    private func description(spoken: Bool) -> String {
        let parts = [(controlKey, "⌃", "Control"), (optionKey, "⌥", "Option"),
                     (shiftKey, "⇧", "Shift"), (cmdKey, "⌘", "Command")]
        var words = parts.compactMap { flag, symbol, name in
            modifiers & UInt32(flag) == 0 ? nil : (spoken ? name : symbol)
        }
        let key = Self.names[code] ?? "?"
        let names = ["←": "Left Arrow", "→": "Right Arrow", "↑": "Up Arrow", "↓": "Down Arrow",
                     "⌫": "Delete", "↩": "Return", "−": "Minus", "=": "Equal"]
        words.append(spoken ? names[key] ?? key : key)
        return words.joined(separator: spoken ? " " : "")
    }
    init(code: Int, modifiers: UInt32) { self.code = code; self.modifiers = modifiers }
    init(_ e: NSEvent) {
        var flags: UInt32 = 0
        for (mod, value) in [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey),
                             (.shift, shiftKey), (.command, cmdKey)] where e.modifierFlags.contains(mod) {
            flags |= UInt32(value)
        }
        self.init(code: Int(e.keyCode), modifiers: flags)
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var gap: Double { didSet { defaults?.set(gap, forKey: "gap") } }
    @Published var drag: Bool { didSet { defaults?.set(drag, forKey: "drag"); reconfigure?() } }
    @Published var adjacent: AdjacentOptions {
        didSet { defaults?.set(adjacent.rawValue, forKey: "adjacent"); reconfigure?() }
    }
    @Published var doubleClickTitleBar: Bool {
        didSet { defaults?.set(doubleClickTitleBar, forKey: "doubleClickTitleBar"); reconfigure?() }
    }
    @Published var repeatMaximize: Bool {
        didSet { defaults?.set(repeatMaximize, forKey: "repeatMaximize") }
    }
    @Published var layoutHelper: Bool {
        didSet { defaults?.set(layoutHelper, forKey: "layoutHelper"); dismissHelper?() }
    }
    @Published var helperCommands: Bool {
        didSet { defaults?.set(helperCommands, forKey: "helperCommands"); dismissHelper?() }
    }
    @Published var helperThumbnails: Bool {
        didSet { defaults?.set(helperThumbnails, forKey: "helperThumbnails"); dismissHelper?() }
    }
    @Published var stageManager = false
    var dismissHelper: (() -> Void)?
    var requestThumbnails: (() -> Void)?
    @Published var repeatMode: RepeatMode { didSet { defaults?.set(repeatMode.rawValue, forKey: "repeatMode") } }
    @Published private(set) var keys: [Tile: BindingKey]
    @Published var conflicts: Set<Tile> = []
    @Published var recording: Tile? {
        didSet {
            shortcutWarning = nil
            reconfigure?()
        }
    }
    @Published private(set) var shortcutWarning: String?
    @Published var message: String?
    var reconfigure: (() -> Void)?
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        adjacent = AdjacentOptions(rawValue: defaults?.integer(forKey: "adjacent") ?? 0)
            .intersection([.dragging, .resizing, .cycling])
        doubleClickTitleBar = defaults?.bool(forKey: "doubleClickTitleBar") ?? false
        repeatMaximize = defaults?.bool(forKey: "repeatMaximize") ?? false
        layoutHelper = defaults?.bool(forKey: "layoutHelper") ?? false
        helperCommands = defaults?.bool(forKey: "helperCommands") ?? false
        helperThumbnails = defaults?.bool(forKey: "helperThumbnails") ?? false
        gap = min(32, max(0, defaults?.double(forKey: "gap") ?? 0))
        drag = defaults?.object(forKey: "drag") as? Bool ?? true
        if let raw = defaults?.string(forKey: "repeatMode"), let mode = RepeatMode(rawValue: raw) {
            repeatMode = mode
        } else if let cycle = defaults?.object(forKey: "cycle") as? Bool {
            repeatMode = cycle ? .sizes : .stay
        } else { repeatMode = .adjacent }
        if let data = defaults?.data(forKey: "bindings"),
           let stored = try? JSONDecoder().decode([Tile: BindingKey].self, from: data),
           stored.values.allSatisfy({ $0.valid }), Set(stored.values).count == stored.count {
            if defaults?.integer(forKey: "bindingVersion") == 0 {
                keys = BindingKey.upgraded(stored)
                persist()
            } else { keys = stored }
        } else { keys = BindingKey.defaults }
    }

    func allowsHelper(_ source: WindowSource) -> Bool {
        guard layoutHelper, !stageManager, recording == nil else { return false }
        switch source {
        case .drag: return drag
        case .shortcut, .menu: return helperCommands
        case .titleBar: return false
        }
    }

    func handleRecording(_ event: NSEvent) -> Bool {
        guard let tile = recording else { return false }
        if event.keyCode == 53 {
            recording = nil
        } else if !event.isARepeat {
            assign(BindingKey(event), to: tile)
        }
        return true
    }

    func assign(_ key: BindingKey?, to tile: Tile) {
        if let key {
            guard key.valid else {
                shortcutWarning = "Use Control, Option or Command with a supported key."
                return
            }
            if let other = keys.first(where: { $0.key != tile && $0.value == key }) {
                shortcutWarning = "Already assigned to " + other.key.title + "."
                return
            }
        }
        keys[tile] = key
        save()
    }

    func reset() { keys = BindingKey.defaults; save() }
    private func persist() {
        guard let data = try? JSONEncoder().encode(keys) else { return }
        defaults?.set(data, forKey: "bindings")
        defaults?.set(1, forKey: "bindingVersion")
    }
    private func save() {
        persist()
        message = nil
        recording = nil
    }
}

@MainActor
final class Shortcuts {
    private let signature: UInt32 = 0x5A54494C
    private var handler: ZenHotKeyHandler?
    private var bindings: [ZenShortcut] = []

    func stop() { bindings.removeAll(); handler = nil }

    func register(model: Model, perform: @escaping (Tile) -> Void) {
        stop()
        let tiles = Tile.allCases
        handler = ZenHotKeyHandler(signature: signature) { id in
            if tiles.indices.contains(Int(id)) { perform(tiles[Int(id)]) }
        }
        var failed = Set<Tile>()
        for (index, tile) in tiles.enumerated() {
            guard let key = model.keys[tile] else { continue }
            if handler != nil, let token = ZenShortcut(keyCode: key.code, modifiers: key.modifiers,
                                                       signature: signature, id: UInt32(index)) {
                bindings.append(token)
            } else { failed.insert(tile) }
        }
        model.conflicts = failed
    }
}
