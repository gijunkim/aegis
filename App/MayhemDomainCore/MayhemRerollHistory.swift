import Foundation
import MayhemLiveCore

/// The client exposes the cards, not a reroll balance. Track replacements by
/// position across complete reads. Reopening the same offer retains its history.
public struct MayhemRerollHistory {
    public private(set) var lastRow: [Int] = []
    public private(set) var seen: Set<Int> = []
    public private(set) var replaced: Set<Int> = []

    public init() {}

    /// A review can begin mid-offer. Only restore spent lanes attached to
    /// the same complete row and never infer that a missing observation was spent.
    public init(row: [Int], spent: [Int], seenEarlier: [Int]) {
        self.init()
        observe(row)
        guard !lastRow.isEmpty else { return }
        replaced = Set(spent.filter { row.indices.contains($0) })
        seen.formUnion(seenEarlier.filter { $0 > 0 })
    }

    public mutating func observe(_ row: [Int]) {
        guard row != lastRow, (3...4).contains(row.count), Set(row).count == row.count else { return }
        if row.count != lastRow.count || Set(row).isDisjoint(with: lastRow) {
            self = Self()
        } else {
            for lane in row.indices where row[lane] != lastRow[lane] { replaced.insert(lane) }
        }
        lastRow = row
        seen.formUnion(row)
    }

    public struct Lane: Equatable {
        public let id: Int
        public let poolSize: Int
        public let limitedCount: Int
        public let supportedGain: Double?
        public let gain: Double?
        public let reason: String
    }

    public struct Decision: Equatable {
        public init(target: Int? = nil, fallback: Int? = nil, lanes: [Lane] = [], spent: [Int] = [], reason: String) {
            self.target = target
            self.fallback = fallback
            self.lanes = lanes
            self.spent = spent
            self.reason = reason
        }

        public internal(set) var target: Int?
        public internal(set) var fallback: Int?
        public internal(set) var lanes: [Lane] = []
        public internal(set) var spent: [Int] = []
        public internal(set) var reason: String
        public var gain: Double? { lanes.first { $0.id == target }?.gain }
        public var headline: String? {
            guard target != nil else { return nil }
            guard let gain, gain >= 0.5 else { return "REROLL" }
            return "REROLL +\(Int(gain.rounded())) EV"
        }

        public func cue(for id: Int) -> String? {
            guard let target else { return nil }
            if id == target { return headline }
            return id == fallback ? "KEEP" : nil
        }
    }

    func target(in row: [Int], ratings: [Int: MayhemAegisRating],
                rarities: [Int: String], pool: [String: [Double]]) -> Int? {
        decision(in: row, ratings: ratings, rarities: rarities, pool: pool).target
    }

    public struct Draw {
        public init(score: Double, ceiling: Int = 99, limited: Bool = false) {
            self.score = score
            self.ceiling = ceiling
            self.limited = limited
        }

        public let score: Double
        var ceiling = 99
        var limited = false

        func points(premium: Int) -> Double {
            // A blocked outcome has no value, even in a Prismatic lane.
            guard score > 0 else { return 0 }
            return min(Double(ceiling), score + Double(MayhemMixedTier.points(for: score, premium: premium)))
        }
    }

    public func decision(in row: [Int], ratings: [Int: MayhemAegisRating], rarities: [Int: String],
                  pool: [String: [Double]], unsafe: Set<Int> = [], limited: [String: [Double]] = [:]) -> Decision {
        var draws = pool.mapValues { $0.map { Draw(score: $0) } }
        for (tier, scores) in limited {
            draws[tier, default: []].append(contentsOf: scores.map { Draw(score: $0, limited: true) })
        }
        return decision(in: row, ratings: ratings, rarities: rarities, draws: draws, unsafe: unsafe)
    }

    /// Preserve an actual playable fallback. EV is expected improvement over
    /// that card, in rating points. For an ordinary hand the action must
    /// still pay off if every low-sample draw yields zero improvement.
    public func decision(in row: [Int], ratings: [Int: MayhemAegisRating], rarities: [Int: String],
                  draws: [String: [Draw]], unsafe: Set<Int> = []) -> Decision {
        var result = Decision(spent: row == lastRow ? replaced.sorted() : [], reason: "unrated")
        guard (3...4).contains(row.count), Set(row).count == row.count,
              row.allSatisfy({ ratings[$0] != nil }) else { return result }
        let ranks = ["Silver": 0, "Gold": 1, "Prismatic": 2]
        let levels = row.compactMap { rarities[$0].flatMap { ranks[$0] } }
        guard rarities.isEmpty || levels.count == row.count else {
            result.reason = "incomplete_rarity"
            return result
        }
        let ratings = MayhemMixedTier.calibrate(ratings, offered: row, rarities: rarities)
        let premiums = MayhemMixedTier.premiums(offered: row, rarities: rarities)
        // Spend a tied lower rarity / unused lane first. The kept card can
        // never also be the marked reroll, even when all three scores tie.
        let safe = row.indices.filter { lane in
            let id = row[lane]
            return !unsafe.contains(id) && !["BLOCKED", "CHAMP TRAP", "ORDER BUG", "ANTI-SYNERGY"].contains(ratings[id]?.bonusTag ?? "")
        }
        guard let keep = safe.max(by: { a, b in
            let left = (ratings[row[a]]!.score, levels.isEmpty ? 0 : levels[a], result.spent.contains(a) ? 1 : 0, a)
            let right = (ratings[row[b]]!.score, levels.isEmpty ? 0 : levels[b], result.spent.contains(b) ? 1 : 0, b)
            return left < right
        }) else { result.reason = "no_safe_fallback"; return result }
        let best = ratings[row[keep]]!.score
        result.fallback = row[keep]
        let highest = levels.max()
        var winner: (id: Int, gain: Double, score: Int)?
        for (lane, id) in row.enumerated() {
            let rating = ratings[id]!
            // Replacement draws stay in this lane's rarity. Compare both
            // sides at the same scale even if this card itself is blocked.
            let premium = rarities[id].flatMap { premiums[$0] } ?? 0
            var strong = 0, thin = 0
            var supportedSum = 0.0, limitedSum = 0.0
            for draw in rarities[id].flatMap({ draws[$0] }) ?? [] where (0...99).contains(draw.score) {
                let upside = max(0, draw.points(premium: premium) - Double(best))
                if draw.limited { thin += 1; limitedSum += upside }
                else { strong += 1; supportedSum += upside }
            }
            let total = Double(strong + thin)
            let supported = strong < 15 ? nil : supportedSum / total
            let gain = supported.map { $0 + limitedSum / total }
            let reason: String
            if lane == keep { reason = "fallback" }
            else if result.spent.contains(lane) { reason = "spent" }
            else if best >= 63 { reason = "strong_hand" }
            else if safe.contains(lane) && rating.hasMixedSignals { reason = "mixed_signals" }
            else if safe.contains(lane), let highest, levels[lane] == highest, levels.filter({ $0 == highest }).count == 1 {
                reason = "unique_high"
            } else if gain == 0 {
                reason = "no_upside"
            } else if best >= 53 && ((safe.contains(lane) && rating.score >= 53) || (supported ?? 0) < 4) {
                reason = gain == nil ? "sparse_pool" : "low_upside"
            } else {
                reason = best < 53 ? "weak_hand" : "positive_ev"
                if winner == nil || (gain ?? 0) > winner!.gain ||
                   ((gain ?? 0) == winner!.gain && rating.score < winner!.score) {
                    winner = (id, gain ?? 0, rating.score)
                }
            }
            result.lanes.append(.init(id: id, poolSize: strong, limitedCount: thin, supportedGain: supported, gain: gain, reason: reason))
        }
        result.target = winner?.id
        result.reason = result.lanes.first { $0.id == winner?.id }?.reason ?? (best >= 63 ? "strong_hand" : "hold")
        return result
    }
}

extension MayhemOfferContext {
    public func drawPool(excluding excluded: Set<Int>, intent: MayhemBuildIntent, slot: Int,
                         priors: MayhemMetaPriors, guide: MayhemPairingGuide?)
        -> [String: [MayhemRerollHistory.Draw]] {
        guard let sample = context else { return [:] }
        let key = sample.championKey
        var pool: [String: [MayhemRerollHistory.Draw]] = [:]
        let drainsAP = MayhemStatConversion.active(in: sample, catalog: catalog)?.direction == .apToBonusAD
        for (id, card) in catalog.augments where !excluded.contains(id) {
            let row = guide?.rows[id]
            let referenceTier = row?.card.id == id && row?.card.name == card.name ? row?.rarity : nil
            guard let rarity = card.rarity ?? referenceTier, card.id == id,
                  priors.canHunt(card, championKey: key, slot: slot),
                  !MayhemAugmentSemantics.isSkillEmpowerment(id, name: card.name),
                  let estimate = priors.empiricalAugmentDelta(for: id, championKey: key, minimumGames: 1) else { continue }
            // Use the same posterior and sample ceilings as visible
            // cards. Sparse rows can refine EV but cannot qualify a roll.
            let thin = estimate.games < 100
            if estimate.games < 20 {
                pool[rarity, default: []].append(.init(score: 0, limited: true))
                continue
            }
            // An available but unusable draw still consumes probability mass.
            // Omitting it would make a reroll look better than it is.
            let pair = curatedPair(for: id)
            if championWarning(for: id) != nil || pair?.isAntiSynergy == true ||
                (drainsAP && (card.attackAPRatio ?? 0) > 0) {
                pool[rarity, default: []].append(.init(score: 0, limited: thin))
                continue
            }
            let timing = priors.slotTimingSignal(for: id, slot: slot)?.scoreDelta ?? 0
            let base = MayhemAegisRating.baseline(delta: estimate.delta).rounded() + Double(timing + (pair?.delta ?? 0))
            let fit = intent.adjustment(for: card)
            let score = base + Double(base >= 90 ? max(0, fit) : (thin ? min(2, fit) : fit))
            let cap = MayhemAegisRating.sampleCeiling(games: estimate.games)
            pool[rarity, default: []].append(.init(score: max(0, min(Double(cap), score)),
                                                  ceiling: cap, limited: thin))
        }
        return pool
    }
}
