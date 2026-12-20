import CoreGraphics
import MayhemDomainCore
import Foundation
import RiftCore

/// A single bounded conversion shared by the two probes. Rows use the top-left
/// image origin. This storage is local to one synchronous CardScanner pass.
struct MayhemVisionFrame {
    let width: Int
    let height: Int
    private let bitmap: CGContext
    private let pixels: UnsafePointer<UInt32>

    init?(_ image: CGImage) {
        let ratio = Double(image.width) / Double(max(1, image.height))
        guard (960...4096).contains(image.width), (540...2560).contains(image.height),
              (1.56...1.82).contains(ratio) else { return nil }
        width = min(image.width, 1600)
        height = Int((Double(width) / ratio).rounded())
        let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format),
              let data = bitmap.data else { return nil }
        bitmap.interpolationQuality = .none
        bitmap.setBlendMode(.copy)
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.bitmap = bitmap
        pixels = UnsafePointer(data.assumingMemoryBound(to: UInt32.self))
    }

    @inline(__always) func pixel(_ x: Int, _ y: Int) -> UInt32 {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return pixels[y * width + x]
    }

    /// A shop pane can obscure the playfield while the side HUD stays visible.
    var playfieldVisible: Bool {
        var dark = 0, flat = 0, saturated = 0
        for row in 0..<16 {
            let y = (20 + row * 3) * height / 100
            for column in 0..<28 {
                let x = (22 + column * 2) * width / 100
                let p = pixel(x, y), q = pixel(x + 8, y + 7)
                if p.r + p.g + p.b < 135 { dark += 1 }
                if abs(p.r - q.r) + abs(p.g - q.g) + abs(p.b - q.b) < 7 { flat += 1 }
                if p.redBar || p.greenBar { saturated += 1 }
            }
        }
        return dark < 244 && flat < 304 && saturated < 75
    }

    struct Bar {
        let x, y, width, thickness: Int
        let fraction: Double
        let hasResource: Bool
        var hasColoredResource: Bool = false
        var hasGoldTrim: Bool = false
    }

    func gauge(seedX: Int, y: Int, ally: Bool) -> Bar? {
        // A full compact gauge with a dark separator can also resemble the
        // older framed style. Resolve the independent resource strip first.
        resourceGauge(seedX: seedX, y: y, ally: ally) ?? framedGauge(seedX: seedX, y: y, ally: ally)
    }

    /// The compact HUD stacks HP and a thin resource strip. The empty part of
    /// HP is nearly black (or white/purple when shielded), so using the first
    /// non-fill column as a cap would truncate partial or shielded health.
    /// Enemy overhead bars also carry 1-2 px dark 100/1000-HP tick divisions.
    private func resourceGauge(seedX: Int, y: Int, ally: Bool) -> Bar? {
        guard !ally || y >= height * 55 / 100 else { return nil }
        let minW = height * (ally ? 34 : 81) / 1000
        let maxW = height * (ally ? 52 : 125) / 1000
        let minH = max(3, height * 5 / 1000), maxH = height * 11 / 1000
        @inline(__always) func tickLeft(_ x: Int, _ row: Int) -> Bool {
            guard !ally, x > 1, pixel(x - 1, row).luma < 105 else { return false }
            return pixel(x - 2, row).redBar || (x > 2 && pixel(x - 2, row).luma < 105 && pixel(x - 3, row).redBar)
        }
        @inline(__always) func tickRight(_ x: Int, _ row: Int) -> Bool {
            guard !ally, x + 1 < width, pixel(x, row).luma < 105 else { return false }
            return pixel(x + 1, row).redBar || (x + 2 < width && pixel(x + 1, row).luma < 105 && pixel(x + 2, row).redBar)
        }
        // Measure height inside the fill (anti-aliasing often shortens the ends;
        // on enemy bars avoid landing on a 100-HP vertical tick at center).
        var start = seedX, end = seedX + 1
        while start > 0, seedX - start < maxW, pixel(start - 1, y).fill(ally) { start -= 1 }
        while end < width, end - start <= maxW, pixel(end, y).fill(ally) { end += 1 }
        guard (3...maxW).contains(end - start) else { return nil }
        let center = (start + end) / 2
        let vertX = pixel(center, y).fill(ally) ? center : seedX
        var top = y, bottom = y
        while top > 0, y - top < maxH, pixel(vertX, top - 1).fill(ally) { top -= 1 }
        while bottom < height - 1, bottom - top < maxH, pixel(vertX, bottom + 1).fill(ally) { bottom += 1 }
        // A few saturated pixels can bleed into the top border.
        if bottom - top >= minH {
            var covered = 0
            for x in start..<end where pixel(x, top).fill(ally) { covered += 1 }
            if covered * (ally ? 2 : 3) < end - start { top += 1 }
        }
        let h = bottom - top + 1, mid = (top + bottom) / 2
        guard (minH...maxH).contains(h), top > 1, bottom + h < height else { return nil }
        // Enemy overhead bars draw 100-HP ticks across the upper half; scan
        // the lower third where only sparse 1000-HP ticks occur.
        let scanRow = ally ? mid : max(mid, bottom - max(1, h / 4))
        let anchorX: Int
        if pixel(vertX, scanRow).fill(ally) {
            anchorX = vertX
        } else if let found = (max(0, vertX - 3)...min(width - 1, vertX + 3)).first(where: { pixel($0, scanRow).fill(ally) }) {
            anchorX = found
        } else {
            return nil
        }
        var left = anchorX, right = anchorX + 1, tickCols = 0
        while left > 0, anchorX - left < maxW {
            if pixel(left - 1, scanRow).fill(ally) { left -= 1 }
            else if tickCols < maxW / 4 && tickLeft(left, scanRow) { left -= 1; tickCols += 1 }
            else { break }
        }
        if !ally {
            let stripEnd = min(height - 1, bottom + h + 1)
            let slack = max(2, h / 2)
            let hasResourceHead = ((bottom + 1)...stripEnd).contains { row in
                (left..<min(width, left + slack + 3)).contains { pixel($0, row).anyResource }
            }
            guard hasResourceHead else { return nil }
        }
        while right < width, right - left <= maxW {
            if pixel(right, scanRow).fill(ally) { right += 1 }
            else if tickCols < maxW / 4 && tickRight(right, scanRow) { right += 1; tickCols += 1 }
            else { break }
        }
        let fill = right - left
        guard left > 1, (max(3, minW / 12)...maxW).contains(fill),
              pixel(left - 1, scanRow).luma < 92 else { return nil }
        // A resampled fill can bleed one or two pixels into a dark trough or shield.
        @inline(__always) func openInterior(_ x: Int, _ row: Int) -> Bool {
            let p = pixel(x, row)
            if p.luma < (ally ? 46 : 52) { return true }
            if p.shieldFill && !p.goldTrim { return true }
            if ally && p.luma < 105 && p.muted && x + 1 < width {
                let next = pixel(x + 1, row)
                return (next.shieldFill && !next.goldTrim) || next.luma < 46
            }
            return false
        }
        if ally {
            if pixel(right, scanRow).luma < 85 && right + 1 < width && openInterior(right + 1, scanRow) { right += 1 }
        } else {
            while right < left + fill + h / 3, pixel(right, scanRow).redFringe { right += 1 }
        }
        while right < width, right - left <= maxW, openInterior(right, scanRow) { right += 1 }
        let length = right - left
        guard (minW...maxW).contains(length), right < width - 1,
              length >= h * (ally ? 4 : 8), length <= h * (ally ? 9 : 19),
              !pixel(right, scanRow).fill(ally) else { return nil }
        let inset = max(1, h / 4)
        var solid = 0, redFilled = 0, bounded = 0
        for x in left..<right {
            if x < left + fill {
                let upper = pixel(x, mid - inset), lower = pixel(x, mid + inset)
                if ally {
                    if upper.greenBar && lower.greenBar { solid += 1 }
                } else {
                    let s = pixel(x, scanRow)
                    if s.redBar { redFilled += 1 }
                    if (upper.redBar && lower.redBar) || (upper.luma < 105 && (s.redBar || s.luma < 105)) {
                        solid += 1
                    }
                }
            } else {
                let upper = pixel(x, mid - inset), lower = pixel(x, mid + inset)
                let upperOK = upper.luma <= 85 || (upper.shieldFill && !upper.goldTrim)
                let lowerOK = lower.luma <= 85 || (lower.shieldFill && !lower.goldTrim)
                if !upperOK || !lowerOK { return nil }
            }
            let below = pixel(x, bottom + 1)
            if pixel(x, top - 1).luma < 112 && (below.luma < 105 || below.blueResource) { bounded += 1 }
        }
        guard solid * 3 >= fill * 2, (ally || redFilled * 2 >= fill), bounded * 5 >= length * 4 else { return nil }

        // A resource fill can be much shorter or longer than HP. Anchor it
        // at the same left edge and check a contiguous run below the HP band.
        // For circular ally portraits, also detect yellow/red/white resource bars
        // (energy/fury/heat/grit) and low-mana/manaless dark troughs bounded by the metallic frame.
        let slack = max(2, h / 2)
        let trimStart = min(height - 1, bottom + max(1, h - 1))
        let trimEnd = min(height - 1, bottom + h + 3)
        var goldTrim = false
        var lowerFrame = false
        if ally && trimStart <= trimEnd {
            for row in trimStart...trimEnd {
                var golds = 0, bright = 0
                for x in left..<right {
                    let p = pixel(x, row)
                    if p.goldTrim { golds += 1 }
                    if p.luma >= 45 { bright += 1 }
                }
                if golds * 10 >= length * 7 { goldTrim = true }
                if bright * 10 >= length * 7 { lowerFrame = true }
            }
        }
        let stripEnd = min(height - 1, bottom + h + (ally ? 0 : 1))
        for row in (bottom + 1)...stripEnd {
            var x = left
            while x < left + slack, !pixel(x, row).anyResource { x += 1 }
            let first = x
            while x < right + slack, pixel(x, row).anyResource { x += 1 }
            guard x - first >= max(3, length / 8), x < right + slack else { continue }
            return .init(x: left, y: top, width: length, thickness: h,
                         fraction: Double(fill) / Double(length), hasResource: true,
                         hasColoredResource: true, hasGoldTrim: goldTrim)
        }
        if ally && lowerFrame {
            var cleanRows = 0
            var sawColored = false
            for row in (bottom + 1)...min(height - 1, bottom + h) {
                var valid = 0
                for x in left..<right {
                    let p = pixel(x, row)
                    if p.anyResource { valid += 1; sawColored = true }
                    else if (goldTrim && p.whiteResource) || (p.luma < 45 && p.muted) { valid += 1 }
                }
                if valid * 20 >= length * 17 { cleanRows += 1 }
            }
            if cleanRows >= max(2, h - 2) {
                return .init(x: left, y: top, width: length, thickness: h,
                             fraction: Double(fill) / Double(length), hasResource: true,
                             hasColoredResource: sawColored, hasGoldTrim: goldTrim)
            }
        }
        return nil
    }

    /// A seed must resolve to a single continuous, framed horizontal gauge.
    /// Require both caps even for a full bar. Reject gaps, occlusion, colorful
    /// troughs and outlines that stop before the missing-health section.
    private func framedGauge(seedX: Int, y: Int, ally: Bool) -> Bar? {
        let minW = height * (ally ? 28 : 81) / 1000
        let maxW = height * (ally ? 63 : 143) / 1000
        let minH = max(2, height * (ally ? 2 : 5) / 1000)
        let maxH = max(4, height * (ally ? 9 : 17) / 1000)
        var left = seedX, top = y, bottom = y
        while left > 0, seedX - left < maxW, pixel(left - 1, y).fill(ally) { left -= 1 }
        guard left > 1, pixel(left - 1, y).rail else { return nil }
        while top > 0, y - top < maxH, pixel(seedX, top - 1).fill(ally) { top -= 1 }
        while bottom < height - 1, bottom - top < maxH, pixel(seedX, bottom + 1).fill(ally) { bottom += 1 }
        let h = bottom - top + 1
        guard (minH...maxH).contains(h), top > 1, bottom + 2 < height else { return nil }
        let mid = (top + bottom) / 2
        var length = 0, filled = 0, gaps = 0, trough = false
        while length <= maxW, left + length < width - 1 {
            let x = left + length, p = pixel(x, mid)
            if p.rail && pixel(x, top).rail && pixel(x, bottom).rail {
                // Thin vertical divisions occur in champion health bars.
                if !ally && !trough && pixel(x + 1, mid).redBar && gaps < maxW / 7 {
                    gaps += 1
                } else {
                    break
                }
            } else if p.fill(ally) {
                guard !trough, pixel(x, top).fill(ally), pixel(x, bottom).fill(ally) else { return nil }
                filled = length + 1
            } else {
                guard p.trough, pixel(x, top).trough && pixel(x, bottom).trough else { return nil }
                trough = true
            }
            guard pixel(x, top - 1).rail, pixel(x, bottom + 1).rail else { return nil }
            length += 1
        }
        guard (minW...maxW).contains(length), left + length < width - 3,
              filled >= max(3, length / 24), gaps * 5 <= filled,
              length >= h * (ally ? 4 : 7), length <= h * (ally ? 21 : 23),
              pixel(left - 1, top).rail && pixel(left - 1, bottom).rail,
              pixel(left + length, mid).rail,
              !pixel(left + length + 1, mid).fill(ally) else { return nil }
        // A division or a very dark trough can look just like a cap. The
        // enclosing rails must actually end here, within a thin border.
        let cap = left + length
        guard (1...3).contains(where: { offset in
            let x = cap + offset
            if !pixel(x, top - 1).rail || !pixel(x, bottom + 1).rail { return true }
            // At small scales adjacent minimap portraits share a black
            // border. The next green gauge can begin two pixels away.
            return ally && offset > 1 && pixel(x - 1, mid).rail &&
                pixel(x, top).greenBar && pixel(x, bottom).greenBar
        }) else { return nil }
        return .init(x: left, y: top, width: length, thickness: h,
                     fraction: Double(filled) / Double(length), hasResource: false)
    }
}

extension UInt32 {
    // RGBA bytes, little-endian on both supported macOS architectures.
    @inline(__always) fileprivate var r: Int { Int(self & 255) }
    @inline(__always) fileprivate var g: Int { Int(self >> 8 & 255) }
    @inline(__always) fileprivate var b: Int { Int(self >> 16 & 255) }
    @inline(__always) var greenBar: Bool { g >= 100 && g - r > 40 && g - b > 28 }
    @inline(__always) var redBar: Bool { r >= 140 && r - g > 69 && r - b > 54 }
    @inline(__always) fileprivate var redFringe: Bool { r > g + 35 && r > b + 28 && luma < 90 }
    @inline(__always) fileprivate var blueResource: Bool { b >= 97 && b - r > 49 && b - g >= 16 }
    @inline(__always) fileprivate var yellowResource: Bool { r >= 155 && g >= 120 && r - b >= 65 && g - b >= 45 }
    @inline(__always) fileprivate var furyResource: Bool { r >= 145 && r - b >= 55 && r - g >= 18 }
    @inline(__always) fileprivate var anyResource: Bool { blueResource || yellowResource || furyResource }
    @inline(__always) fileprivate var whiteResource: Bool { luma >= 105 && muted }
    @inline(__always) fileprivate var shieldFill: Bool { (luma >= 105 && muted) || (b >= 120 && r >= 95 && b - g >= 18 && r - g >= 10) }
    @inline(__always) fileprivate var goldTrim: Bool { r >= 75 && r - b >= 38 && g - b >= 22 && r >= g }
    @inline(__always) var rail: Bool { r < 38 && g < 42 && b < 48 }
    @inline(__always) var trough: Bool { r < 84 && g < 86 && b < 93 && abs(r - g) <= 25 && abs(g - b) <= 28 }
    @inline(__always) var brightOrb: Bool { greenBar && g >= 184 && r < 143 && b < 160 }
    @inline(__always) var circularOrb: Bool { g >= 145 && g - r >= 75 && g - b >= 20 && r < 145 }
    @inline(__always) var ink: Bool { r >= 172 && g >= 154 && b >= 99 && abs(r - g) < 65 }
    @inline(__always) var luma: Int { (r + 2 * g + b) / 4 }
    @inline(__always) var muted: Bool { abs(r - g) <= 17 && abs(g - b) <= 17 }
    @inline(__always) fileprivate func fill(_ ally: Bool) -> Bool { ally ? greenBar : redBar }
}

struct MayhemVisionReading: Sendable {
    static let maxAge: TimeInterval = 3.0
    let capturedAt: Date
    let request: MayhemVisionRequest
    let squad: MayhemSquadHealth
    let enemies: MayhemEnemyBarSummary
    let scanMs: Double

    func valid(for current: MayhemVisionRequest?, at now: Date) -> Bool {
        guard let current else { return false }
        return (0...Self.maxAge).contains(now.timeIntervalSince(capturedAt)) && request.sameRoster(as: current)
    }

    var fields: MayhemSessionLogger.Fields {
        ["allyRows": squad.allyHPFractions.count, "allyLow": squad.allyLowCount, "allyUlts": squad.allyUltsReady,
         "enemyBars": enemies.visibleEnemyBars, "enemyLow": enemies.lowHealthEnemies,
         "scanMs": (scanMs * 100).rounded() / 100,
         "confidence": "ally_\(squad.confidence.rawValue) enemy_\(enemies.confidence.rawValue)"]
    }
}

/// Value state owned by CardScanner. The second observation confirms the
/// first. A single miss clears evidence immediately, without a hold period.
struct MayhemSquadVision {
    static let interval: TimeInterval = 0.85
    private struct Sample {
        let timestamp: Date
        let request: MayhemVisionRequest
        let width, height: Int
        let allies: MayhemAllyHUDDetector.Reading?
        let enemies: MayhemEnemyBarSummary
    }
    private var previous: Sample?
    private var lastAttempt: Date?

    static func hasShop(_ lines: [RecognizedLine]) -> Bool {
        let labels = ["recommended", "all items", "item sets", "builds into", "click here to search", "purchase item",
                      "sell item", "commonly built", "모든 아이템", "추천 아이템", "所有物品"]
        return lines.prefix(128).contains { line in
            guard line.confidence >= 0.35 else { return false }
            let text = line.text.lowercased()
            return labels.contains { text.contains($0) }
        }
    }

    mutating func scan(_ image: CGImage, at date: Date, request: MayhemVisionRequest,
                       obstructed: Bool = false, shopVisible: Bool = false) -> MayhemVisionReading? {
        let start = CFAbsoluteTimeGetCurrent()
        func reading(_ squad: MayhemSquadHealth? = nil, _ enemies: MayhemEnemyBarSummary = .init()) -> MayhemVisionReading {
            .init(capturedAt: date, request: request, squad: squad ?? .init(selfHPFraction: request.selfHPFraction),
                  enemies: enemies, scanMs: max(0, (CFAbsoluteTimeGetCurrent() - start) * 1000))
        }
        guard !obstructed, (0...4).contains(request.alliesAlive), (0...5).contains(request.enemiesAlive) else {
            self = .init()
            return reading()
        }
        if let previous, !request.sameRoster(as: previous.request) ||
            image.width != previous.width || image.height != previous.height ||
            !(0...MayhemVisionReading.maxAge).contains(date.timeIntervalSince(previous.timestamp)) {
            self = .init()
        }
        let hudOnly = request.selfDead || shopVisible
        if let lastAttempt, (0..<Self.interval).contains(date.timeIntervalSince(lastAttempt)) {
            // A shop opened between scans. Never carry visible enemy evidence
            // through the panel or start another capture to clear it.
            if hudOnly, previous?.enemies.confidence == .confirmed {
                previous = nil
                return reading()
            }
            return nil
        }
        lastAttempt = date
        guard let frame = MayhemVisionFrame(image), hudOnly || frame.playfieldVisible else {
            previous = nil
            return reading()
        }
        let allies = MayhemAllyHUDDetector.locate(frame, alive: request.alliesAlive)
        let opponents = hudOnly ? MayhemEnemyBarSummary() : MayhemEnemyBarScanner.measure(frame, alive: request.enemiesAlive)
        let prior = previous
        previous = Sample(timestamp: date, request: request, width: image.width, height: image.height,
                          allies: allies, enemies: opponents)
        guard let prior else { return reading() }
        var squad = MayhemSquadHealth(selfHPFraction: request.selfHPFraction)
        if let allies, let before = prior.allies, allies.layout == before.layout {
            squad = .init(selfHPFraction: request.selfHPFraction, allyHPFractions: allies.health,
                          ready: zip(allies.ready, before.ready).map { $0 && $1 }, confidence: .confirmed)
        }
        var enemies = MayhemEnemyBarSummary()
        if opponents.visibleEnemyBars == prior.enemies.visibleEnemyBars, let mean = opponents.averageEnemyHP,
           let last = prior.enemies.averageEnemyHP {
            enemies = .init(visibleEnemyBars: opponents.visibleEnemyBars,
                lowHealthEnemies: min(opponents.lowHealthEnemies, prior.enemies.lowHealthEnemies),
                averageEnemyHP: mean * 0.75 + last * 0.25, confidence: .confirmed)
        }
        return reading(squad, enemies)
    }
}
