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
        42:"\\", 43:",", 44:"/", 45:"N", 46:"M", 47:".", 49:"Space", 50:"`",
        123:"←", 124:"→", 125:"↓", 126:"↑"
    ]
    static let defaults: [Tile: BindingKey] = {
        let codes: [Tile: Int] = [
            .left:123, .right:124, .top:126, .bottom:125, .topLeft:12, .topRight:14,
            .bottomLeft:6, .bottomRight:8, .firstThird:18, .middleThird:19, .lastThird:20,
            .firstTwo:21, .lastTwo:23, .maximize:36, .center:7, .restore:15, .previous:123, .next:124
        ]
        return Dictionary(uniqueKeysWithValues: codes.map { tile, code in
            let extra = (tile == .previous || tile == .next) ? UInt32(cmdKey) : 0
            return (tile, BindingKey(code: code, modifiers: standard | extra))
        })
    }()

    var valid: Bool {
        Self.names[code] != nil && modifiers & UInt32(optionKey | controlKey | cmdKey) != 0 &&
            modifiers & ~UInt32(optionKey | controlKey | cmdKey | shiftKey) == 0
    }
    var label: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + (Self.names[code] ?? "?")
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
    @Published var cycle: Bool { didSet { defaults?.set(cycle, forKey: "cycle") } }
    @Published private(set) var keys: [Tile: BindingKey]
    @Published var conflicts: Set<Tile> = []
    @Published var recording: Tile? { didSet { reconfigure?() } }
    @Published var message: String?
    var reconfigure: (() -> Void)?
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        gap = min(32, max(0, defaults?.double(forKey: "gap") ?? 0))
        drag = defaults?.object(forKey: "drag") as? Bool ?? true
        cycle = defaults?.object(forKey: "cycle") as? Bool ?? true
        if let data = defaults?.data(forKey: "bindings"),
           let stored = try? JSONDecoder().decode([Tile: BindingKey].self, from: data),
           stored.values.allSatisfy({ $0.valid }), Set(stored.values).count == stored.count {
            keys = stored
        } else { keys = BindingKey.defaults }
    }

    func assign(_ key: BindingKey?, to tile: Tile) {
        if let key {
            guard key.valid else { message = "Use Control, Option or Command with a supported key."; return }
            if let other = keys.first(where: { $0.key != tile && $0.value == key }) {
                message = "Already assigned to " + other.key.title + "."
                return
            }
        }
        keys[tile] = key
        save()
    }

    func reset() { keys = BindingKey.defaults; save() }
    private func save() {
        defaults?.set(try? JSONEncoder().encode(keys), forKey: "bindings")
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
