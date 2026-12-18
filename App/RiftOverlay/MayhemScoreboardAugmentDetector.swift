import Accelerate
import CoreGraphics
import Foundation
import RiftCore
import MayhemLiveCore

/// Separate from the coach context, session records and network payloads.
/// The live player list is discarded immediately after this lookup is built.
struct MayhemScoreboardRoster: Sendable {
    fileprivate let order: [String]
    fileprivate let chaos: [String]
    fileprivate let index: PlayerUIAnchorRecognition.ExactIndex
    let recognitionLanguages: [String]

    // Scores must retain separator boundaries (1/11/2 and 11/1/2 differ).
    // Each column has its own uniqueness constraint.
    private var scores = [String: [String: [String]]]()

    init(players: [LiveRosterPlayer], champions: [String: MayhemChampion] = [:]) {
        var blue = [String](), red = [String]()
        var labels = [(String, String)]()
        for player in players where players.count == 10 {
            guard let key = ChampionRecognition.canonicalKey(rawChampionName: player.rawChampionName) else { continue }
            switch player.team {
            case "ORDER": blue.append(key)
            case "CHAOS": red.append(key)
            default: continue
            }
            if let k = player.scores?.kills, let d = player.scores?.deaths, let a = player.scores?.assists,
               let team = player.team {
                scores[team, default: [:]]["\(k)/\(d)/\(a)", default: []].append(key)
            }
            let names = [player.riotId, player.riotIdGameName, player.summonerName,
                         player.championName, key, champions[key]?.name]
            for name in names.compactMap({ $0 }) {
                labels.append((name, key))
            }
        }
        order = blue
        chaos = red
        // Vi and many localized champion names are only two characters.
        index = .init(labels: labels, minimumLength: 2)
        let scripts = labels.flatMap { $0.0.unicodeScalars.map(\.value) }
        var languages = ["en-US"]
        if scripts.contains(where: { (0xAC00...0xD7AF).contains($0) }) { languages.append("ko-KR") }
        if scripts.contains(where: { (0x3040...0x30FF).contains($0) }) { languages.append("ja-JP") }
        if scripts.contains(where: { (0x4E00...0x9FFF).contains($0) }) { languages.append("zh-Hans") }
        recognitionLanguages = languages
    }

    private static func slashes(_ text: String) -> String {
        guard !text.utf8.allSatisfy({ $0 < 128 }) else { return text }
        return text.replacingOccurrences(of: "／", with: "/").replacingOccurrences(of: "⁄", with: "/")
    }

    private static func kda(_ text: String) -> String? {
        guard text.contains("/") else { return nil }
        let values = text.components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }
        guard values.count == 3, values.allSatisfy({
            (1...3).contains($0.utf8.count) && ($0 == "0" || !$0.hasPrefix("0")) &&
            $0.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return nil }
        return values.joined(separator: "/")
    }

    // Vision can return a score as 2–5 boxes. Require every separator
    // explicitly and never join two digit fragments or cross the divider.
    static func scoreRows(_ lines: [RecognizedLine]) -> [RecognizedLine] {
        var scores = [RecognizedLine](), parts = [RecognizedLine]()
        for line in lines where line.confidence >= 0.5 && line.text.utf8.count <= 32 {
            let text = slashes(line.text).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) || $0 == 47 || $0 == 32 }) else { continue }
            let score = kda(text)
            let box = RecognizedLine(text: score ?? text, x: line.x, y: line.y,
                width: line.width, height: line.height, confidence: line.confidence)
            if score != nil { scores.append(box) }
            else if line.width > 0, line.width < 0.085, line.height > 0 { parts.append(box) }
        }
        guard parts.count <= 100, parts.contains(where: { $0.text.contains("/") }) else { return scores }
        parts.sort { $0.x < $1.x }
        for start in parts.indices {
            let a = parts[start]
            guard a.text.first != "/" else { continue }
            var last = a, text = a.text, confidence = a.confidence, boxes = 1
            for b in parts[(start + 1)...] {
                if b.x - a.x > 0.105 || boxes >= 5 { break }
                guard (a.x < 0.5) == (b.x < 0.5), abs(b.y - a.y) <= min(0.006, 0.4 * a.height) else { continue }
                let gap = b.x - last.x - (b.width + last.width) / 2
                guard (-0.003...0.011).contains(gap), text.hasSuffix("/") != b.text.hasPrefix("/") else { break }
                text += b.text
                confidence = min(confidence, b.confidence)
                last = b
                boxes += 1
                if let score = kda(text) {
                    let left = a.x - a.width / 2, right = b.x + b.width / 2
                    scores.append(.init(text: score, x: (left + right) / 2, y: a.y, width: right - left,
                                        height: a.height, confidence: confidence))
                    break
                }
            }
        }
        return scores
    }

    fileprivate static func mayBeLabel(_ line: RecognizedLine) -> Bool {
        line.text.contains(where: \.isLetter) && !slashes(line.text).contains("/")
    }

    // Only exact roster labels and intact scores may supplement a second
    // pass. An identical row seen twice counts once, conflicting reads abstain.
    func evidence(primary: [RecognizedLine], supplemental: [RecognizedLine]) -> [RecognizedLine] {
        func sameCell(_ first: RecognizedLine, _ second: RecognizedLine) -> Bool {
            (first.x < 0.5) == (second.x < 0.5) && abs(first.y - second.y) < 0.009
        }
        var output = primary.filter { !Self.slashes($0.text).contains("/") }
        let first = Self.scoreRows(primary)
        let extra = Self.scoreRows(supplemental)
        output += first.filter { row in
            !extra.contains { sameCell(row, $0) && $0.text != row.text }
        }
        output += extra.filter { row in !first.contains { sameCell(row, $0) } }
        let existing = index.anchors(lines: primary.filter(Self.mayBeLabel))
        for line in supplemental where Self.mayBeLabel(line) {
            guard let key = index.anchors(lines: [line]).keys.first else { continue }
            if let current = existing[key], (current.x < 0.5) == (line.x < 0.5),
               abs(current.y - line.y) < 0.009 { continue }
            output.append(line)
        }
        return output
    }

    fileprivate func anchors(lines: [RecognizedLine]) -> [String: HintAnchor] {
        let rows = Self.scoreRows(lines).map { ($0.text, HintAnchor(x: $0.x, y: $0.y)) }
        // Never feed slash-separated scores to the punctuation-folding name index.
        let names = index.anchors(lines: lines.filter(Self.mayBeLabel))
        guard !rows.isEmpty else { return names }
        // A score may occur once on each team. Evaluate both orientations,
        // requiring agreement with any known names. Ties cannot identify owners.
        func resolve(orderLeft: Bool) -> [String: HintAnchor]? {
            guard names.allSatisfy({ (key, label) in
                (label.x < 0.5) == (order.contains(key) == orderLeft)
            }) else { return nil }
            var matches = [String: [HintAnchor]]()
            for (score, position) in rows {
                let team = (position.x < 0.5) == orderLeft ? "ORDER" : "CHAOS"
                guard let keys = scores[team]?[score], keys.count == 1 else { continue }
                matches[keys[0], default: []].append(position)
            }
            let paired = matches.compactMap { key, positions -> (Double, Double)? in
                guard positions.count == 1, let label = names[key] else { return nil }
                return (label.y, label.y - positions[0].y)
            }
            let offsets = paired.map(\.1)
            // Nameplates may be higher than the score text. Calibrate only
            // from distinct, named rows with consistent offsets on this frame.
            let shift: Double
            if let lo = offsets.min(), let hi = offsets.max(), hi - lo <= 0.006, max(abs(lo), abs(hi)) <= 0.024,
               let top = paired.map(\.0).max(), let bottom = paired.map(\.0).min(), top - bottom >= 0.04 {
                shift = (lo + hi) / 2
            } else { shift = 0 }
            var result = names
            for (key, positions) in matches where positions.count == 1 && names[key] == nil {
                let position = HintAnchor(x: positions[0].x, y: positions[0].y + shift)
                // A stale score cannot displace a named row.
                if !names.values.contains(where: { ($0.x < 0.5) == (position.x < 0.5) && abs($0.y - position.y) < 0.02 }) {
                    result[key] = position
                }
            }
            return result
        }
        let options = [true, false].compactMap(resolve).sorted { $0.count > $1.count }
        guard let best = options.first, options.dropFirst().first?.count != best.count else { return names }
        return best
    }
}

/// A coarse, ink-only thumbnail predicts a cell's scale and padding. The final
/// decision always uses the full 24×24 glyph, including the original padding.
struct MayhemGlyphSilhouette: Sendable {
    let bounds: CGRect
    let thumbnail: [Float]

    init?(values: [Float]) {
        guard let dark = values.min(), let bright = values.max() else { return nil }
        let threshold = (dark + bright) / 2
        var left = 24, right = 0, top = 24, bottom = 0
        for i in values.indices where values[i] > threshold {
            left = min(left, i % 24)
            right = max(right, i % 24)
            top = min(top, i / 24)
            bottom = max(bottom, i / 24)
        }
        guard right > left, bottom > top else { return nil }
        bounds = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        guard let sample = GlyphPlane(width: 24, height: 24, pixels: values).sample(bounds, size: 10) else { return nil }
        thumbnail = sample
    }
}

struct MayhemScoreboardAugmentDetector {
    typealias Template = MayhemHeldAugmentDetector.Template
    private struct Hit {
        let id: Int
        let x, y: Double
    }

    /// Aggregate the public catalog once per set of artwork, independent of
    /// the frame. No glyphs, labels or IDs are written to the session.
    struct ArtAudit: Sendable {
        var sharedGroups = 0
        var pairsAbove91 = 0
        var highestCosine: Float = 0

        init(_ templates: [Template]) {
            for (index, template) in templates.enumerated() {
                if template.ids.count > 1 { sharedGroups += 1 }
                for other in templates.prefix(index) where other.ids != template.ids {
                    let cosine = vDSP.dot(template.values, other.values)
                    if cosine > 0.91 { pairsAbove91 += 1 }
                    highestCosine = max(highestCosine, cosine)
                }
            }
        }
    }

    struct Diagnostics: Sendable {
        enum Phase: String, Sendable { case hidden, throttled, layout, artwork, noGlyphs, unmatched, pending, confirmed }
        var locatedRows = 0
        var candidateIslands = 0
        var bestScore = 0.0
        var secondScore = 0.0
        var topMargin: Double { bestScore - secondScore }
        var topGroupSize = 0
        var rejectedSharedArt = 0
        var rejectedMargin = 0
        var rejectedDuplicate = 0
        var rejectedLocation = 0
        var rejectedScore = 0
        var rejectedOverflow = 0
        var phase = Phase.hidden
        var templateCount = 0
        var scoreRows = 0
        var candidateHits = 0
        var art: ArtAudit?
    }
    private(set) var diagnostics = Diagnostics()

    static func isLikelyScoreboard(lines: [RecognizedLine], roster: MayhemScoreboardRoster?,
                                   readings: [HealthRelicTimerReading] = []) -> Bool {
        let central = lines.filter {
            (0.14...0.86).contains($0.x) && (0.20...0.82).contains($0.y) && $0.height < 0.05 && $0.confidence >= 0.3
        }
        func spansRows(_ ys: [Double]) -> Bool {
            (ys.max() ?? 0) - (ys.min() ?? 0) >= 0.04
        }
        let scores = MayhemScoreboardRoster.scoreRows(central)
        if scores.count >= 3 && spansRows(scores.map(\.y)) { return true }
        if let roster {
            let names = roster.index.anchors(lines: central.filter { !$0.text.contains("/") })
            let blue = roster.order.compactMap { names[$0] }
            let red = roster.chaos.compactMap { names[$0] }
            for left in [true, false] {
                if spansRows(blue.filter { ($0.x < 0.5) == left }.map(\.y)),
                   spansRows(red.filter { ($0.x < 0.5) != left }.map(\.y)) { return true }
            }
        }
        guard !readings.isEmpty else { return false }
        let right = central.filter { $0.x > 0.52 }
        let paired = central.filter { line in
            line.x < 0.48 && right.contains { abs($0.y - line.y) < 0.014 }
        }
        return spansRows(paired.map(\.y))
    }

    static func tabScan(lines: [RecognizedLine], roster: MayhemScoreboardRoster?) -> HealthRelicScan {
        let relics = HealthRelicRecognition.scan(lines: lines)
        let visible = isLikelyScoreboard(lines: lines, roster: roster, readings: relics.readings)
        return .init(scoreboardVisible: visible, readings: visible ? relics.readings : [])
    }

    private var epoch: UUID?
    private var previous = [String: [Hit]]()
    private var catalogAudit: (groups: [[Int]], art: ArtAudit)?
    private var lastCapture = Date.distantPast

    /// Called only on the card scanner actor. No image, OCR line, or roster
    /// index is retained. Confirmation requires agreement on two fresh frames.
    mutating func scan(image: CGImage, lines: [RecognizedLine], relicScan: HealthRelicScan,
                       roster: MayhemScoreboardRoster, templates: [Template], epoch: UUID,
                       capturedAt: Date) -> [String: [Int]] {
        diagnostics = Diagnostics()
        if self.epoch != epoch {
            self.epoch = epoch
            catalogAudit = nil
            lastCapture = .distantPast
            previous = [:]
        }
        let elapsed = capturedAt.timeIntervalSince(lastCapture)
        guard relicScan.scoreboardVisible else {
            if elapsed >= 0 { previous = [:] }
            return [:]
        }
        diagnostics.phase = .throttled
        guard elapsed >= 0.4 else { return [:] }
        lastCapture = capturedAt
        var current = [String: [Hit]]()
        defer { previous = current }
        diagnostics.phase = .layout
        diagnostics.templateCount = templates.count
        diagnostics.scoreRows = MayhemScoreboardRoster.scoreRows(lines).count
        guard let layout = Layout(image: image, lines: lines, roster: roster) else { return [:] }
        diagnostics.locatedRows = layout.rows.count
        diagnostics.phase = .artwork
        guard !templates.isEmpty else { return [:] }
        let groups = templates.map(\.ids)
        if catalogAudit?.groups != groups {
            catalogAudit = (groups, ArtAudit(templates))
            previous.removeAll()
        }
        diagnostics.art = catalogAudit?.art
        var confirmed = [String: [Int]]()
        for (key, region) in layout.rows {
            guard !Task.isCancelled, let plane = GlyphPlane(image: image, region: region) else { continue }
            let name = layout.nameX[key].map { $0 - region.minX }
            let hits = Self.hits(in: plane, nameX: name, templates: templates, diagnostics: &diagnostics)
            current[key] = hits.map {
                Hit(id: $0.id, x: region.minX + $0.x * region.width, y: region.minY + $0.y * region.height)
            }
        }
        // A stationary spell icon can pass two reads too. Require a mirrored
        // strip on another row or a glyph directly under a known nameplate.
        // Apply the location check independently to both frames.
        let center = Double(image.width) / 2
        let pitch = layout.rowPitch
        let candidates = current.values.flatMap { $0 }
        diagnostics.candidateHits = candidates.count
        // A common spell can occupy exactly the same mirrored column on
        // both teams. Four copies alone are not independent evidence.
        // Keep direct nameplate support and avoid a hard limit on repeats.
        for (key, hits) in current where !hits.isEmpty {
            current[key] = hits.filter { hit in
                if let name = layout.nameX[key], abs(hit.x - name) <= 1.25 * pitch { return true }
                let distance = abs(hit.x - center)
                let column = candidates.filter {
                    $0.id == hit.id && abs(abs($0.x - center) - distance) <= 0.12 * pitch
                }
                let left = column.filter { $0.x < center }.count
                return left < 2 || column.count - left < 2
            }
        }
        let offsets = current.flatMap { key, hits in hits.map { (key, abs($0.x - center)) } }
        for (key, hits) in current where !hits.isEmpty {
            current[key] = hits.filter { hit in
                if let name = layout.nameX[key], abs(hit.x - name) <= 1.25 * pitch { return true }
                let distance = abs(hit.x - center)
                return offsets.contains { $0.0 != key && abs($0.1 - distance) <= 2.5 * pitch }
            }
        }
        diagnostics.rejectedLocation += candidates.count - current.values.reduce(0) { $0 + $1.count }
        guard current.values.contains(where: { !$0.isEmpty }) else {
            diagnostics.phase = diagnostics.candidateIslands == 0 ? .noGlyphs : .unmatched
            return [:]
        }
        diagnostics.phase = .pending
        guard elapsed <= 3 else { return [:] }
        for (key, hits) in current {
            guard let prior = previous[key] else { continue }
            for hit in hits where prior.contains(where: {
                $0.id == hit.id && abs($0.x - hit.x) < 0.12 * pitch && abs($0.y - hit.y) < 0.12 * pitch
            }) {
                confirmed[key, default: []].append(hit.id)
            }
        }
        if !confirmed.isEmpty { diagnostics.phase = .confirmed }
        return confirmed
    }

    private struct Layout {
        var rows = [String: CGRect]()
        let nameX: [String: Double]
        let rowPitch: Double

        init?(image: CGImage, lines: [RecognizedLine], roster: MayhemScoreboardRoster) {
            guard roster.order.count == 5, roster.chaos.count == 5,
                  Set(roster.order + roster.chaos).count == 10 else { return nil }
            let w = Double(image.width), h = Double(image.height)
            func x(_ u: Double) -> Double { AdaptiveOverlayLayout.contentX(u, width: w, height: h) }
            let labels = lines.filter {
                (0.20...0.83).contains($0.y) && (x(0.12)...x(0.88)).contains($0.x) &&
                abs($0.x - 0.5) >= x(0.505) - 0.5 && $0.height < 0.05
            }
            let anchors = roster.anchors(lines: labels)
            nameX = roster.index.anchors(lines: labels.filter(MayhemScoreboardRoster.mayBeLabel)).mapValues { $0.x * w }
            let blue = roster.order.compactMap { anchors[$0] }
            let red = roster.chaos.compactMap { anchors[$0] }
            // Infer mirrored team display from the labels, never from the
            // active player's side alone. Conflicting columns are unsafe.
            guard blue.count >= 2, red.count >= 2, let first = blue.first else { return nil }
            let orderLeft = first.x < 0.5
            guard blue.allSatisfy({ ($0.x < 0.5) == orderLeft }),
                  red.allSatisfy({ ($0.x < 0.5) != orderLeft }) else { return nil }

            var centers = [Double]()
            for y in anchors.values.map(\.y).sorted(by: >) {
                if let last = centers.last, last - y < 0.014 {
                    centers[centers.count - 1] = (last + y) / 2
                } else { centers.append(y) }
            }
            let top: Double, pitch: Double
            if centers.count == 5 {
                // Both columns together resolve all five rows, even when the
                // player has dragged one or more scoreboard rows.
                top = centers[0]
                pitch = (top - centers[4]) / 4
            } else {
                // Missing an entire horizontal band. Estimate its location
                // only if the observed anchors agree with the roster order.
                let indexed = [roster.order, roster.chaos].flatMap { team in
                    team.enumerated().compactMap { offset, key in
                        anchors[key].map { (Double(offset), $0.y) }
                    }
                }
                guard centers.count >= 3, centers.count < 5,
                      let first = indexed.min(by: { $0.0 < $1.0 }),
                      let last = indexed.max(by: { $0.0 < $1.0 }), last.0 - first.0 >= 2 else { return nil }
                pitch = (first.1 - last.1) / (last.0 - first.0)
                top = first.1 + first.0 * pitch
                guard indexed.allSatisfy({ abs(top - $0.0 * pitch - $0.1) < 0.12 * pitch }) else { return nil }
            }
            guard (0.045...0.12).contains(pitch), top <= 0.84, top - 4 * pitch >= 0.18 else { return nil }
            rowPitch = h * pitch
            for (team, left) in [(roster.order, orderLeft), (roster.chaos, !orderLeft)] {
                var positioned = [Int: String]()
                for key in team {
                    guard let label = anchors[key] else { continue }
                    let row = Int(((top - label.y) / pitch).rounded())
                    guard (0..<5).contains(row), abs(top - Double(row) * pitch - label.y) < 0.14 * pitch,
                          positioned[row] == nil else { return nil }
                    positioned[row] = key
                }
                // One missing player can be identified by elimination. With
                // multiple unknowns even a plausible order could be wrong.
                if centers.count == 5, positioned.count == 4, let slot = (0..<5).first(where: { positioned[$0] == nil }),
                   let key = team.first(where: { !positioned.values.contains($0) }) {
                    positioned[slot] = key
                }
                // Name and KDA anchors locate rows, not the icon strip.
                let minX = left ? x(0.12) : x(0.505)
                let maxX = left ? x(0.495) : x(0.88)
                for (i, key) in positioned {
                    let center = top - Double(i) * pitch
                    rows[key] = CGRect(x: minX * w, y: (1 - center - pitch / 2) * h,
                                       width: (maxX - minX) * w, height: h * pitch).integral
                }
            }
        }
    }

    /// Infer cell centers from bright glyph islands on the dark strip. This
    /// allows different HUD scales and horizontal offsets in each column.
    private static func hits(in plane: GlyphPlane, nameX: Double?, templates: [Template], diagnostics: inout Diagnostics) -> [Hit] {
        var hits = [Hit]()
        let islands = plane.islands()
        diagnostics.candidateIslands += islands.count
        for ink in islands {
            guard !Task.isCancelled, let sample = plane.sample(ink, size: 10) else { continue }
            var proposals = [(score: Float, index: Int, rect: CGRect)]()
            let rowHeight = Double(plane.height)
            for (index, template) in templates.enumerated() {
                guard let shape = template.silhouette else { continue }
                let scaleX = ink.width / shape.bounds.width, scaleY = ink.height / shape.bounds.height
                let scale = (scaleX + scaleY) / 2
                let side = scale * 24
                guard (0.75...1.33).contains(scaleX / scaleY),
                      (0.18...0.56).contains(side / rowHeight) else { continue }
                let score = vDSP.dot(shape.thumbnail, sample)
                guard score >= 0.58 else { continue }
                let rect = CGRect(x: ink.midX - shape.bounds.midX * scale,
                                  y: ink.midY - shape.bounds.midY * scale, width: side, height: side)
                proposals.append((score, index, rect))
            }
            guard !proposals.isEmpty else { continue }
            var winningCrop = [Float]()
            var highest: Float = -1
            // Search offsets only for the best coarse shapes. Then run a
            // full-catalog ambiguity check at the winning crop.
            for (_, index, rect) in proposals.sorted(by: { $0.score > $1.score }).prefix(4) {
                let step = max(0.5, rect.width * 0.04)
                for multiplier in [0.91, 1.0, 1.09] {
                    let inset = rect.width * (1 - multiplier) / 2
                    let cell = rect.insetBy(dx: inset, dy: inset)
                    for dx in [-step, 0, step] {
                        for dy in [-step, 0, step] {
                            guard let values = plane.sample(cell.offsetBy(dx: dx, dy: dy), size: 24) else { continue }
                            let score = vDSP.dot(values, templates[index].values)
                            if score > highest {
                                highest = score
                                winningCrop = values
                            }
                        }
                    }
                }
            }
            guard !winningCrop.isEmpty else { continue }
            // Compare rivals at the SAME alignment. Maximizing each rival
            // over its own offsets can compare two different bits of UI.
            let scores = templates.map { vDSP.dot(winningCrop, $0.values) }
            guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { continue }
            let group = templates[best].ids
            let runner = scores.indices.filter { $0 != best && templates[$0].ids != group }
                .max { scores[$0] < scores[$1] }
            let top = Double(scores[best])
            let second = runner.map { Double(scores[$0]) } ?? 0
            let margin = top - second
            if top > diagnostics.bestScore {
                diagnostics.bestScore = top
                diagnostics.secondScore = second
                diagnostics.topGroupSize = group.count
            }
            guard top >= 0.88 else { diagnostics.rejectedScore += 1; continue }
            guard group.count == 1, let id = group.first, id > 0 else {
                diagnostics.rejectedSharedArt += 1
                continue
            }
            // Similar art can have a small margin even on an exact crop.
            // Require a nameplate, a strong absolute fit and at least half
            // the separation of pristine templates. Ties remain unknown.
            if margin < 0.06 {
                guard let runner, let nameX, abs(ink.midX - nameX) <= 1.25 * rowHeight,
                      top >= 0.94, margin >= (top >= 0.96 ? 0.025 : 0.035),
                      margin >= 0.5 * (1 - Double(vDSP.dot(templates[best].values, templates[runner].values))) else {
                    diagnostics.rejectedMargin += 1
                    continue
                }
            }
            hits.append(Hit(id: id, x: ink.midX / Double(plane.width), y: ink.midY / rowHeight))
        }
        // Reject every copy of a repeated identity, without throwing away
        // an unrelated, unambiguous glyph elsewhere on the row.
        let counts = Dictionary(grouping: hits, by: \.id)
        let unique = hits.filter { counts[$0.id]?.count == 1 }
        diagnostics.rejectedDuplicate += hits.count - unique.count
        guard unique.count <= 5 else { diagnostics.rejectedOverflow += unique.count; return [] }
        return unique.sorted { $0.x < $1.x }
    }
}

/// A row-sized luminance buffer with the same top-left orientation as the
/// template bitmap. Subpixel probes reuse it instead of redrawing the frame.
private struct GlyphPlane {
    let width, height: Int
    let pixels: [Float]

    init(width: Int, height: Int, pixels: [Float]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    init?(image: CGImage, region: CGRect) {
        guard let crop = image.cropping(to: region) else { return nil }
        let w = crop.width, h = crop.height
        guard w > 0, h >= 22, w < 8192, h < 1024 else { return nil }
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = rgba.withUnsafeMutableBytes { bytes in
            guard let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // A tinted monochrome glyph on dark UI scales its alpha by
        // the brightest channel. Mean centering removes the background.
        let values = stride(from: 0, to: rgba.count, by: 4).map {
            Float(max(rgba[$0], rgba[$0 + 1], rgba[$0 + 2])) / 255
        }
        self.init(width: w, height: h, pixels: values)
    }

    func islands() -> [CGRect] {
        var count = 0
        var lit = pixels.map { value in
            if value > 0.39 { count += 1; return true }
            return false
        }
        guard count >= 8, count < pixels.count / 2 else { return [] }
        let radius = min(3, max(1, height / 28))
        var regions = [CGRect]()
        for start in lit.indices where lit[start] {
            var stack = [start]
            lit[start] = false
            var left = width, right = 0, top = height, bottom = 0, count = 0
            while let i = stack.popLast() {
                let x = i % width, y = i / width
                count += 1
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                for row in max(0, y - radius)...min(height - 1, y + radius) {
                    for column in max(0, x - radius)...min(width - 1, x + radius) {
                        let index = row * width + column
                        if lit[index] {
                            lit[index] = false
                            stack.append(index)
                        }
                    }
                }
            }
            let w = right - left + 1, h = bottom - top + 1
            let fraction = Double(count) / Double(w * h)
            guard min(w, h) >= max(5, height / 10), max(w, h) <= height / 2,
                  (0.10...0.91).contains(fraction), left > 0, top > 0,
                  right < width - 1, bottom < height - 1 else { continue }
            // Text above the icon strip must not exhaust the per-row budget.
            let rect = CGRect(x: left, y: top, width: w, height: h)
            // KDA-only anchors may be slightly lower than a name anchor.
            guard (0.42...0.90).contains(rect.midY / Double(height)) else { continue }
            regions.append(rect)
            if regions.count > 32 { return [] }
        }
        return regions
    }

    func sample(_ rect: CGRect, size: Int) -> [Float]? {
        guard rect.minX >= 0, rect.maxX <= Double(width), rect.minY >= 0, rect.maxY <= Double(height) else { return nil }
        var values = [Float]()
        values.reserveCapacity(size * size)
        let stepX = rect.width / Double(size), stepY = rect.height / Double(size)
        for row in 0..<size {
            let y = max(0, rect.minY + (Double(row) + 0.5) * stepY - 0.5)
            let a = Int(y) * width, b = min(height - 1, Int(y) + 1) * width
            let dy = Float(y - floor(y))
            for column in 0..<size {
                let x = max(0, rect.minX + (Double(column) + 0.5) * stepX - 0.5)
                let l = Int(x), r = min(width - 1, l + 1)
                let dx = Float(x - floor(x))
                let top = pixels[a + l] * (1 - dx) + pixels[a + r] * dx
                let bottom = pixels[b + l] * (1 - dx) + pixels[b + r] * dx
                values.append(top * (1 - dy) + bottom * dy)
            }
        }
        let centered = vDSP.add(-vDSP.mean(values), values)
        let length = sqrt(vDSP.dot(centered, centered))
        guard length > 0.01 else { return nil }
        return vDSP.divide(centered, length)
    }
}
