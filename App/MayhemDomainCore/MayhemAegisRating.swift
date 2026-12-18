import Foundation
import MayhemLiveCore

/// Unified, champion-and-match-aware Aegis Rating (0–99 score + S+/S/A/B/C/D tier).
/// Fuses champion-specific ARAM Mayhem empirical-Bayes match deltas, reliable
/// champion tiers, and live local engine context (held synergies, owned core items,
/// verified mechanics, and blocked triggers) into one consistent signal.
public struct MayhemAegisRating: Equatable, Sendable {
    public enum Confidence: String, Equatable, Sendable {
        case high      // Both champion-specific statistical sources agree/contribute
        case medium    // One champion-specific statistical source or strong verified mechanic
        case low       // Overall-only fallback or conflicting champion sources
    }

    public let score: Int
    public let tier: String
    public let confidence: Confidence
    public let hasMixedSignals: Bool
    public let liveBonus: Int
    public internal(set) var bonusTag: String?
    public let summary: String
    var scoreCeiling: Int = 99
    public internal(set) var crossTier: MayhemMixedTier.Adjustment? = nil
    public var crossTierLabel: String? { crossTier?.label }

    /// A score-only presentation for the offline preview, without live evidence.
    public static func preview(score: Int) -> Self {
        Self(score: score, tier: tier(for: score), confidence: .medium,
             hasMixedSignals: false, liveBonus: 0, bonusTag: nil, summary: "")
    }

    public static func tier(for score: Int) -> String {
        switch score {
        case 95...: return "OP"
        case 90..<95: return "S+"
        case 85..<90: return "S"
        case 80..<85: return "S-"
        case 76..<80: return "A+"
        case 72..<76: return "A"
        case 68..<72: return "A-"
        case 63..<68: return "B+"
        case 58..<63: return "B"
        case 53..<58: return "B-"
        case 48..<53: return "C+"
        case 43..<48: return "C"
        case 38..<43: return "C-"
        default: return "D"
        }
    }

    static func scoreForPairingGrade(_ grade: String) -> Double? {
        switch grade.uppercased() {
        case "OP": return 93.0
        case "S": return 84.0
        case "A": return 74.0
        case "B": return 61.0
        case "C": return 47.0
        case "D": return 33.0
        case "F": return 22.0
        default: return nil
        }
    }

    static func scoreForMayhemGrade(_ grade: String) -> Double? {
        switch grade.uppercased() {
        case "OP": return 93.0
        case "S": return 84.0
        case "A": return 74.0
        case "B": return 60.0
        case "C": return 46.0
        case "D": return 32.0
        default: return nil
        }
    }

    public struct SynergySignal: Equatable, Sendable {
        init(delta: Int, badgeTag: String?, pillText: String?, positivePartner: String? = nil,
                    isAntiSynergy: Bool, summary: String?, partnerIDs: Set<Int> = []) {
            self.delta = delta
            self.badgeTag = badgeTag
            self.pillText = pillText
            self.positivePartner = positivePartner
            self.isAntiSynergy = isAntiSynergy
            self.summary = summary
            self.partnerIDs = partnerIDs
        }

        public let delta: Int
        public let badgeTag: String?
        public let pillText: String?
        public internal(set) var positivePartner: String? = nil
        public let isAntiSynergy: Bool
        public let summary: String?
        public internal(set) var partnerIDs: Set<Int> = []
    }

    public enum DeltaKind: Sendable { case raw, posterior }

    public struct Input: Sendable {
        public init(advice: MayhemAugmentAdvice? = nil, pairingChampionGrade: String? = nil, pairingChampionPicks: Int? = nil,
                    pairingChampionWinRate: Double? = nil, championBaselineWinRate: Double? = nil,
                    isOffRoleSupportFallback: Bool = false, pairingOverallGrade: String? = nil,
                    mayhemChampionDelta: (games: Int, delta: Double)? = nil, deltaKind: DeltaKind = .raw,
                    mayhemChampionGrade: String? = nil, mayhemOverallGrade: String? = nil, heldSynergyPartner: String? = nil,
                    synergySignal: SynergySignal? = nil, ownedCuratedItemCount: Int = 0,
                    compFit: MayhemCompAugmentFit = .neutral, slotTiming: MayhemMetaPriors.SlotTimingSignal? = nil,
                    championName: String? = nil) {
            self.advice = advice
            self.pairingChampionGrade = pairingChampionGrade
            self.pairingChampionPicks = pairingChampionPicks
            self.pairingChampionWinRate = pairingChampionWinRate
            self.championBaselineWinRate = championBaselineWinRate
            self.isOffRoleSupportFallback = isOffRoleSupportFallback
            self.pairingOverallGrade = pairingOverallGrade
            self.mayhemChampionDelta = mayhemChampionDelta
            self.deltaKind = deltaKind
            self.mayhemChampionGrade = mayhemChampionGrade
            self.mayhemOverallGrade = mayhemOverallGrade
            self.heldSynergyPartner = heldSynergyPartner
            self.synergySignal = synergySignal
            self.ownedCuratedItemCount = ownedCuratedItemCount
            self.compFit = compFit
            self.slotTiming = slotTiming
            self.championName = championName
        }

        var advice: MayhemAugmentAdvice?
        var pairingChampionGrade: String?
        var pairingChampionPicks: Int?
        var pairingChampionWinRate: Double? = nil
        var championBaselineWinRate: Double? = nil
        var isOffRoleSupportFallback: Bool = false
        var pairingOverallGrade: String?
        var mayhemChampionDelta: (games: Int, delta: Double)?
        var deltaKind: DeltaKind = .raw
        var mayhemChampionGrade: String?
        var mayhemOverallGrade: String?
        var heldSynergyPartner: String?
        var synergySignal: SynergySignal? = nil
        var ownedCuratedItemCount: Int = 0
        var compFit: MayhemCompAugmentFit = .neutral
        var slotTiming: MayhemMetaPriors.SlotTimingSignal? = nil
        var championName: String?
    }

    static func posteriorDelta(raw: Double, games: Int) -> Double {
        guard games > 0, raw.isFinite else { return 0 }
        return raw * Double(games) / (Double(games) + 100)
    }

    static func baseline(delta: Double) -> Double {
        // Leave headroom above six points of lift for exceptional samples.
        let linear = 60 + delta * 6
        return max(18, linear > 95 ? 99 - 4 * exp(-(linear - 95) / 4) : linear)
    }

    /// Evaluates one offered augment into a single calibrated Aegis Rating.
    /// Returns `nil` when no statistical or verified local basis exists (never fabricates a score).
    /// The same confidence ceiling applies to a visible card and a hypothetical
    /// draw. Zero represents missing sample counts, distinct from a tiny sample.
    static func sampleCeiling(games: Int, offRoleSupport: Bool = false) -> Int {
        if games < 100 {
            if offRoleSupport { return 56 }
            return (1..<50).contains(games) ? 71 : 79
        }
        return games < 200 ? 84 : 99
    }

    public static func equipmentCredit(count: Int, itemFit: Int) -> Int {
        if count >= 2 || itemFit >= 6 { return 5 }
        return count > 0 || itemFit > 0 ? 3 : 0
    }

    public static func evaluate(_ input: Input) -> Self? {
        if let advice = input.advice, advice.triggerBlocked == true {
            return Self(
                score: 16,
                tier: "D",
                confidence: .high,
                hasMixedSignals: false,
                liveBonus: -40,
                bonusTag: "BLOCKED",
                summary: "Trigger blocked on your current champion/kit."
            )
        }

        // Empirical rows and local estimates already include a 100-game
        // champion prior. Raw inputs receive it here, exactly once.
        let empirical: (score: Double, games: Int)? = {
            if let sample = input.mayhemChampionDelta {
                guard sample.games >= 20, sample.delta.isFinite, abs(sample.delta) <= 100 else { return nil }
                let delta = input.deltaKind == .posterior ? sample.delta :
                    posteriorDelta(raw: sample.delta, games: sample.games)
                return (baseline(delta: delta), sample.games)
            }
            guard let grade = input.mayhemChampionGrade, let score = scoreForMayhemGrade(grade) else { return nil }
            return (score, 0)
        }()
        let tierEvidence: (score: Double, games: Int)? = {
            guard let grade = input.pairingChampionGrade, let letter = scoreForPairingGrade(grade) else { return nil }
            guard let count = input.pairingChampionPicks else { return (letter, 0) }
            guard count >= 25 else { return nil }
            let weight = Double(count) / (Double(count) + 150)
            let gradeScore = 60 + (letter - 60) * weight
            guard let winRate = input.pairingChampionWinRate, let champion = input.championBaselineWinRate,
                  (0...100).contains(winRate), (0...100).contains(champion) else { return (gradeScore, count) }
            // Both measurements describe the same picks. Calibrate the
            // grade with the observed rate without counting a second sample.
            let rateScore = baseline(delta: (winRate - champion) * weight)
            return (rateScore * 0.65 + gradeScore * 0.35, count)
        }()

        let largest = max(empirical?.games ?? 0, tierEvidence?.games ?? 0)
        let manualGrade = empirical?.games == 0 && input.mayhemChampionDelta == nil
        var scoreCeiling = 99.0
        var baseScore: Double?
        var confidence: Confidence = .low
        var hasMixedSignals = false
        var parts: [String] = []

        switch (empirical, tierEvidence) {
        case let (m?, y?):
            // No assumption of independent cohorts. Sample size determines
            // influence, but overlapping reports never unlock a sample cap.
            let mw = Double(max(25, m.games))
            let yw = Double(max(25, y.games))
            baseScore = (m.score * mw + y.score * yw) / (mw + yw)
            hasMixedSignals = abs(m.score - y.score) >= 24
            if !hasMixedSignals && largest >= 100 {
                confidence = min(m.games, y.games) >= 100 ? .high : .medium
            }
            parts.append("Champion match model")
            if hasMixedSignals { parts.append("Mixed signals") }

        case let (sample?, nil), let (nil, sample?):
            baseScore = sample.score
            confidence = sample.games >= 100 || manualGrade ? .medium : .low
            parts.append("Champion match model")

        case (nil, nil):
            let overallY = input.pairingOverallGrade.flatMap(scoreForPairingGrade)
            let overallM = input.mayhemOverallGrade.flatMap(scoreForMayhemGrade)
            let rawOverall: Double? = switch (overallM, overallY) {
            case let (m?, y?): (m + y) * 0.5
            case let (m?, nil): m
            case let (nil, y?): y
            case (nil, nil): nil
            }
            if let rawOverall {
                baseScore = 60 + (rawOverall - 60) * 0.50
                parts.append("General meta baseline")
            }
        }

        if !manualGrade {
            scoreCeiling = Double(sampleCeiling(games: largest, offRoleSupport: input.isOffRoleSupportFallback))
            if largest < 100, empirical != nil || tierEvidence != nil { parts.append("Limited sample") }
        }

        let trap = input.compFit.badgeTag == "CHAMP TRAP"
        let clash = input.synergySignal?.isAntiSynergy == true
        if trap { scoreCeiling = min(scoreCeiling, 67) }
        if clash { scoreCeiling = min(scoreCeiling, 79) }

        // 2. Live contextual engine adjustments (what static tier lists cannot see)
        var liveBonus = 0
        var bonusTag: String?

        if !trap, let synergy = input.synergySignal, synergy.delta != 0 {
            liveBonus += synergy.delta
            if let tag = synergy.badgeTag { bonusTag = tag }
            if let text = synergy.summary, !text.isEmpty { parts.append(text) }
        } else if !trap, let partner = input.heldSynergyPartner, !partner.isEmpty {
            liveBonus += 5
            bonusTag = "COMBO"
            parts.append("Pairs with \(partner)")
        }

        if input.compFit.delta != 0 {
            // Sparse champion samples cannot turn a matchup nudge into
            // high confidence. Keep penalties and the existing tier caps.
            let limited = !manualGrade && (1..<100).contains(largest)
            let delta = limited ? min(2, input.compFit.delta) : input.compFit.delta
            // A matchup preference cannot demote an independently OP card.
            // Genuine champion conflicts and disabled triggers still win.
            if let baseScore, baseScore >= 95, scoreCeiling >= 95, delta < 0,
               !trap, !clash, input.compFit.badgeTag != "KIT RISK" {
                liveBonus += max(delta, -Int(baseScore - 95))
            } else {
                liveBonus += delta
            }
            if bonusTag == nil, let compTag = input.compFit.badgeTag {
                bonusTag = compTag
            }
            parts += input.compFit.reasons
        }

        if let timing = input.slotTiming {
            bonusTag = bonusTag ?? timing.badgeTag
            if abs(timing.scoreDelta) >= 2 { parts.append(timing.summary) }
        }

        // The local score already includes explicit equipment matches. Count
        // them once, independently from kit fit, when adjusting a statistical base.
        let itemFit = input.advice?.ownedItemFitScore ?? 0
        let hasPair = input.synergySignal != nil || input.heldSynergyPartner?.isEmpty == false
        let heldOverlap = hasPair ? (input.advice?.heldFitScore ?? 0) : 0
        let compOverlap = input.compFit.delta != 0 ? (input.advice?.compositionFitScore ?? 0) : 0
        let uniqueLocal = (input.advice?.score ?? 0) - heldOverlap - compOverlap - (input.advice?.intentFitScore ?? 0)
        let equipmentCredit = Self.equipmentCredit(count: input.ownedCuratedItemCount, itemFit: itemFit)
        if equipmentCredit > 0 {
            if baseScore != nil { liveBonus += equipmentCredit }
            if bonusTag == nil { bonusTag = "ITEM SYNERGY" }
            parts.append("Matches owned core item")
        }

        if baseScore != nil, let advice = input.advice, advice.isLocallyAssessed {
            let fit = uniqueLocal - itemFit
            let isStrongVerified = advice.confidence == "Moderate" || fit >= 6
            if isStrongVerified {
                let mechBoost: Int
                if fit >= 10 { mechBoost = 7 }
                else if fit >= 6 { mechBoost = 4 }
                else if fit >= 3 { mechBoost = 2 }
                else if fit < 0 { mechBoost = -8 }
                else { mechBoost = 0 }
                liveBonus += mechBoost
                if mechBoost >= 4 && bonusTag == nil { bonusTag = "KIT FIT" }
                if mechBoost > 0 {
                    parts.append("Strong kit & build fit")
                } else if mechBoost < 0 {
                    parts.append("Build mismatch")
                }
            } else if fit > 0 {
                // Weak text-inferred tag matches add at most +1 so they never override champion stats.
                liveBonus += 1
            } else if fit < 0 {
                liveBonus -= 6
                parts.append("Build mismatch")
            }
        }

        liveBonus += input.slotTiming?.scoreDelta ?? 0
        liveBonus = max(-25, min(18, liveBonus))
        if trap { liveBonus = min(liveBonus, input.compFit.delta) }
        if clash { liveBonus = min(liveBonus, input.synergySignal?.delta ?? 0) }

        // If no statistical baseline exists, only rate cards that have a strong verified local assessment.
        if baseScore == nil {
            guard let advice = input.advice, advice.isLocallyAssessed,
                  advice.confidence == "Moderate" || uniqueLocal >= 6 else {
                return nil
            }
            baseScore = max(35.0, min(84.0, 56.0 + Double(uniqueLocal) * 2.2))
            confidence = .medium
            parts.append("Local mechanics")
        }

        // Apply the preference exactly once, after evidence qualification.
        // Preserve an exceptional off-plan score and all existing hard caps.
        if let fit = input.advice?.intentFitScore, !trap, !clash {
            let before = min(scoreCeiling, (baseScore ?? 60) + Double(liveBonus)).rounded()
            if fit > 0 {
                let sparse = !manualGrade && largest < 100
                let incremental = max(0, fit - equipmentCredit)
                liveBonus = min(18, liveBonus + (sparse ? min(2, incremental) : incremental))
                bonusTag = "ON PLAN"
                parts.append("Fits your plan")
            } else if before >= 90 {
                bonusTag = "PIVOT"
            } else {
                liveBonus = max(-25, liveBonus + fit)
            }
        }
        let finalScore = Int(max(0, min(scoreCeiling, (baseScore ?? 60) + Double(liveBonus))).rounded())
        let tier = Self.tier(for: finalScore)
        let champPrefix = input.championName.map { " on \($0)" } ?? ""
        let detailText = parts.isEmpty
            ? "Aegis \(tier) tier\(champPrefix)."
            : "Aegis \(tier) tier\(champPrefix) · " + parts.joined(separator: " · ") + "."

        return Self(
            score: finalScore,
            tier: tier,
            confidence: confidence,
            hasMixedSignals: hasMixedSignals,
            liveBonus: liveBonus,
            bonusTag: bonusTag,
            summary: detailText,
            scoreCeiling: Int(scoreCeiling)
        )
    }

    /// Evaluate clear alternatives after the mixed-tier calibration. Only
    /// compare usable cards. A partial read must never manufacture a winner.
    public static func markPivots(_ ratings: inout [Int: Self], advice: [MayhemAugmentAdvice]) {
        let aligned = advice.filter { ($0.intentFitScore ?? 0) > 0 }
        let best = aligned.compactMap { ratings[$0.id]?.score }.max()
        let complete = aligned.allSatisfy { ratings[$0.id] != nil }
        for card in advice {
            guard let fit = card.intentFitScore, fit <= 0, let rating = ratings[card.id],
                  !["BLOCKED", "CHAMP TRAP", "ANTI-SYNERGY", "ORDER BUG"].contains(rating.bonusTag ?? "") else { continue }
            if rating.score >= 90 || (complete && best.map { rating.score >= max(53, $0 + 3) } == true) {
                ratings[card.id]?.bonusTag = "PIVOT"
            }
        }
    }

    /// True when all offered cards are genuinely weak (C+ or below, < 53) so players see an honest reroll cue.
    public static func shouldConsiderReroll(offeredIDs: [Int], ratings: [Int: Self]) -> Bool {
        guard (3...4).contains(offeredIDs.count) else { return false }
        let values = offeredIDs.compactMap { ratings[$0] }
        guard values.count == offeredIDs.count else { return false }
        return values.allSatisfy { $0.score < 53 }
    }
}

/// A bounded decision prior, in rating points. Offsets are relative to the
/// lowest rarity present, so a homogeneous hand retains the original scale.
/// A one-grade edge for Prismatic fades from A to S+ to protect exceptional
/// lower-tier synergies. These offsets are heuristics, never win percentages.
public enum MayhemMixedTier {
    public struct Adjustment: Equatable, Sendable {
        public let rarity: String
        public let points: Int
        public let originalSummary: String
        public var label: String { "\(rarity) +\(points)" }
    }

    static func premiums(offered: [Int], rarities: [Int: String]) -> [String: Int] {
        let offsets = ["Silver": 0, "Gold": 2, "Prismatic": 8]
        guard (3...4).contains(offered.count), Set(offered).count == offered.count,
              offered.allSatisfy({ rarities[$0].flatMap { offsets[$0] } != nil }) else { return [:] }
        let present = Set(offered.compactMap { rarities[$0] })
        guard present.count > 1, let floor = present.compactMap({ offsets[$0] }).min() else { return [:] }
        return offsets.filter { present.contains($0.key) }.mapValues { $0 - floor }
    }

    static func points(for score: Double, premium: Int) -> Int {
        Int((Double(premium) * min(1, max(0, (90 - score) / 18))).rounded())
    }

    public static func calibrate(_ ratings: [Int: MayhemAegisRating], offered: [Int], rarities: [Int: String])
        -> [Int: MayhemAegisRating] {
        let premiums = self.premiums(offered: offered, rarities: rarities)
        let complete = offered.allSatisfy { ratings[$0] != nil }
        var result = ratings
        for (id, rating) in ratings {
            guard rating.crossTier != nil || (complete && !premiums.isEmpty) else { continue }
            let base = rating.score - (rating.crossTier?.points ?? 0)
            let summary = rating.crossTier?.originalSummary ?? rating.summary
            let rarity = rarities[id] ?? ""
            let eligible = complete && offered.contains(id) && !["BLOCKED", "CHAMP TRAP", "ANTI-SYNERGY", "ORDER BUG"].contains(rating.bonusTag ?? "")
            let bonus = eligible ? points(for: Double(base), premium: premiums[rarity] ?? 0) : 0
            let applied = max(0, min(bonus, rating.scoreCeiling - base))
            let adjustment = applied > 0 ? Adjustment(rarity: rarity, points: applied, originalSummary: summary) : nil
            let tier = MayhemAegisRating.tier(for: base + applied)
            let detail = adjustment.map { "Mixed offer · \($0.label) → \(tier) · \(base + applied). Within tier · " } ?? ""
            result[id] = .init(score: base + applied, tier: tier, confidence: rating.confidence,
                               hasMixedSignals: rating.hasMixedSignals, liveBonus: rating.liveBonus,
                               bonusTag: rating.bonusTag, summary: detail + summary,
                               scoreCeiling: rating.scoreCeiling, crossTier: adjustment)
        }
        return result
    }
}
