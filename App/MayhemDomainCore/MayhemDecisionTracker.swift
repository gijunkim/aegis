import Foundation
import MayhemLiveCore

/// Keep the first occurrence for ordering and the largest cohort for weighting.
/// Reports may overlap, so summing the counts would double-count games.
public struct MayhemRouteEvidence: Sendable {
    public let routes: [[Int]]
    public let counts: [[Int]: Int]

    public init(_ builds: [MayhemMetaPriors.EmpiricalBuild]) {
        var routes: [[Int]] = []
        var counts: [[Int]: Int] = [:]
        for build in builds {
            if counts[build.items] == nil { routes.append(build.items) }
            counts[build.items] = max(counts[build.items] ?? 0, build.games)
        }
        self.routes = routes
        self.counts = counts
    }
}

/// Each decision has its own invalidation rules. Only the ongoing offer needs
/// memory across polls. A new match or catalog resets that anchor.
public struct MayhemDecisionTracker {
    public struct Keys {
        public let analysis: String
        public let route: String
        public let review: String
    }

    private var offerAnchor: (ids: Set<Int>, gold: Double, gameTime: Double)?

    public init() {}

    // Keep only the active stats used by the planner. HP, resources, temporary
    // movement buffs and seconds since an ace must never invalidate routes.
    static func decisionSignature(_ sample: MayhemContext) -> MayhemContext {
        var signature = sample
        signature.capturedAt = Date(timeIntervalSince1970: 0)
        signature.momentum?.secondsSinceLastAce = nil
        if let stats = sample.liveStats {
            signature.liveStats = .init(armorPenetrationFlat: stats.armorPenetrationFlat,
                armorPenetrationPercent: stats.armorPenetrationPercent,
                attackSpeed: stats.attackSpeed.map { ($0 * 100).rounded() / 100 }, critChance: stats.critChance,
                magicLethality: stats.magicLethality, magicPenetrationFlat: stats.magicPenetrationFlat,
                magicPenetrationPercent: stats.magicPenetrationPercent, physicalLethality: stats.physicalLethality)
        }
        return signature
    }

    public mutating func keys(for sample: MayhemContext, catalog: MayhemCatalog, revision: Int,
                              evidence: MayhemRouteEvidence, guidePatch: String, priorsPatch: String?,
                              hasLocalEvidence: Bool) -> Keys {
        var signature = Self.decisionSignature(sample)
        let offers = Set(sample.offeredAugmentIDs)
        signature.offeredAugmentIDs = offers.sorted()
        if (3...4).contains(offers.count) {
            // Anchor a live card comparison to the offer. A passive gold tick or
            // minute rollover must not cancel a review of the same cards.
            if let anchor = offerAnchor, anchor.ids.intersection(offers).count >= 2,
               (sample.gameTime >= 720) == (anchor.gameTime >= 720),
               (sample.gameTime >= 900) == (anchor.gameTime >= 900),
               abs(sample.gold - anchor.gold) < 250, abs(sample.gameTime - anchor.gameTime) < 60 {
                offerAnchor = (offers, anchor.gold, anchor.gameTime)
                signature.gold = anchor.gold
                signature.gameTime = anchor.gameTime
            } else {
                offerAnchor = (offers, sample.gold, sample.gameTime)
            }
        } else {
            offerAnchor = nil
            signature.gold = floor(signature.gold / 250) * 250
            signature.gameTime = floor(signature.gameTime / 60) * 60
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        func key(_ state: MayhemContext) -> String {
            (try? encoder.encode(state)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        }
        let routes = evidence.routes, counts = evidence.counts
        let guideKey = "|guide:\(guidePatch)|priors:\(priorsPatch ?? "")|routes:\(routes)|samples:\(routes.compactMap { counts[$0] })"
        let value = key(signature) + "|catalog:\(revision)" + guideKey
        var routeSignature = signature
        routeSignature.offeredAugmentIDs = []
        // Only a change in the standout enemy can change the counter purchase.
        routeSignature.momentum = sample.momentum?.hotEnemyChampionKey.map { .init(hotEnemyChampionKey: $0) }
        let routeKey = key(routeSignature) + "|catalog:\(revision)" + guideKey
        var reviewKey = value
        if (3...4).contains(offers.count) {
            // Preserve an in-flight choice review through incidental K/D/A
            // ticks and background enrichment of other champions. Purchases,
            // levels, a newly fed threat and the player's actual R still matter.
            func decisionPlayer(_ player: MayhemPlayer) -> MayhemPlayer {
                var entry = player
                entry.deaths = nil; entry.assists = nil
                entry.kills = entry.kills.map { $0 / 5 }
                return entry
            }
            signature.momentum = nil
            signature.liveStats?.attackSpeed = nil
            signature.allies = signature.allies.map(decisionPlayer)
            signature.enemies = signature.enemies.map(decisionPlayer)
            let champion = catalog.champions[sample.championKey]
            reviewKey = key(signature) + "|patch:\(catalog.patch ?? "")|R:\(champion?.ultimateDescription ?? "")" + guideKey
        }
        if hasLocalEvidence { reviewKey += "|localMatchEvidence" }
        return .init(analysis: value, route: routeKey, review: reviewKey)
    }
}
