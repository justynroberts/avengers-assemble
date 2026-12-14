// MIT License - Copyright (c) fintonlabs.com
import CoreGraphics
import Foundation

/// Pure grid maths: no AppKit, so it can be unit tested.
/// All rects use top-left-origin coordinates (y grows downward), the system
/// AppleScript `bounds` uses.
public enum Layout {

    /// Picks columns x rows for `count` windows in a `width` x `height` area.
    /// Prefers cells close to square, penalises empty cells, and never leaves
    /// a whole row empty.
    public static func grid(count: Int, width: Double, height: Double) -> (cols: Int, rows: Int) {
        guard count > 0, width > 0, height > 0 else { return (0, 0) }
        var best = (cols: count, rows: 1)
        var bestScore = Double.infinity
        for cols in 1...count {
            let rows = Int((Double(count) / Double(cols)).rounded(.up))
            let empty = rows * cols - count
            if empty >= cols { continue }
            let aspect = (width / Double(cols)) / (height / Double(rows))
            let score = abs(log(aspect)) + 0.5 * Double(empty)
            if score < bestScore {
                bestScore = score
                best = (cols, rows)
            }
        }
        return best
    }

    /// Frames for `count` windows tiled inside `area`, separated by `gap`.
    /// Rows are equal height; a short last row stretches its windows to fill
    /// the width so no space is wasted.
    public static func frames(count: Int, in area: CGRect, gap: Double) -> [CGRect] {
        let (cols, rows) = grid(count: count, width: Double(area.width), height: Double(area.height))
        guard cols > 0 else { return [] }

        let cellH = (Double(area.height) - gap * Double(rows + 1)) / Double(rows)
        var result: [CGRect] = []
        for row in 0..<rows {
            let inRow = min(cols, count - row * cols)
            let cellW = (Double(area.width) - gap * Double(inRow + 1)) / Double(inRow)
            let y = Double(area.minY) + gap + Double(row) * (cellH + gap)
            for col in 0..<inRow {
                let x = Double(area.minX) + gap + Double(col) * (cellW + gap)
                result.append(CGRect(x: x.rounded(), y: y.rounded(),
                                     width: cellW.rounded(.down), height: cellH.rounded(.down)))
            }
        }
        return result
    }
}
