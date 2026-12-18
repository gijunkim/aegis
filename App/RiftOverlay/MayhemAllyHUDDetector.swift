import Foundation

/// Only a complete four-slot team HUD can establish a layout. Dead allies
/// require an empty gauge AND a dimmed portrait in the inferred slot.
enum MayhemAllyHUDDetector {
    struct Reading {
        let layout: Layout
        let health: [Double]
        let ready: [Bool]
    }

    struct Layout: Equatable {
        let horizontal, circular: Bool
        let x, y, width, pitch, mask: Int
    }

    private typealias Bar = MayhemVisionFrame.Bar

    static func locate(_ frame: MayhemVisionFrame, alive: Int) -> Reading? {
        guard (1...4).contains(alive) else { return nil }
        let w = frame.width, h = frame.height
        var bars = [Bar]()
        var probes = 0
        // A vertical stack near either edge, or a horizontal line above
        // either minimap. Exclude the central spell, item and resource HUD.
        var y = h / 13
        while y < h * 94 / 100 {
            let band = y >= h * 55 / 100 ? w * 32 / 100 : w * 12 / 100
            for start in [0, w - band] {
                var x = start + 1
                while x < start + band {
                    if frame.pixel(x, y).greenBar {
                        let seed = x
                        repeat { x += 1 } while x < start + band && frame.pixel(x, y).greenBar
                        if x - seed >= 2 {
                            probes += 1
                            guard probes <= 400 else { return nil }
                            if let bar = frame.gauge(seedX: seed, y: y, ally: true),
                               !bars.contains(where: { abs($0.x - bar.x) <= 2 && abs($0.y - bar.y) <= 2 }),
                               portrait(frame, bar.x, bar.y, bar.width, dead: false, circular: bar.hasResource) {
                                bars.append(bar)
                                if bars.count > alive { return nil }
                            }
                        }
                    } else { x += 3 }
                }
            }
            y += 2
        }
        guard bars.count == alive, let ref = bars.first else { return nil }
        let edgeTolerance = ref.hasResource ? 2 : 1
        guard bars.allSatisfy({ $0.hasResource == ref.hasResource &&
                  abs($0.width - ref.width) <= edgeTolerance && abs($0.thickness - ref.thickness) <= edgeTolerance })
        else { return nil }
        if ref.hasResource && !bars.contains(where: { $0.hasColoredResource || $0.hasGoldTrim }) { return nil }
        let size = ref.width, tolerance = max(1, size / 16)
        var found: Reading?
        for horizontal in [false, true] {
            if ref.hasResource && !horizontal { continue }
            guard bars.allSatisfy({ horizontal ?
                abs($0.y - ref.y) <= tolerance && $0.y >= h * 55 / 100 :
                abs($0.x - ref.x) <= tolerance && ($0.x + size < w * 12 / 100 || $0.x > w * 88 / 100)
            }) else { continue }
            let sorted = bars.sorted { horizontal ? $0.x < $1.x : $0.y < $1.y }
            let first = sorted[0], last = sorted[alive - 1]
            let span = horizontal ? last.x - first.x : last.y - first.y
            let minPitch = size * (ref.hasResource ? 128 : 103) / 100
            let horizontalLimit = ref.hasResource ? 155 : 145
            let maxPitch = size * (horizontal ? horizontalLimit : 175) / 100
            for mask in 1..<16 where mask.nonzeroBitCount == alive {
                let slots = (0..<4).filter { mask & (1 << $0) != 0 }
                let distance = max(1, slots[alive - 1] - slots[0])
                let step = (span + distance / 2) / distance
                let pitches = alive == 1 ? minPitch...maxPitch : step...step
                for pitch in pitches where pitch >= minPitch && pitch <= maxPitch {
                    let x = first.x - (horizontal ? slots[0] * pitch : 0)
                    let y = first.y - (horizontal ? 0 : slots[0] * pitch)
                    var valid = true
                    var index = 0
                    for slot in 0..<4 {
                        let sx = x + (horizontal ? slot * pitch : 0), sy = y + (horizontal ? 0 : slot * pitch)
                        guard sx > 0, sx + size < w, sy - size > 0, sy + first.thickness < h else { valid = false; break }
                        if mask & (1 << slot) != 0 {
                            let bar = sorted[index]
                            guard abs(sx - bar.x) <= tolerance && abs(sy - bar.y) <= tolerance else { valid = false; break }
                            index += 1
                        } else if !emptySlot(frame, sx, sy, size, first.thickness, circular: ref.hasResource) {
                            valid = false
                            break
                        }
                    }
                    guard valid else { continue }
                    let layout = Layout(horizontal: horizontal, circular: ref.hasResource,
                                        x: x, y: y, width: size, pitch: pitch, mask: mask)
                    if let found, found.layout != layout { return nil }
                    found = .init(layout: layout, health: sorted.map(\.fraction),
                                  ready: sorted.map { readyOrb(frame, $0) })
                }
            }
        }
        return found
    }

    private static func portrait(_ frame: MayhemVisionFrame, _ x: Int, _ y: Int, _ size: Int,
                                 dead: Bool, circular: Bool = false) -> Bool {
        guard y > size, x > 0, x + size < frame.width else { return false }
        var low = 255, high = 0, muted = 0, rim = 0
        for i in 1...5 {
            let row = y - i * size / 6
            if circular {
                // The portrait extends beyond the bar near its equator and
                // curves inward near the bottom. Sample both arcs.
                let radius = size * [36, 51, 57, 57, 51][i - 1] / 100
                let tolerance = max(2, size / 10)
                for side in [-1, 1] {
                    let edge = x + size / 2 + side * radius
                    guard edge >= tolerance, edge + tolerance < frame.width else { return false }
                    if (-tolerance...tolerance).contains(where: { frame.pixel(edge + $0, row).luma < 50 }) { rim += 1 }
                }
            } else {
                if frame.pixel(x - 1, row).rail || frame.pixel(x, row).rail { rim += 1 }
                if frame.pixel(x + size, row).rail || frame.pixel(x + size - 1, row).rail { rim += 1 }
            }
            for j in 1...5 {
                let p = frame.pixel(x + j * size / 6, row)
                low = min(low, p.luma)
                high = max(high, p.luma)
                if p.muted { muted += 1 }
            }
        }
        guard rim >= 7 else { return false }
        return dead ? muted >= 22 && (circular ? low < 110 && high < 245 : high < 135) && high - low >= 12 :
            muted < 22 && high >= 91 && high - low >= 34
    }

    private static func emptySlot(_ frame: MayhemVisionFrame, _ x: Int, _ y: Int, _ w: Int, _ h: Int,
                                  circular: Bool = false) -> Bool {
        guard portrait(frame, x, y, w, dead: true, circular: circular) else { return false }
        if circular {
            // Circular ally HUD hides HP/resource bars while dead and draws a
            // bright red respawn countdown across the lower edge of the disc.
            var green = 0, redTimer = 0
            let top = max(0, y - h * 2), bottom = min(frame.height - 1, y + h * 2)
            for row in top...bottom {
                for col in x..<(x + w) {
                    let p = frame.pixel(col, row)
                    if row >= y && row < y + h && p.greenBar { green += 1 }
                    if p.redBar { redTimer += 1 }
                }
            }
            return green == 0 && redTimer >= max(4, w / 9)
        }
        guard frame.pixel(x - 1, y).rail, frame.pixel(x + w, y).rail else { return false }
        var trough = 0
        for col in x..<(x + w) {
            let p = frame.pixel(col, y + h / 2)
            guard frame.pixel(col, y - 1).rail, frame.pixel(col, y + h).rail, p.trough else { return false }
            if !p.rail { trough += 1 }
        }
        return trough * 4 >= w * 3
    }

    /// Look for a compact bright center, comparable width and height and a
    /// dark perimeter. An isolated green pixel or a green costume is insufficient.
    private static func readyOrb(_ frame: MayhemVisionFrame, _ bar: Bar) -> Bool {
        let size = bar.width
        let circular = bar.hasResource
        let radius = max(2, circular ? (size * 13) / 100 : size / 12)
        let outer = radius + max(2, circular ? size / 16 : size / 20)
        let minY = max(outer, bar.y - size * (circular ? 130 : 110) / 100)
        let maxY = bar.y - size * (circular ? 85 : 70) / 100
        let minX = bar.x + size * (circular ? 30 : 73) / 100
        let maxX = min(frame.width - outer - 1, bar.x + size * (circular ? 70 : 110) / 100)
        guard minX < maxX, minY < maxY else { return false }
        @inline(__always) func matches(_ pixel: UInt32) -> Bool {
            circular ? pixel.circularOrb : pixel.brightOrb
        }
        for y in minY..<maxY {
            for x in minX...maxX where matches(frame.pixel(x, y)) {
                var core = 0, rim = 0, axes = 0, corners = 0
                for (dx, dy) in [(1,0), (-1,0), (0,1), (0,-1), (1,1), (1,-1), (-1,1), (-1,-1)] {
                    let d = max(1, radius / 2)
                    if matches(frame.pixel(x + dx * d, y + dy * d)) { core += 1 }
                    let axial = dx == 0 || dy == 0
                    // The green disc reaches its radius on both axes, but
                    // the corners of its bounding square should be dark.
                    if matches(frame.pixel(x + dx * radius, y + dy * radius)) {
                        if axial { axes += 1 } else { corners += 1 }
                    }
                    let edge = axial ? outer : max(2, outer * 3 / 4)
                    if frame.pixel(x + dx * edge, y + dy * edge).luma < 84 { rim += 1 }
                }
                if core >= 7 && rim >= 6 && axes >= 3 && corners <= 1 { return true }
            }
        }
        return false
    }
}
