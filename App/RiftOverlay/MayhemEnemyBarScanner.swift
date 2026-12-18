import Foundation
import MayhemDomainCore

/// No boxes, tracks, names or identities cross this boundary. Coordinates
/// exist only to de-duplicate scan lines within a single captured frame.
enum MayhemEnemyBarScanner {
    static func measure(_ frame: MayhemVisionFrame, alive: Int) -> MayhemEnemyBarSummary {
        guard (1...5).contains(alive) else { return .init() }
        let left = frame.width * 8 / 100, right = frame.width * 92 / 100
        let bottom = frame.height * 79 / 100
        var bars = [MayhemVisionFrame.Bar]()
        var probes = 0, y = frame.height / 100
        while y < bottom {
            var x = left
            while x < right {
                if frame.pixel(x, y).redBar {
                    let seed = x
                    repeat { x += 1 } while x < right && frame.pixel(x, y).redBar
                    if x - seed >= 2 {
                        probes += 1
                        guard probes <= 560 else { return .init() }
                        if let bar = frame.gauge(seedX: seed, y: y, ally: false),
                           bar.x >= left, bar.x + bar.width <= right,
                           bar.y + bar.thickness < bottom,
                           !bars.contains(where: { abs($0.y - bar.y) <= bar.thickness && abs($0.x - bar.x) < bar.width }),
                           levelBadge(frame, bar) {
                            bars.append(bar)
                            if bars.count > alive { return .init() }
                            x = bar.x + bar.width
                        }
                    }
                } else { x += 4 }
            }
            y += max(2, frame.height / 300)
        }
        guard !bars.isEmpty else { return .init() }
        return .init(visibleEnemyBars: bars.count, lowHealthEnemies: bars.filter { $0.fraction < 0.35 }.count,
                     averageEnemyHP: bars.map(\.fraction).reduce(0, +) / Double(bars.count), confidence: .confirmed)
    }

    /// Minion gauges and floating damage numbers do not have the narrow
    /// dark level plate immediately attached to a champion-width health rail.
    private static func levelBadge(_ frame: MayhemVisionFrame, _ bar: MayhemVisionFrame.Bar) -> Bool {
        let side = max(8, bar.width * (bar.hasResource ? 20 : 16) / 100)
        let gap = bar.hasResource ? max(1, side / 4) : 1
        let left = bar.x - side - gap
        let top = bar.y + (bar.hasResource ? bar.thickness * 3 / 4 : bar.thickness / 2) - side / 2
        guard left > 0, top > 0 else { return false }
        var dark = 0, ink = 0, border = 0
        var minY = side, maxY = 0
        for dy in 0..<side {
            for dx in 0..<side {
                let p = frame.pixel(left + dx, top + dy)
                if p.luma <= 64 {
                    dark += 1
                    if dx == side - 1 || dy == 0 || dy == side - 1 { border += 1 }
                } else if p.ink || (bar.hasResource && p.luma >= 106),
                          dx > 0, dx < side - 1, dy > 0, dy < side - 1 {
                    ink += 1
                    minY = min(minY, dy)
                    maxY = max(maxY, dy)
                }
            }
        }
        let area = side * side
        return dark * 5 >= area * 3 && border >= side * 2 &&
            ink >= max(4, area / 30) && ink * 3 < area && maxY - minY >= side / 3
    }
}
