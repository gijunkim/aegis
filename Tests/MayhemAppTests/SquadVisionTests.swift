import CoreGraphics
import Foundation
import RiftCore
import Testing
@testable import Aegis
@testable import MayhemDomainCore

/// Procedural test art only. No screen recording, player data or external files.
private struct ArenaFrame {
    enum Layout: CaseIterable { case right, left, aboveMap, aboveLeftMap }
    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> UInt32 {
        UInt32(r | (g << 8) | (b << 16)) | 0xff000000
    }
    let w, h: Int
    private var pixels: [UInt32]
    private let black = rgb(10, 15, 19)
    private let empty = rgb(48, 52, 57)
    var green = rgb(58, 167, 78)
    var red = rgb(203, 57, 54)

    init(_ width: Int = 1600, _ height: Int = 900, offset: Int = 0) {
        w = width
        h = height
        // Textured, desaturated terrain independent of the gauges.
        let tile = (0..<64).map { n -> UInt32 in
            let shade = ((n + offset) * 17) % 42
            return Self.rgb(58 + shade, 82 + shade, 103 + shade)
        }
        var data = Array(repeating: tile, count: (w * h + 63) / 64).flatMap { $0 }
        data.removeLast(data.count - w * h)
        pixels = data
    }

    mutating func rect(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ c: UInt32) {
        guard x >= 0, y >= 0, width >= 0, height >= 0, x + width <= w, y + height <= h else { return }
        pixels.withUnsafeMutableBufferPointer { buffer in
            for row in y..<(y + height) {
                (buffer.baseAddress! + row * w + x).update(repeating: c, count: width)
            }
        }
    }

    mutating func team(_ layout: Layout = .right, _ health: [Double] = [0.84, 0.27, 0.46, 1.0],
                       scale: Double = 1, jitter: Int = 0, orbs: Set<Int> = [0, 2], shift: Int = 0,
                       broken: Bool = false) {
        let horizontal = layout == .aboveMap || layout == .aboveLeftMap
        let size = Int((Double(h) * 0.044 * scale).rounded()), pitch = size * (horizontal ? 115 : 134) / 100
        let thick = max(2, size / 9)
        for (i, hp) in health.enumerated() {
            let x = (layout == .left || layout == .aboveLeftMap ? w / 45 :
                     w - w / 45 - size - (horizontal ? pitch * 3 : 0)) + (horizontal ? i * pitch : 0) + shift
            let y = (horizontal ? h * 73 / 100 : h / 4 + i * pitch) + (i == 2 ? jitter : 0) + shift
            rect(x - 1, y - size - 1, size + 2, size + thick + 2, black)
            rect(x, y - size, size, size - 1, hp > 0 ? Self.rgb(137, 92, 46) : Self.rgb(82, 85, 87))
            rect(x + 3, y - size + 3, size / 2, size - 5, hp > 0 ? Self.rgb(47, 31, 74) : Self.rgb(34, 37, 38))
            rect(x, y, size, thick, empty)
            rect(x, y, Int((hp * Double(size)).rounded()), thick, green)
            if broken && i == 3 { rect(x + 2, y - 1, size - 3, 1, empty) }
            if orbs.contains(i) && hp > 0 {
                let cx = x + size * 9 / 10, cy = y - size * 9 / 10, r = max(2, size / 12)
                for dy in -(r + 3)...(r + 3) {
                    for dx in -(r + 3)...(r + 3) where dx * dx + dy * dy <= (r + 3) * (r + 3) {
                        rect(cx + dx, cy + dy, 1, 1, dx * dx + dy * dy <= r * r ? Self.rgb(68, 247, 100) : black)
                    }
                }
            }
        }
    }

    mutating func opponents(_ health: [Double] = [0.22, 0.66, 0.31], badge: Bool = true, scale: Double = 1,
                            shift: Int = 0, ticks: Bool = true, broken: Bool = false, panel: Bool = false) {
        let width = Int(Double(h) * 0.109 * scale), height = max(3, width / 11)
        for (i, hp) in health.enumerated() {
            let x = w * (24 + (i % 3) * 20) / 100 + shift, y = (panel ? h * 86 / 100 : h * (32 + (i / 3) * 13) / 100) + shift
            let fill = Int((hp * Double(width)).rounded())
            rect(x - 1, y - 1, width + 2, height + 2, black)
            rect(x, y, width, height, empty)
            rect(x, y, fill, height, red)
            if ticks {
                for tick in stride(from: 12, to: fill - 1, by: 12) { rect(x + tick, y, 1, height, black) }
            }
            if broken { rect(x + width / 2, y - 1, width / 3, 1, red) }
            if badge {
                let side = max(8, Int((Double(width) * 0.16).rounded()))
                let left = x - side - 1, top = y + height / 2 - side / 2
                rect(left - 1, top - 1, side + 2, side + 2, black)
                let digit = Self.rgb(251, 237, 188)
                rect(left + side / 3, top + side / 5, 1, side * 3 / 5, digit)
                rect(left + side * 2 / 3, top + side / 5, 1, side * 3 / 5, digit)
                rect(left + side / 3, top + side / 5, side / 3, 1, digit)
            }
        }
    }

    /// A separate compact layout with round frames, a dark empty track and
    /// variable resource levels. The extra dimmed disc has no health gauge.
    mutating func roundTeam(mana: Bool = true, portraits: Bool = true, jitter: Int = 0) {
        let size = Int((Double(h) / 24).rounded()), thick = max(3, h / 144)
        let y = h * 72 / 100, pitch = Double(h) * 0.060
        let radius = size * 3 / 5, rim = max(2, size / 9)
        for i in -1..<4 {
            let x = w - w / 105 - size - Int((Double(3 - i) * pitch).rounded()) + (i == 2 ? jitter : 0)
            if portraits {
                let cx = x + size / 2, cy = y - radius
                for dy in -radius...radius {
                    for dx in -radius...radius {
                        let r2 = dx * dx + dy * dy
                        guard r2 <= radius * radius else { continue }
                        let shade = dx + dy > 0
                        let art = i < 0 ? (shade ? Self.rgb(73, 73, 73) : Self.rgb(45, 45, 45)) :
                            (shade ? Self.rgb(177, 124, 91) : Self.rgb(52, 42, 70))
                        rect(cx + dx, cy + dy, 1, 1, r2 > (radius - rim) * (radius - rim) ? black : art)
                    }
                }
            }
            guard i >= 0 else { continue }
            let fill = Int((Double(size) * [1.0, 0.21, 0.26, 0.88][i]).rounded())
            rect(x - 1, y - 1, size + 2, thick * 2 + 2, Self.rgb(78, 72, 60))
            rect(x, y, size, thick * 2, black)
            rect(x, y, fill, thick, Self.rgb(22, 188, 59))
            if mana {
                let resource = Int((Double(size) * [1.0, 0.76, 0.65, 0.18][i]).rounded())
                rect(x, y + thick + i % 2, resource, thick / 2, Self.rgb(24, 134, 200))
            }
        }
    }

    mutating func overhead(badge: Bool = true, mana: Bool = true, hp: Double = 0.54) {
        let x = w * 41 / 100, y = h / 48, width = h * 87 / 1000, thick = h / 144
        let side = width / 5, left = x - side - side / 4
        rect(x - 1, y - 1, width + 2, thick * 2 + 2, Self.rgb(63, 67, 71))
        rect(x, y, width, thick * 2, black)
        rect(x, y, Int((hp * Double(width)).rounded()), thick, Self.rgb(183, 52, 45))
        if mana { rect(x, y + thick + 1, width * 4 / 5, thick / 2, Self.rgb(38, 123, 174)) }
        if badge {
            let top = y + thick * 3 / 4 - side / 2
            let ink = Self.rgb(161, 132, 112)
            rect(left, top, side, side, Self.rgb(49, 14, 17))
            rect(left + side / 2, top + side / 4, max(1, side / 7), side / 2, ink)
            rect(left + side / 4, top + side / 2, side / 2, 1, ink)
        }
        // Red minion bars above the action and an item tile with no plate.
        for i in 0..<4 {
            rect(w / 3 + i * width, h / 12, width / 2, thick, red)
        }
        rect(w / 2, h / 2, width, width, red)
    }

    mutating func distractors(_ kind: Int) {
        switch kind {
        case 0: rect(0, 0, w, h, black)
        case 1: rect(w / 10, h / 10, w * 8 / 10, h * 7 / 10, red)
        case 2: opponents([0.17, 0.26, 0.74, 0.45, 0.28], badge: false, scale: 0.49)
        case 3: opponents(badge: false)
        case 4: opponents(broken: true)
        case 5: opponents(panel: true)
        case 6: opponents([0.12, 0.28, 0.97, 0.15, 0.18, 0.37])
        case 7: team(.left, [0.21, 1.0, 0.64])
        case 8: team(.right, jitter: 13)
        case 9: team(.aboveMap, broken: true)
        case 10: team(.right, scale: 1.7)
        case 11: team(); opponents(); rect(w / 5, h / 6, w * 3 / 5, h * 56 / 100, Self.rgb(18, 35, 49))
        case 12: team(); opponents(); rect(w / 5, h / 6, w * 3 / 5, h * 56 / 100, Self.rgb(72, 85, 95))
        case 13: team(); opponents()
        case 14: team(); opponents(); rect(0, 0, w, h, Self.rgb(248, 248, 245))
        case 15:
            for i in 0..<120 {
                let x = (i * 283) % (w - 60), y = (i * 113) % (h - 22)
                rect(x, y, 51, 6, red)
                rect(x + 12, y + 5, 18, 12, green)
            }
        case 16: opponents([0.96, 0.78, 0.17], badge: true, scale: 0.62)
        case 17: opponents([0.74], badge: true, scale: 1.56)
        case 18: team(.right); team(.left)
        case 19: team(.right, [0.2, 0.8, 0.61, 0.75], jitter: -9)
        case 20:
            team(.left, [0.62, 0.57, 0.59, 0.68])
            rect(w / 45 - 4, h / 4 - 4, 23, 25, Self.rgb(67, 55, 46))
        case 21:
            // Red spell, framed meter and nearby text instead of a level badge.
            opponents([0.27], badge: false, ticks: false)
            rect(w * 24 / 100 - 12, h * 32 / 100 + 3, 9, 3, Self.rgb(252, 228, 174))
        case 22:
            // A UI row crossing the expected HUD region.
            team(.aboveMap)
            rect(w * 88 / 100, h * 73 / 100 - 3, w / 9, 8, Self.rgb(191, 148, 56))
        case 23:
            // Saturated and neutral fragments with no continuous rail.
            for i in 0..<700 {
                let x = (i * 503) % (w - 75), y = (i * 43) % (h - 16)
                rect(x, y, 66, 9, black)
                rect(x, y + 2, 25, 4, i.isMultiple(of: 2) ? red : green)
            }
        case 24:
            // Red + dark HUD segments next to a bright but filled square.
            opponents([0.22], badge: false)
            let side = Int(Double(h) * 0.017)
            rect(w * 24 / 100 - side - 1, h * 32 / 100 - 3, side, side, Self.rgb(243, 224, 184))
        case 25:
            // A cropped level-less thin red gauge still has the expected width.
            let x = w / 2, y = h / 2, length = h / 9
            rect(x - 1, y - 1, length + 2, 4, black)
            rect(x, y, length, 2, red)
        case 26:
            // Valid portrait edge under the shop. A large dark tinted area
            // with texture defeats a simple uniform-pixel check.
            team()
            for i in 0..<100 {
                let y = h * (18 + i / 2) / 100
                let shade = 15 + i * 7 % 19
                rect(w / 5, y, 3 * w / 5, h / 80, Self.rgb(shade, shade + 9, shade + 12))
            }
        case 27:
            // Unframed HP rows under four identically spaced flat tiles.
            for i in 0..<4 {
                let x = w / 30, y = h * (33 + i * 7) / 100, side = h / 22
                rect(x - 1, y - side, side + 2, side + 6, black)
                rect(x, y - side + 1, side, side - 2, Self.rgb(74, 108, 169))
                rect(x, y, side, 4, green)
            }
        case 28, 29:
            // A dark seam after a long red fill must not manufacture a
            // shorter, completely full gauge. The rails continue beyond it.
            opponents([0.87], ticks: false)
            let length = Int(Double(h) * 0.109), fill = Int((Double(length) * 0.87).rounded())
            rect(w * 24 / 100 + fill, h * 32 / 100, kind == 28 ? length - fill : 1, length / 11, black)
        case 30:
            // An opaque green UI panel with plausible but cut-off red bars.
            opponents([0.23, 0.8])
            rect(w / 5, h / 5, w * 3 / 5, h / 2, green)
        case 31:
            // Every portrait is still visible but each gauge ends in a
            // featureless black section merging into its right cap.
            team(.right, [0.85, 0.85, 0.85, 0.85], orbs: [])
            let size = Int((Double(h) * 0.044).rounded()), fill = Int((0.85 * Double(size)).rounded())
            for i in 0..<4 {
                rect(w - w / 45 - size + fill, h / 4 + i * (size * 134 / 100),
                     size - fill, max(2, size / 9), black)
            }
        default: break
        }
    }

    var image: CGImage {
        let data = pixels.withUnsafeBytes { Data($0) }
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4 * w,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: .init(rawValue: info),
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

@Suite(.serialized) struct SquadVisionTests {
    private let time = Date(timeIntervalSince1970: 100)
    private let idleCapture: TimeInterval = 0.9
    private let live = MayhemVisionRequest(selfHPFraction: 0.711, alliesAlive: 4, enemiesAlive: 5)

    @Test func circularTeamAndTopStripWithResourceBars() throws {
        for (w, h) in [(1024, 576), (1600, 900)] {
            var art = ArenaFrame(w, h)
            art.roundTeam()
            art.overhead()
            let image = art.image
            let frame = try #require(MayhemVisionFrame(image))
            let allies = try #require(MayhemAllyHUDDetector.locate(frame, alive: 4))
            #expect(allies.layout.horizontal && allies.health.count == 4)
            #expect(zip(allies.health, [1, 0.21, 0.26, 0.88]).allSatisfy { abs($0 - $1) <= 0.025 })
            #expect(allies.ready == [false, false, false, false])
            let enemies = MayhemEnemyBarScanner.measure(frame, alive: 5)
            #expect(enemies.visibleEnemyBars == 1 && abs((enemies.averageEnemyHP ?? 0) - 0.54) < 0.015)
            var scanner = MayhemSquadVision()
            _ = scanner.scan(image, at: time, request: live)
            let pair = scanner.scan(image, at: time + idleCapture, request: live)
            #expect(pair?.squad.allyLowCount == 2 && pair?.enemies.visibleEnemyBars == 1)
        }
    }

    @Test func shopLeavesAlliesVisibleButPickerOrScoreboardClearsBoth() throws {
        var art = ArenaFrame(1600, 900)
        art.roundTeam()
        art.overhead(hp: 0.26)
        let scene = art.image
        art.rect(300, 140, 1000, 520, ArenaFrame.rgb(12, 30, 39))
        let shop = art.image
        let frame = try #require(MayhemVisionFrame(shop))
        #expect(!frame.playfieldVisible && MayhemEnemyBarScanner.measure(frame, alive: 5).lowHealthEnemies == 1)
        var scanner = MayhemSquadVision()
        _ = scanner.scan(scene, at: time, request: live)
        #expect(scanner.scan(scene, at: time + 1, request: live)?.enemies.visibleEnemyBars == 1)
        #expect(scanner.scan(shop, at: time + 1.1, request: live, shopVisible: true)?.enemies.visibleEnemyBars == 0)
        var dead = live
        dead.selfDead = true
        dead.selfHPFraction = 0
        for (index, request) in [live, dead].enumerated() {
            let t = time + Double(index * 5 + 2)
            _ = scanner.scan(shop, at: t, request: request, shopVisible: true)
            let pair = scanner.scan(shop, at: t + 1, request: request, shopVisible: true)
            #expect(pair?.squad.allyLowCount == 2 && pair?.enemies.confidence == .unavailable)
            let blocked = scanner.scan(shop, at: t + 1.1, request: request, obstructed: true, shopVisible: true)
            #expect(blocked?.squad.confidence == .unavailable && blocked?.enemies.confidence == .unavailable)
            #expect(scanner.scan(scene, at: t + 2, request: request)?.squad.confidence == .unavailable)
            let back = scanner.scan(scene, at: t + 3, request: request)
            #expect(back?.squad.allyLowCount == 2 && back?.enemies.visibleEnemyBars == (request.selfDead ? 0 : 1))
        }
    }

    @Test func circularTeamHandlesManalessEnergyDeadTimersAndTopCenterReadyOrbs() throws {
        for (w, h) in [(1024, 576), (1600, 900)] {
            var art = ArenaFrame(w, h)
            let size = Int((Double(h) / 23.0).rounded()), thick = max(3, h / 150)
            let y = h * 72 / 100, pitch = Double(size) * 1.38
            let radius = size * 3 / 5, rim = max(2, size / 9)
            let black = ArenaFrame.rgb(19, 19, 19)
            let goldBorder = ArenaFrame.rgb(104, 76, 30)
            let hps = [0.49, 0.97, 0.59, 0.0]
            // Slot 0: blue mana, cooldown dial; Slot 1: yellow energy, glowing 12 o'clock orb;
            // Slot 2: manaless dark trough with gold trim, glowing 12 o'clock orb;
            // Slot 3: dead grayscale portrait (bright highlights) + red countdown timer, no HP bar.
            for i in 0..<4 {
                let x = w - w / 90 - size - Int((Double(3 - i) * pitch).rounded())
                let cx = x + size / 2, cy = y - radius
                for dy in -radius...radius {
                    for dx in -radius...radius {
                        let r2 = dx * dx + dy * dy
                        guard r2 <= radius * radius else { continue }
                        let shade = dx + dy > 0
                        let artColor = i == 3
                            ? (shade ? ArenaFrame.rgb(185, 185, 185) : ArenaFrame.rgb(22, 22, 22))
                            : (shade ? ArenaFrame.rgb(177, 124, 91) : ArenaFrame.rgb(52, 42, 70))
                        art.rect(cx + dx, cy + dy, 1, 1, r2 > (radius - rim) * (radius - rim) ? black : artColor)
                    }
                }
                if i < 3 {
                    let fill = Int((Double(size) * hps[i]).rounded())
                    art.rect(x - 1, y - 1, size + 2, thick * 2 + 3, goldBorder)
                    art.rect(x, y, size, thick * 2 + 1, black)
                    art.rect(x, y, fill, thick, ArenaFrame.rgb(0, 205, 48))
                    if i == 0 {
                        art.rect(x, y + thick + 1, size - 1, max(2, thick - 2), ArenaFrame.rgb(0, 157, 246))
                    } else if i == 1 {
                        art.rect(x, y + thick + 1, size * 3 / 4, max(2, thick - 2), ArenaFrame.rgb(228, 196, 48))
                    }
                    // Top-center 12 o'clock bezel: cooldown pie (blue) on slot 0, ready emerald-mint gem on slots 1 & 2.
                    let ox = x + size / 2, oy = y - size * 108 / 100
                    let r = max(2, (size * 13) / 100), outer = r + max(2, size / 16)
                    for dy in -outer...outer {
                        for dx in -outer...outer {
                            let d2 = dx * dx + dy * dy
                            guard d2 <= outer * outer else { continue }
                            if d2 <= r * r {
                                let c = i == 0
                                    ? ArenaFrame.rgb(18, 44, 78)
                                    : (d2 <= max(1, (r / 2) * (r / 2)) ? ArenaFrame.rgb(81, 255, 226) : ArenaFrame.rgb(0, 188, 146))
                                art.rect(ox + dx, oy + dy, 1, 1, c)
                            } else {
                                art.rect(ox + dx, oy + dy, 1, 1, black)
                            }
                        }
                    }
                } else {
                    // Red respawn countdown across lower edge of dead circular portrait.
                    art.rect(cx - 2, y - 2, 5, thick + 4, ArenaFrame.rgb(245, 10, 10))
                }
            }
            let frame = try #require(MayhemVisionFrame(art.image))
            let allies = try #require(MayhemAllyHUDDetector.locate(frame, alive: 3))
            #expect(allies.layout.horizontal && allies.layout.circular)
            #expect(allies.health.count == 3)
            #expect(zip(allies.health, [0.49, 0.97, 0.59]).allSatisfy { abs($0 - $1) <= 0.03 })
            #expect(allies.ready == [false, true, true])
        }
        // Negative control: circular dead slot without a red respawn timer must fail closed.
        var noTimer = ArenaFrame(1600, 900)
        noTimer.roundTeam()
        let f = try #require(MayhemVisionFrame(noTimer.image))
        #expect(MayhemAllyHUDDetector.locate(f, alive: 3) == nil)
    }

    @Test func shieldedOOMWhiteResourceAlliesAndTickedEnemyOverheadBarsConfirm() throws {
        var art = ArenaFrame(1600, 900)
        let size = 39, thick = 6, y = 649, pitch = 54
        let radius = size * 3 / 5, rim = max(2, size / 9)
        let black = ArenaFrame.rgb(19, 19, 19)
        let goldBorder = ArenaFrame.rgb(104, 76, 30)
        let hps = [0.49, 0.92, 0.59, 0.74]
        for i in 0..<4 {
            let x = 1392 + i * pitch
            let cx = x + size / 2, cy = y - radius
            for dy in -radius...radius {
                for dx in -radius...radius {
                    let r2 = dx * dx + dy * dy
                    guard r2 <= radius * radius else { continue }
                    let artColor = (dx + dy > 0) ? ArenaFrame.rgb(177, 124, 91) : ArenaFrame.rgb(52, 42, 70)
                    art.rect(cx + dx, cy + dy, 1, 1, r2 > (radius - rim) * (radius - rim) ? black : artColor)
                }
            }
            let fill = Int((Double(size) * hps[i]).rounded())
            art.rect(x - 1, y - 1, size + 2, thick * 2 + 3, goldBorder)
            art.rect(x, y, size, thick * 2 + 1, black)
            art.rect(x, y, fill, thick, ArenaFrame.rgb(0, 205, 48))
            if i == 0 {
                // White shield across missing HP + full blue mana.
                art.rect(x + fill, y, 12, thick, ArenaFrame.rgb(235, 238, 240))
                art.rect(x, y + thick + 1, size, 4, ArenaFrame.rgb(0, 157, 246))
            } else if i == 1 {
                // Low OOM mana (3px blue, previously rejected in 1-12% dead zone).
                art.rect(x, y + thick + 1, 3, 4, ArenaFrame.rgb(0, 157, 246))
            } else if i == 2 {
                // Purple magic shield + white/grey Rumble heat bar.
                art.rect(x + fill, y, 10, thick, ArenaFrame.rgb(155, 85, 220))
                art.rect(x, y + thick + 1, 16, 4, ArenaFrame.rgb(184, 186, 188))
            } else {
                // Red fury bar.
                art.rect(x, y + thick + 1, 20, 4, ArenaFrame.rgb(220, 62, 34))
            }
        }
        // Overhead ticked enemy champion bar with 100-HP top ticks, 1000-HP 2px ticks,
        // white shield on missing HP, yellow energy strip, and dark level plate.
        let ex = 640, ey = 213, ew = 78, eh = 7, efill = 52
        art.rect(ex - 1, ey - 1, ew + 2, eh + 7, ArenaFrame.rgb(32, 28, 31))
        art.rect(ex, ey, ew, eh, black)
        art.rect(ex, ey, efill, eh, ArenaFrame.rgb(205, 52, 48))
        art.rect(ex + efill, ey, 14, eh, ArenaFrame.rgb(232, 234, 236))
        for tx in stride(from: 6, to: efill - 1, by: 6) {
            art.rect(ex + tx, ey, 1, 4, black)
        }
        art.rect(ex + 28, ey, 2, eh, black)
        art.rect(ex, ey + eh + 2, ew, 3, ArenaFrame.rgb(228, 196, 48))
        let side = 15, bx = ex - side - 3, by = ey + eh * 3 / 4 - side / 2
        art.rect(bx, by, side, side, ArenaFrame.rgb(26, 22, 24))
        art.rect(bx + 5, by + 3, 2, 9, ArenaFrame.rgb(236, 222, 180))
        art.rect(bx + 9, by + 3, 2, 9, ArenaFrame.rgb(236, 222, 180))

        let frame = try #require(MayhemVisionFrame(art.image))
        let allies = try #require(MayhemAllyHUDDetector.locate(frame, alive: 4))
        #expect(allies.health.count == 4)
        #expect(zip(allies.health, hps).allSatisfy { abs($0 - $1) <= 0.03 })
        let enemies = MayhemEnemyBarScanner.measure(frame, alive: 5)
        #expect(enemies.visibleEnemyBars == 1)
        #expect(abs((enemies.averageEnemyHP ?? 0) - Double(efill) / Double(ew)) <= 0.03)
    }

    @Test func compactGaugesStillRequireIndependentEvidence() throws {
        for (w, h) in [(1024, 576), (1600, 900)] {
            for kind in 0..<3 {
                var art = ArenaFrame(w, h)
                art.roundTeam(mana: kind != 0, portraits: kind != 1, jitter: kind == 2 ? 9 : 0)
                art.overhead(badge: kind == 0, mana: kind != 0)
                let frame = try #require(MayhemVisionFrame(art.image))
                #expect(MayhemAllyHUDDetector.locate(frame, alive: 4) == nil)
                #expect(MayhemEnemyBarScanner.measure(frame, alive: 5).visibleEnemyBars == 0)
            }
        }
    }

    @Test func layoutsAndScale() throws {
        var total = 0, exact = 0, costs = [Double]()
        for (w, h) in [(960,540), (1280,720), (1440,900), (1600,900), (1600,1000)] {
            for (index, layout) in ArenaFrame.Layout.allCases.enumerated() {
                var frame = ArenaFrame(w, h)
                frame.team(layout, shift: index)
                frame.opponents(shift: index)
                let image = frame.image
                var scanner = MayhemSquadVision()
                let pendingResult = scanner.scan(image, at: time, request: live)
                let pending = try #require(pendingResult)
                #expect(pending.squad.confidence == .unavailable && pending.enemies.confidence == .unavailable)
                let readingResult = scanner.scan(image, at: time + idleCapture, request: live)
                let reading = try #require(readingResult)
                let diagnostic = "\(w)x\(h) \(layout) \(reading.squad) \(reading.enemies)"
                #expect(reading.squad.allyHPFractions.count == 4, Comment(rawValue: diagnostic))
                #expect(reading.squad.ready == [true, false, true, false], Comment(rawValue: diagnostic))
                #expect(reading.squad.selfHPFraction == live.selfHPFraction && reading.squad.allyLowCount == 1)
                #expect(reading.enemies.visibleEnemyBars == 3 && reading.enemies.lowHealthEnemies == 2, Comment(rawValue: diagnostic))
                #expect(abs((reading.enemies.averageEnemyHP ?? 0) - 0.3967) < 0.02)
                #expect(zip(reading.squad.allyHPFractions, [0.84,0.27,0.46,1]).allSatisfy { abs($0 - $1) < 0.025 })
                if reading.squad.allyLowCount == 1 && reading.squad.allyUltsReady == 2 && reading.enemies.lowHealthEnemies == 2 { exact += 1 }
                total += 1
                costs += [pending.scanMs, reading.scanMs]
            }
        }
        costs.sort()
        print("AEGIS25 layouts=\(total) matched=\(exact) p50Ms=\(costs[costs.count / 2]) p95Ms=\(costs[costs.count * 95 / 100])")
    }

    @Test func adverseScenes() throws {
        var count = 0, falsePositives = 0
        for (w, h) in [(1280,720), (1440,900)] {
            for kind in 0...15 {
                var frame = ArenaFrame(w, h, offset: kind)
                frame.distractors(kind)
                let image = frame.image
                var scanner = MayhemSquadVision()
                for tick in 0...1 {
                    let sampleResult = scanner.scan(image, at: time + Double(tick) * idleCapture, request: live, obstructed: kind == 13)
                    let sample = try #require(sampleResult)
                    let detected = sample.squad.confidence == .confirmed || sample.enemies.confidence == .confirmed
                    #expect(!detected, "negative \(w)×\(h) scene \(kind)")
                    if detected { falsePositives += 1 }
                }
                count += 1
            }
        }
        print("AEGIS25 negativeScenes=\(count) falsePositives=\(falsePositives)")
    }

    @Test func deadAllySlotsNeedIndependentPortraitAndRailEvidence() throws {
        var found = 0
        for layout in ArenaFrame.Layout.allCases {
            for mask in 1...14 {
                var frame = ArenaFrame(1440, 900)
                let hp = (0..<4).map { mask & (1 << $0) == 0 ? 0.0 : 0.60 }
                frame.team(layout, hp)
                let image = frame.image
                let alive = mask.nonzeroBitCount
                let request = MayhemVisionRequest(selfHPFraction: 0.68, alliesAlive: alive, enemiesAlive: 4)
                var scanner = MayhemSquadVision()
                _ = scanner.scan(image, at: time, request: request)
                let reading = scanner.scan(image, at: time + idleCapture, request: request)
                #expect(reading?.squad.allyHPFractions.count == alive, "alive mask \(mask) \(layout)")
                #expect(reading?.squad.allyUltsReady == (mask & 5).nonzeroBitCount)
                if reading?.squad.allyHPFractions.count == alive { found += 1 }
            }
        }
        print("AEGIS25 completeDeadFrames=\(found)/56")
        var clipped = ArenaFrame()
        clipped.team(.right, [0.2, 0.4, 0.85])
        let input = try #require(MayhemVisionFrame(clipped.image))
        #expect(MayhemAllyHUDDetector.locate(input, alive: 3) == nil)
        #expect(MayhemAllyHUDDetector.locate(input, alive: 4) == nil)
    }

    @Test func greenHighlightsInsideThePortraitDoNotImplyReadyUlts() throws {
        for (w, h) in [(960,540), (1440,900), (1600,1000)] {
            var frame = ArenaFrame(w,h)
            frame.team(.right, orbs: [])
            let size = Int((Double(h) * 0.044).rounded()), radius = max(2, size / 12)
            let cx = w - w / 45 - size + size * 9 / 10
            for i in 0..<4 {
                let cy = h / 4 + i * (size * 134 / 100) - size * 9 / 10
                let width = [1, 3, radius * 2 + 1, 11][i]
                frame.rect(cx - 6, cy - 6, 13, 13, ArenaFrame.rgb(14, 26, 27))
                frame.rect(cx - width / 2, cy - width / 2, width, width, ArenaFrame.rgb(51, 229, 80))
            }
            let input = try #require(MayhemVisionFrame(frame.image))
            let reading = try #require(MayhemAllyHUDDetector.locate(input, alive: 4))
            #expect(reading.ready == [false, false, false, false], "unexpected orb at \(w)x\(h)")
        }
    }

    @Test func highDensityCapturesUseTheSameBoundedRaster() throws {
        var costs = [Double]()
        for (w,h) in [(1920,1080),(2560,1600),(3200,1800),(3200,2000),(3840,2160),(4096,2560)] {
            var art = ArenaFrame(1600,1600 * h / w)
            art.team(.aboveMap)
            art.opponents()
            let output = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: 4*w, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            output.interpolationQuality = .none
            output.draw(art.image, in: CGRect(x: 0, y: 0, width: w, height: h))
            let image = try #require(output.makeImage())
            let bounded = try #require(MayhemVisionFrame(image))
            #expect(bounded.width == 1600 && bounded.height == art.h)
            var scanner = MayhemSquadVision()
            let a = scanner.scan(image, at: time, request: live)
            let b = scanner.scan(image, at: time + idleCapture, request: live)
            let result = try #require(b)
            costs += [try #require(a).scanMs, result.scanMs]
            #expect(result.squad.allyLowCount == 1 && result.squad.allyUltsReady == 2, "allies \(w)x\(h)")
            #expect(result.enemies.visibleEnemyBars == 3 && result.enemies.lowHealthEnemies == 2, "enemies \(w)x\(h)")
        }
        costs.sort()
        print("AEGIS25 highDensity passes=\(costs.count) medianMs=\(costs[costs.count/2]) maxMs=\(costs.last!)")
    }

    @Test func interruptionAndSingleFrameEffectsDoNotSurvive() throws {
        var frame = ArenaFrame()
        frame.team()
        frame.opponents()
        let valid = frame.image
        var healthy = ArenaFrame()
        healthy.team(orbs: [])
        healthy.opponents([0.7, 0.8, 0.93])
        let clear = healthy.image
        var scanner = MayhemSquadVision()
        func read(_ image: CGImage, _ step: Double, blocked: Bool = false, mask: Int? = nil) -> MayhemVisionReading? {
            var request = live
            request.lifeMask = mask
            return scanner.scan(image, at: time + step, request: request, obstructed: blocked)
        }
        #expect(read(valid, 0)?.enemies.confidence == .unavailable)
        #expect(read(valid, 0.80) == nil)
        #expect(read(clear, 0.90)?.enemies.lowHealthEnemies == 0)
        let oneFlash = try #require(read(valid, 1.80))
        #expect(oneFlash.enemies.lowHealthEnemies == 0 && oneFlash.squad.allyUltsReady == 0)
        #expect(read(valid, 2.70)?.enemies.lowHealthEnemies == 2)
        #expect(read(valid, 2.74, blocked: true)?.squad.confidence == .unavailable)
        #expect(read(valid, 2.80)?.enemies.confidence == .unavailable)
        #expect(read(valid, 3.70)?.squad.confidence == .confirmed)
        #expect(read(valid, 6.80)?.squad.confidence == .unavailable)
        #expect(read(valid, 7.70)?.squad.confidence == .confirmed)
        #expect(read(valid, 8.60, mask: 5)?.enemies.confidence == .unavailable)
        #expect(read(valid, 9.50, mask: 5)?.enemies.confidence == .confirmed)
        #expect(read(valid, 8.00, mask: 5)?.enemies.confidence == .unavailable)
        var empty = ArenaFrame()
        empty.distractors(0)
        #expect(read(empty.image, 9.00, mask: 5)?.squad.confidence == .unavailable)
        #expect(read(valid, 9.90, mask: 5)?.enemies.confidence == .unavailable)
        for text in ["ALL ITEMS", "Recommended", "Item Sets", "Builds Into", "추천 아이템"] {
            let line = RecognizedLine(text: text, x: 0.4, y: 0.5, width: 0.1, height: 0.01, confidence: 0.96)
            #expect(MayhemSquadVision.hasShop([line]))
        }
    }

    @Test func colorScaleAndNegativeSweep() throws {
        let stress = ProcessInfo.processInfo.environment["AEGIS_VISION_STRESS"] == "1"
        let sizes = stress ? [(960,540),(1152,720),(1280,720),(1344,840),(1440,810),(1440,900),(1600,900),(1600,1000)] :
            [(1280,720), (1600,1000)]
        let scales = stress ? [0.80, 0.90, 1.0, 1.11, 1.18] : [0.9, 1.11]
        var positives = 0, missed = 0, negatives = 0, falsePositives = 0
        var costs = [Double](), errors = [Double]()
        let start = ProcessInfo.processInfo.systemUptime
        for (w,h) in sizes {
            for (index, layout) in ArenaFrame.Layout.allCases.enumerated() {
                for (variation, scale) in scales.enumerated() {
                    positives += 1
                    var art = ArenaFrame(w, h, offset: positives)
                    let n = (index + variation) * 6
                    art.green = ArenaFrame.rgb(42 + n, 146 + n, 68 + n)
                    art.red = ArenaFrame.rgb(167 + n, 37 + n, 56 + n)
                    let health = [0.19, 0.52, 0.84, 0.96]
                    art.team(layout, health, scale: scale, orbs: [1,2,3], shift: variation + index)
                    art.opponents([0.14, 0.30, 0.87, 0.56, 1.0], scale: scale, shift: variation, ticks: index % 2 == 0)
                    let image = art.image
                    var scanner = MayhemSquadVision()
                    let a = scanner.scan(image, at: time, request: live)
                    let b = scanner.scan(image, at: time + idleCapture, request: live)
                    let result = try #require(b)
                    costs += [try #require(a).scanMs, result.scanMs]
                    let exact = result.squad.allyHPFractions.count == 4 && result.squad.allyLowCount == 1 &&
                        result.squad.ready == [false,true,true,true] && result.enemies.visibleEnemyBars == 5 &&
                        result.enemies.lowHealthEnemies == 2
                    if !exact {
                        missed += 1
                        if missed <= 6 {
                            Issue.record("Rejected \(w)x\(h) \(layout) \(scale), ready=\(result.squad.ready) enemy=\(result.enemies)")
                        }
                    }
                    errors += zip(result.squad.allyHPFractions, health).map { abs($0 - $1) }
                    if let mean = result.enemies.averageEnemyHP { errors.append(abs(mean - 0.574)) }
                }
            }
            for kind in 0...31 {
                var art = ArenaFrame(w, h, offset: kind)
                art.distractors(kind)
                let image = art.image
                var scanner = MayhemSquadVision()
                for step in 0..<2 {
                    let reading = scanner.scan(image, at: time + Double(step) * idleCapture, request: live, obstructed: kind == 13)
                    let result = try #require(reading)
                    if kind != 13 { costs.append(result.scanMs) }
                    if result.squad.confidence == .confirmed || result.enemies.confidence == .confirmed {
                        falsePositives += 1
                        Issue.record("Unexpected \(w)x\(h) kind \(kind)")
                    }
                }
                negatives += 1
            }
        }
        costs.sort()
        let wall = ProcessInfo.processInfo.systemUptime - start
        print("AEGIS25 stress=\(stress) positivePairs=\(positives) missed=\(missed) negativePairs=\(negatives) falsePositives=\(falsePositives) maxHPError=\(errors.max() ?? 0) testedPasses=\(costs.count) median=\(costs[costs.count / 2]) p95=\(costs[costs.count * 95 / 100]) p99=\(costs[costs.count * 99 / 100]) maxMs=\(costs.last!) wall=\(wall)")
        #expect(falsePositives == 0 && missed == 0)
        #expect((errors.max() ?? 0) <= 0.029)
        if stress { #expect(costs[costs.count * 95 / 100] <= 6) }
    }
}
