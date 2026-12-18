import CoreGraphics

public enum RepeatMode: String, CaseIterable, Sendable {
    case adjacent, sizes, stay, adjacentThenSizes, displays, corners, opposite

    public var title: String {
        switch self {
        case .adjacent: "Move to adjacent display"
        case .sizes: "Cycle sizes"
        case .stay: "Keep the same layout"
        case .adjacentThenSizes: "Move, then cycle sizes"
        case .displays: "Cycle displays"
        case .corners: "Cycle corners and sizes"
        case .opposite: "Switch sides"
        }
    }

    public var hint: String {
        switch self {
        case .adjacent: "Repeat a half-window shortcut to move to the adjacent display."
        case .sizes: "Repeat a half or corner to cycle through ½, ⅔ and ⅓."
        case .stay: "Repeat a layout to apply the same position and size."
        case .adjacentThenSizes: "Move between displays. At the last edge, cycle through ½, ⅔ and ⅓."
        case .displays: "Repeat a layout to apply it on the next display."
        case .corners: "Repeat a corner to change positions, or a half to change sizes."
        case .opposite: "Repeat a half to move to the opposite side of the same display."
        }
    }
}

/// Record both the command and the resulting layout. A third can advance to another
/// column, while crossing a display boundary changes which half is active.
public struct LayoutCommand: Equatable, Sendable {
    public let action: Tile
    public let tile: Tile
    public let split: Split

    public init(_ action: Tile, tile: Tile? = nil, split: Split = .half) {
        self.action = action
        self.tile = tile ?? action
        self.split = split
    }

    public func repeated(_ key: Tile, mode: RepeatMode, on screen: Display,
                         among screens: [Display]) -> (LayoutCommand, Display) {
        let standard = LayoutCommand(key)
        guard mode != .stay else { return (standard, screen) }
        let same = key == action
        if mode == .displays, same, ![Tile.larger, .smaller, .next, .previous, .restore].contains(key),
           let next = screen.neighbor(in: screens, forward: true) {
            return (standard, next)
        }
        let cycleSize = mode == .sizes || mode == .adjacentThenSizes
        switch key {
        case .left, .right, .top, .bottom:
            guard same else { break }
            let facing: Tile
            switch key {
            case .left: facing = .right
            case .right: facing = .left
            case .top: facing = .bottom
            default: facing = .top
            }
            if mode == .opposite { return (LayoutCommand(facing), screen) }
            if mode == .adjacent || mode == .adjacentThenSizes,
               let other = screen.neighbor(for: key, in: screens, wrap: mode == .adjacent) {
                return (LayoutCommand(facing), other)
            }
            if cycleSize || mode == .corners { return (LayoutCommand(key, split: split.next), screen) }
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            if mode == .corners, same || tile == key {
                let order: [Tile] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
                if let index = order.firstIndex(of: tile) {
                    return (LayoutCommand(key, tile: order[(index + 1) % order.count]), screen)
                }
            }
            if same && cycleSize { return (LayoutCommand(key, split: split.next), screen) }
        case .firstThird, .lastThird:
            if tile == key { return (LayoutCommand(key, tile: .middleThird), screen) }
            if same && tile == .middleThird {
                return (LayoutCommand(key, tile: key == .firstThird ? .lastThird : .firstThird), screen)
            }
        case .firstTwo, .lastTwo:
            if tile == key { return (LayoutCommand(key, tile: key == .firstTwo ? .lastTwo : .firstTwo), screen) }
        default: break
        }
        return (standard, screen)
    }
}
