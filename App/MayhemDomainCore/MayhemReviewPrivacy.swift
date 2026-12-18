import Foundation
import RiftCore
import MayhemLiveCore

/// Project only game decisions into the external comparison. Text generated
/// for a local summary may contain a raw display label or an import error.
public struct MayhemReviewBaseline: Encodable {
    struct Card: Encodable {
        let id: Int
        let score: Int
        let eligible: Bool
        let mechanicsAssessed: Bool?
        let triggerBlocked: Bool?
    }
    struct Route: Encodable {
        let itemIDs: [Int]
        let score: Int
    }
    let augmentAdvice: [Card]
    let itemRoutes: [Route]

    public init(_ analysis: MayhemAnalysis) {
        augmentAdvice = analysis.augmentAdvice.map {
            Card(id: $0.id, score: $0.score, eligible: $0.eligible,
                 mechanicsAssessed: $0.mechanicsAssessed, triggerBlocked: $0.triggerBlocked)
        }
        itemRoutes = analysis.itemRoutes.map { Route(itemIDs: $0.itemIDs, score: $0.score) }
    }
}

public enum MayhemReviewPrivacy {
    public static func patch(_ raw: String?) -> String? {
        guard let raw, raw.wholeMatch(of: #/[0-9]{1,3}\.[0-9]{1,3}(?:\.[0-9]{1,5}){0,2}/#) != nil else { return nil }
        return raw
    }

    public static func recognized(_ key: String, catalog: MayhemCatalog) -> Bool {
        key.wholeMatch(of: #/[a-zA-Z0-9]{1,40}/#) != nil &&
            (catalog.champions[key] != nil || MayhemMetaPriors.bundled.championWR[key] != nil)
    }

    public static func project(_ snapshot: MayhemContext, catalog: MayhemCatalog) -> MayhemContext {
        func label(_ key: String, fallback: String) -> (String, String) {
            guard recognized(key, catalog: catalog) else { return (fallback, fallback) }
            return (key, catalog.champions[key]?.name ?? key)
        }
        func players(_ values: [MayhemPlayer], side: String) -> [MayhemPlayer] {
            values.enumerated().map { index, player in
                var member = player
                (member.championKey, member.name) = label(member.championKey, fallback: "\(side)\(index + 1)")
                member.keystone = member.keystone.flatMap { MayhemLoadout.keystones.contains($0) ? $0 : nil }
                member.summonerSpells = Array(member.summonerSpells.filter(MayhemLoadout.summonerSpells.contains).prefix(2))
                return member
            }
        }
        var result = snapshot
        (result.championKey, result.championName) = label(snapshot.championKey, fallback: "Player")
        result.allies = players(snapshot.allies, side: "Ally")
        result.enemies = players(snapshot.enemies, side: "Enemy")
        result.capturedAt = Date(timeIntervalSinceReferenceDate: 0)
        result.patch = patch(snapshot.patch)
        result.keystone = snapshot.keystone.flatMap { MayhemLoadout.keystones.contains($0) ? $0 : nil }
        result.summonerSpells = snapshot.summonerSpells.map { Array($0.filter(MayhemLoadout.summonerSpells.contains).prefix(2)) }
        result.spellRanks = snapshot.spellRanks?.filter { ["Q", "W", "E", "R"].contains($0.key) && (0...6).contains($0.value) }
        if var recent = result.momentum {
            if let key = recent.hotEnemyChampionKey,
               !recognized(key, catalog: catalog) || !result.enemies.contains(where: { $0.championKey == key }) {
                recent.hotEnemyChampionKey = nil
                recent.hotEnemyRecentKills = 0
            }
            if !["ally", "enemy"].contains(recent.lastAceTeam ?? "") {
                recent.lastAceTeam = nil
                recent.secondsSinceLastAce = nil
            }
            result.momentum = recent
        }
        if !result.heldSelectionConfirmed {
            result.heldAugmentIDs = []
            result.heldAugmentCoverage = .unknown
        } else if result.heldAugmentCoverage == nil {
            result.heldAugmentCoverage = result.heldAugmentIDs.isEmpty ? .unknown : .partial
        }
        return result
    }
}
