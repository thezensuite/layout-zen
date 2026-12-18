import Foundation
import CoreGraphics

// Adapted from Rectangle 2.0.6 (see NOTICE).

/// Sizes and packs the chooser's cards into rows that fit the open region.
public enum HelperCards {
    public static let titleHeight: CGFloat = 40
    static let fallbackCardSize = CGSize(width: 200, height: 150)
    /// Assumed window size when the real one is unknown or unusable.
    static let fallbackSourceSize = CGSize(width: 800, height: 500)
    public struct Result {
        public let frames: [CGRect]
        public let height: CGFloat
    }

    public static func inset(for size: CGSize) -> CGFloat {
        min(min(size.width, size.height) / 8, min(size.width, size.height) < 320 ? 8 : 12)
    }

    public static func arrange(sizes: [CGSize], in viewport: CGSize, compact: Bool = false, expandedCards: [Bool] = []) -> Result {
        let width = max(1, viewport.width), height = max(1, viewport.height), gap: CGFloat = 16
        let sources = sizes.map { $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0 ? $0 : fallbackSourceSize }
        let floors = sources.indices.map { index -> CGSize in
            guard expandedCards.indices.contains(index), expandedCards[index] else { return .zero }
            let minimumWidth = min(fallbackCardSize.width, width)
            return CGSize(width: minimumWidth, height: compact ? fallbackCardSize.height - titleHeight : minimumWidth * sources[index].height / sources[index].width)
        }
        let bases = sources.enumerated().map { index, source -> CGSize in
            let floor = floors[index]
            if compact { return CGSize(width: max(floor.width, min(180, width)), height: max(floor.height, 100)) }
            let scale = min(max(0.36, 120 / max(source.width, source.height)), min(420, width) / source.width, 260 / source.height)
            return CGSize(width: max(floor.width, source.width * scale), height: max(floor.height, source.height * scale))
        }
        func pack(_ scale: CGFloat) -> Result {
            var rows: [[CGSize]] = [], row: [CGSize] = [], used: CGFloat = 0
            for (index, base) in bases.enumerated() {
                let cardWidth = max(floors[index].width, base.width * scale)
                let imageHeight = compact ? max(floors[index].height, base.height * scale) : cardWidth * base.height / base.width
                let size = CGSize(width: cardWidth, height: imageHeight + titleHeight)
                if !row.isEmpty && used + gap + size.width > width {
                    rows.append(row)
                    row = []
                    used = 0
                }
                used += (row.isEmpty ? 0 : gap) + size.width
                row.append(size)
            }
            if !row.isEmpty { rows.append(row) }
            let rowHeights = rows.map { $0.map(\.height).max() ?? 0 }
            let total = rowHeights.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * gap
            var y = max(0, (height - total) / 2), frames: [CGRect] = []
            for (index, row) in rows.enumerated() {
                let rowWidth = row.map(\.width).reduce(0, +) + CGFloat(row.count - 1) * gap
                var x = (width - rowWidth) / 2
                for size in row {
                    frames.append(CGRect(x: x, y: y + (rowHeights[index] - size.height) / 2, width: size.width, height: size.height))
                    x += size.width + gap
                }
                y += rowHeights[index] + gap
            }
            return Result(frames: frames, height: max(height, total))
        }
        for scale in [CGFloat(1), 0.9, 0.8, 0.7] {
            let result = pack(scale)
            if result.height <= height { return result }
        }
        return pack(0.6)
    }
}
